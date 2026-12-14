import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/sonar/sonar.dart';
import 'package:hiddify/sonar/sonar_connection_recovery.dart';
import 'package:hiddify/sonar/sonar_release_selection.dart';
import 'package:hiddify/sonar/sonar_update_io.dart';
import 'package:hiddify/sonar/sonar_windows.dart';
import 'package:hiddify/utils/custom_loggers.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:version/version.dart';

enum SonarUpdatePhase { idle, downloading, ready, installing, failed }

class SonarUpdateState {
  const SonarUpdateState(
    this.phase, {
    this.version = '',
    this.progress = 0,
    this.file,
    this.page = '',
    this.error = '',
  });

  final SonarUpdatePhase phase;
  final String version;
  final double progress;
  final File? file;
  final String page;
  final String error;
}

/// Обновления Sonar сами: новая версия ищется в релизах GitHub при запуске и раз в
/// 10 минут, скачивается в фоне и ставится.
///
/// Windows и Linux ставят без вопросов, но только при выключенном VPN: живое соединение
/// обновление не рвёт. Если VPN включён всё время, обновление встанет при следующем
/// запуске Sonar, ещё до подключения. Android ставит из службы VPN (SonarUpdate.kt),
/// когда экран погашен и через VPN давно ничего не идёт, а здесь остаётся кнопка
/// «Обновить». На macOS откроется образ.
///
/// Загрузка не сдаётся с первого раза: три попытки с докачкой, потом через сам Sonar,
/// если GitHub напрямую не отвечает. Выпуск, к которому файл ещё не приложен, не
/// ошибка: через 15 минут проверка повторится.
class SonarUpdater extends Notifier<SonarUpdateState> {
  final _log = appLogger('SonarUpdater');
  Timer? _timer;
  Timer? _retry;
  Timer? _startup;
  String? _androidAttempt;
  bool _checking = false;
  bool _disposed = false;
  int _downloadSize = 0;
  String? _downloadDigest;

  @override
  SonarUpdateState build() {
    if (Platform.isIOS) return const SonarUpdateState(SonarUpdatePhase.idle);
    _timer = Timer.periodic(const Duration(minutes: 10), (_) => check());
    ref.onDispose(() {
      _timer?.cancel();
      _retry?.cancel();
      _startup?.cancel();
      _disposed = true;
    });
    // Even cached installers are checked against GitHub's size and digest. The
    // recovery controller is paused only when installation actually starts.
    _startup = Timer(const Duration(seconds: 1), check);
    // Скачанное обновление при выключенном VPN ставим сразу
    ref.listen(connectionNotifierProvider, (_, next) {
      if (next.valueOrNull is Disconnected && state.phase == SonarUpdatePhase.ready) unawaited(_scheduleInstall());
    });
    return const SonarUpdateState(SonarUpdatePhase.idle);
  }

  static String? get _assetName {
    if (Platform.isWindows) return 'Sonar-Windows-Setup-x64.exe';
    if (Platform.isMacOS) return 'Sonar-MacOS.dmg';
    if (Platform.isLinux) return 'Sonar-Linux-x64.AppImage';
    if (Platform.isAndroid) {
      final v = Platform.version;
      if (v.contains('android_arm64')) return 'Sonar-Android-arm64.apk';
      if (v.contains('android_arm')) return 'Sonar-Android-arm7.apk';
      if (v.contains('android_x64')) return 'Sonar-Android-x86_64.apk';
      return 'Sonar-Android-universal.apk';
    }
    return null;
  }

  void _retryIn(Duration d) {
    if (_disposed) return;
    _retry?.cancel();
    _retry = Timer(d, check);
  }

  Future<void> check() async {
    if (_disposed || _checking || state.phase == SonarUpdatePhase.installing) return;
    _checking = true;
    try {
      final ready = state.phase == SonarUpdatePhase.ready ? state : null;
      final current = Version.parse((await PackageInfo.fromPlatform()).version);
      final release = await _latestRelease();
      if (_disposed || state.phase == SonarUpdatePhase.installing) return;
      if (release == null) {
        if (ready != null) return await _scheduleInstall();
        if (!_disposed) state = const SonarUpdateState(SonarUpdatePhase.failed, error: 'Сервер обновлений не ответил');
        return _retryIn(const Duration(minutes: 10));
      }
      final tag = (release['tag_name'] as String? ?? '').replaceFirst(RegExp('^(sonar-)?v'), '');
      final latest = Version.parse(tag.split('+').first);
      if (ready != null && latest <= Version.parse(ready.version) && await ready.file?.exists() == true) {
        return await _scheduleInstall();
      }
      if (ready != null) state = SonarUpdateState(SonarUpdatePhase.downloading, version: tag);
      await _cleanup(keep: latest > current ? tag : null);
      if (latest <= current) {
        if (!_disposed) state = const SonarUpdateState(SonarUpdatePhase.idle);
        return;
      }

      final page = release['html_url'] as String? ?? 'https://github.com/${Sonar.repo}/releases/latest';
      final name = _assetName;
      final asset = name == null ? null : sonarReleaseAsset(release, name);
      if (asset == null) {
        // файлы прикладываются к выпуску не мгновенно: это ещё не ошибка
        _log.info('в выпуске $tag пока нет $_assetName, проверю через 15 минут');
        return _retryIn(const Duration(minutes: 15));
      }

      final dir = Directory('${(await getTemporaryDirectory()).path}${Platform.pathSeparator}sonar-update');
      await dir.create(recursive: true);
      final file = File('${dir.path}${Platform.pathSeparator}$tag-${asset['name']}');
      final size = asset['size'] as int? ?? 0;
      final digest = asset['digest'] as String?;
      if ((Platform.isWindows || Platform.isAndroid) && digest == null) {
        throw const FormatException('GitHub не вернул SHA256 установщика');
      }
      _downloadSize = size;
      _downloadDigest = digest;
      if (!await verifySonarUpdate(file, size, digest)) {
        if (await file.exists()) await file.delete();
        state = SonarUpdateState(SonarUpdatePhase.downloading, version: tag, page: page);
        await _download(asset['browser_download_url'] as String, file, size, tag, page, digest, asset['id']);
      }
      if (_disposed) return;
      state = SonarUpdateState(SonarUpdatePhase.ready, version: tag, file: file, page: page);
      if (Platform.isWindows) {
        final prefs = ref.read(sharedPreferencesProvider).requireValue;
        if (prefs.getString('sonar_install_pending') == tag) {
          await prefs.remove('sonar_install_pending');
          if (await SonarWindows.isAdmin()) {
            await install();
            return;
          }
        }
      }
      await _scheduleInstall();
    } catch (e) {
      if (_disposed) return;
      _log.error('обновление не скачалось', e);
      state = SonarUpdateState(SonarUpdatePhase.failed, version: state.version, page: state.page, error: '$e');
      // плашка «не скачалось» не навсегда: через час попробуем снова
      _retryIn(const Duration(minutes: 10));
    } finally {
      _checking = false;
    }
  }

  /// Пути к GitHub по порядку. Пока Sonar подключён, сначала через него: напрямую из
  /// России GitHub отвечает с перебоями (22.10.2026 у Никиты 6 запросов из 10), а
  /// само приложение на Android исключено из своего VPN и без этого ходит напрямую.
  List<bool> get _routes => _canProxy ? const [true, true, false, false] : const [false, false, false];

  /// Клиент к GitHub напрямую или через локальный вход Sonar (смешанный порт ядра).
  /// Тишина дольше минуты при загрузке: связь оборвалась, следующая попытка докачает.
  Dio _dio({required bool viaSonar}) {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(minutes: 1),
        validateStatus: (_) => true,
      ),
    );
    if (viaSonar) {
      final port = ref.read(ConfigOptions.mixedPort);
      dio.httpClientAdapter = IOHttpClientAdapter(
        createHttpClient: () => HttpClient()..findProxy = (_) => 'PROXY 127.0.0.1:$port',
      );
    }
    return dio;
  }

  Future<Map<String, dynamic>?> _latestRelease() async {
    final assetName = _assetName;
    if (assetName == null) return null;
    for (final viaSonar in _routes) {
      final dio = _dio(viaSonar: viaSonar);
      try {
        return await findSonarRelease(
          assetName: assetName,
          fetch: (path) async {
            final r = await dio.get<dynamic>(
              'https://api.github.com/repos/${Sonar.repo}$path',
              options: Options(headers: {'Accept': 'application/vnd.github+json'}),
            );
            if (r.statusCode != 200) throw HttpException('GitHub ответил ${r.statusCode}');
            return r.data;
          },
        );
      } catch (e) {
        _log.warning('releases/latest ${viaSonar ? 'через Sonar' : 'напрямую'}: $e');
      } finally {
        dio.close();
      }
    }
    return null;
  }

  /// Несколько попыток, каждая докачивает с места обрыва; через Sonar, пока он подключён.
  Future<void> _download(String url, File file, int size, String tag, String page, String? digest, Object? id) async {
    Object? last;
    final attempts = sonarDownloadRoutes(url, id, viaVpn: _canProxy);
    for (final (viaSonar, source) in attempts) {
      final dio = _dio(viaSonar: viaSonar);
      try {
        await downloadSonarUpdate(
          dio: dio,
          url: source,
          file: file,
          size: size,
          digest: digest,
          onProgress: (got) {
            if (!_disposed) {
              state = SonarUpdateState(SonarUpdatePhase.downloading, version: tag, page: page, progress: got / size);
            }
          },
        );
        return;
      } catch (e) {
        last = e;
        _log.warning('загрузка ${viaSonar ? 'через Sonar' : 'напрямую'} не удалась: $e');
        await Future<void>.delayed(const Duration(seconds: 5));
        if (_disposed) return;
      } finally {
        dio.close();
      }
    }
    throw last ?? Exception('файл не скачался');
  }

  /// Через локальный вход Sonar можно ходить, только пока он подключён.
  bool get _canProxy => ref.read(connectionNotifierProvider).valueOrNull is Connected;

  /// Убирает скачанные раньше установщики: после обновления они только занимают место.
  static Future<void> _cleanup({String? keep}) async {
    try {
      final dir = Directory('${(await getTemporaryDirectory()).path}${Platform.pathSeparator}sonar-update');
      if (!dir.existsSync()) return;
      for (final f in dir.listSync().whereType<File>()) {
        final name = f.uri.pathSegments.last;
        if (keep != null && name.startsWith('$keep-')) continue;
        if (name.endsWith('.cmd') || name.contains('.log') || name.endsWith('.ready')) continue;
        await f.delete();
      }
    } catch (_) {}
  }

  bool get _silentPlatform => Platform.isWindows || (Platform.isLinux && Platform.environment['APPIMAGE'] != null);

  /// Android's VPN service also handles background updates when connected.
  Future<void> _scheduleInstall() async {
    if (Platform.isAndroid &&
        state.phase == SonarUpdatePhase.ready &&
        _androidAttempt != state.version &&
        ref.read(connectionNotifierProvider).valueOrNull is Disconnected) {
      if (await const MethodChannel('app.sonar/update').invokeMethod<bool>('canInstall') == true &&
          !_disposed &&
          state.phase == SonarUpdatePhase.ready &&
          ref.read(connectionNotifierProvider).valueOrNull is Disconnected) {
        _androidAttempt = state.version;
        await install();
      }
      return;
    }
    if (!_silentPlatform) return;
    if (ref.read(connectionNotifierProvider).valueOrNull is Disconnected) return _autoInstall();
  }

  /// Failed installers get a cooldown, including after the helper restarts the
  /// old version. A manual retry remains available immediately.
  Future<void> _autoInstall() async {
    if (!_silentPlatform || state.phase != SonarUpdatePhase.ready) return;
    if (Platform.isWindows && !await SonarWindows.isAdmin()) return;
    final file = state.file;
    if (Platform.isWindows && file != null) {
      final failed = File('${file.path}.log.failed');
      if (await failed.exists() &&
          DateTime.now().difference(await failed.lastModified()) < const Duration(minutes: 15)) {
        _retryIn(const Duration(minutes: 15));
        return;
      }
    }
    if (_disposed || state.phase != SonarUpdatePhase.ready) return;
    final connection = ref.read(connectionNotifierProvider).valueOrNull;
    if (connection is Disconnected && !ref.read(sonarConnectionRecoveryProvider).wanted) {
      await install(automatic: true);
    }
  }

  Future<void> retry() async {
    if (_disposed || _checking) return;
    _retry?.cancel();
    await check();
  }

  Future<void> installFromButton(WidgetRef ui) async {
    if (state.phase != SonarUpdatePhase.ready) return;
    if (Platform.isWindows && SonarWindows.protectedInstallation && !await SonarWindows.isAdmin()) {
      if (_disposed || !ui.context.mounted || state.phase != SonarUpdatePhase.ready) return;
      final ready = state;
      state = SonarUpdateState(SonarUpdatePhase.installing, version: ready.version);
      final prefs = ref.read(sharedPreferencesProvider).requireValue;
      try {
        await prefs.setString('sonar_install_pending', ready.version);
        if (!ui.context.mounted) {
          await prefs.remove('sonar_install_pending');
          if (!_disposed) state = ready;
          return;
        }
        await SonarWindows.restartAsAdmin(ui, connectAfter: ref.read(sonarConnectionRecoveryProvider).wanted);
      } catch (_) {
        await prefs.remove('sonar_install_pending');
        if (!_disposed) state = ready;
      }
      return;
    }
    await install();
  }

  Future<void> install({bool automatic = false}) async {
    if (_disposed || state.phase == SonarUpdatePhase.installing || state.phase == SonarUpdatePhase.downloading) return;
    final connection = ref.read(connectionNotifierProvider).valueOrNull;
    if (_silentPlatform && connection is! Connected && connection is! Disconnected) {
      _retryIn(const Duration(seconds: 15));
      return;
    }
    final file = state.file;
    if (file == null) {
      await retry();
      return;
    }
    final version = state.version;
    final page = state.page;
    state = SonarUpdateState(SonarUpdatePhase.installing, version: version, file: file, page: state.page);
    var recoveryPaused = false;
    try {
      // Сначала аккуратно выключаем туннель, чтобы установщик мог заменить файлы ядра,
      // а новая версия подключится сама. На Android не надо: система сама перезапустит
      // приложение, а VPN включит BootReceiver
      if (!await verifySonarUpdate(file, _downloadSize, _downloadDigest)) {
        throw const FormatException('Установщик повреждён');
      }
      if (automatic &&
          (ref.read(connectionNotifierProvider).valueOrNull is! Disconnected ||
              ref.read(sonarConnectionRecoveryProvider).wanted)) {
        state = SonarUpdateState(SonarUpdatePhase.ready, version: version, file: file, page: page);
        return;
      }
      if (_silentPlatform) {
        recoveryPaused = true;
        await ref.read(sonarConnectionRecoveryProvider.notifier).pauseForUpdate();
        final deadline = DateTime.now().add(const Duration(seconds: 20));
        while (ref.read(connectionNotifierProvider).valueOrNull is! Disconnected) {
          if (DateTime.now().isAfter(deadline)) throw TimeoutException('VPN не завершил отключение');
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        if (ref.read(sonarConnectionRecoveryProvider).wanted) {
          await SonarWindows.markConnectAfterRestart(ref.read(sharedPreferencesProvider.future));
        }
      }

      if (Platform.isWindows) {
        final exe = Platform.resolvedExecutable;
        final currentDirectory = File(exe).parent.path;
        final programFiles =
            Platform.environment['ProgramW6432'] ?? Platform.environment['ProgramFiles'] ?? r'C:\Program Files';
        final protected = currentDirectory.toLowerCase().startsWith('${programFiles.toLowerCase()}\\');
        final installDirectory = protected ? currentDirectory : '$programFiles\\Sonar';
        if (!await SonarWindows.isAdmin()) {
          throw StateError('Для обновления нужно запустить Sonar с правами администратора');
        }
        final digest = _downloadDigest;
        if (digest == null) throw const FormatException('Не указана SHA256 установщика');
        final installer = await stageSonarWindowsUpdate(
          source: file,
          protectedDirectory: Directory('$installDirectory\\.updates'),
          size: _downloadSize,
          digest: digest,
        );
        // A slow helper must never race a direct install. The unique, protected
        // stage is also the handshake location. Only one route gets permission.
        final acknowledgement = File('${installer.path}.ready');
        final permission = File('${installer.path}.commit');
        final logPath = '${file.path}.log';
        try {
          final script = windowsUpdateScript(
            installer: installer.path,
            executable: exe,
            oldProcessId: pid,
            installationDirectory: installDirectory,
            taskName: await SonarWindows.taskName(),
            logPath: logPath,
            acknowledgementPath: acknowledgement.path,
            permissionPath: permission.path,
          );
          final helper = await startSonarUpdateHelper(script);
          int? earlyExit;
          unawaited(helper.exitCode.then<void>((code) => earlyExit = code));
          final deadline = DateTime.now().add(const Duration(seconds: 15));
          while (earlyExit == null && !await acknowledgement.exists()) {
            if (DateTime.now().isAfter(deadline)) throw TimeoutException('Помощник установки не запустился');
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
          if (earlyExit != null) throw StateError('Помощник завершился до установки, код $earlyExit');
        } catch (error) {
          _log.warning('Помощник недоступен, запускаю установщик Sonar напрямую: $error');
          if (!await verifySonarUpdate(installer, _downloadSize, digest)) {
            throw const FormatException('Установщик повреждён');
          }
          await launchSonarSetup(installer, installDirectory, logPath);
          exit(0);
        }
        await permission.create(exclusive: true);
        exit(0);
      } else if (Platform.isLinux) {
        final target = Platform.environment['APPIMAGE'];
        if (target == null) {
          await launchUrl(Uri.parse(state.page), mode: LaunchMode.externalApplication);
          return;
        }
        await file.copy('$target.new');
        await Process.run('chmod', ['+x', '$target.new']);
        await File('$target.new').rename(target);
        await Process.start(target, const [], mode: ProcessStartMode.detached);
        exit(0);
      } else if (Platform.isAndroid) {
        // Системный установщик: на Android 12+ без вопросов, иначе система спросит сама
        await const MethodChannel(
          'app.sonar/update',
        ).invokeMethod<bool>('install', {'path': file.path, 'version': version});
        state = SonarUpdateState(SonarUpdatePhase.ready, version: version, file: file, page: state.page);
      } else if (Platform.isMacOS) {
        await Process.run('open', [file.path]);
        state = SonarUpdateState(SonarUpdatePhase.ready, version: version, file: file, page: state.page);
      }
    } catch (e) {
      if (recoveryPaused) ref.read(sonarConnectionRecoveryProvider.notifier).resumeAfterUpdateFailure();
      _log.error('обновление не поставилось', e);
      if (e is PlatformException && e.code == 'permission') {
        state = SonarUpdateState(SonarUpdatePhase.ready, version: version, file: file, page: page, error: 'permission');
        return;
      }
      state = SonarUpdateState(SonarUpdatePhase.failed, version: version, file: file, page: page, error: '$e');
      _retryIn(const Duration(minutes: 15));
    }
  }
}

final sonarUpdaterProvider = NotifierProvider<SonarUpdater, SonarUpdateState>(SonarUpdater.new);

/// Плашка над сферой: качается, готово, ставится или не вышло.
class SonarUpdateBanner extends ConsumerWidget {
  const SonarUpdateBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = ref.watch(sonarUpdaterProvider);
    final (text, action) = switch (u.phase) {
      SonarUpdatePhase.downloading => ('Скачиваю Sonar ${u.version}… ${(u.progress * 100).round()}%', null),
      SonarUpdatePhase.ready => (
        u.error == 'permission'
            ? 'Разрешите установку из Sonar и нажмите «Установить»'
            : Platform.isWindows
            ? 'Sonar ${u.version} скачан. Установится после отключения VPN.'
            : 'Sonar ${u.version} готов',
        Platform.isAndroid ? 'Установить' : (Platform.isMacOS ? 'Открыть' : 'Обновить'),
      ),
      SonarUpdatePhase.installing => ('Обновляю Sonar до ${u.version}…', null),
      SonarUpdatePhase.failed => (
        u.file == null
            ? (u.version.isEmpty ? 'Не удалось проверить обновления' : 'Не удалось скачать Sonar ${u.version}')
            : 'Sonar ${u.version} не установился, попробую ещё',
        'Повторить',
      ),
      SonarUpdatePhase.idle => ('', null),
    };
    if (text.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      decoration: BoxDecoration(
        color: const Color(Sonar.night2).withValues(alpha: .7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(Sonar.mist).withValues(alpha: .16)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(text, style: const TextStyle(color: Color(Sonar.mist), fontSize: 14)),
          ),
          if (action != null)
            TextButton(
              onPressed: u.phase == SonarUpdatePhase.failed
                  ? () => ref.read(sonarUpdaterProvider.notifier).retry()
                  : () => ref.read(sonarUpdaterProvider.notifier).installFromButton(ref),
              child: Text(action),
            ),
          if (u.phase == SonarUpdatePhase.downloading)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, value: u.progress > 0 ? u.progress : null),
              ),
            ),
        ],
      ),
    );
  }
}
