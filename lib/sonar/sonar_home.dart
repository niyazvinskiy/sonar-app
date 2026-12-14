import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/app_info/app_info_provider.dart';
import 'package:hiddify/core/model/constants.dart';
import 'package:hiddify/features/connection/model/connection_failure.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/proxy/active/active_proxy_notifier.dart';
import 'package:hiddify/features/route_rules/notifier/rules_notifier.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/features/stats/notifier/stats_notifier.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hiddify/sonar/sonar_channel_guard.dart';
import 'package:hiddify/sonar/sonar_channels.dart';
import 'package:hiddify/sonar/sonar_connection_recovery.dart';
import 'package:hiddify/sonar/sonar_home_view.dart';
import 'package:hiddify/sonar/sonar_key.dart';
import 'package:hiddify/sonar/sonar_sphere.dart';
import 'package:hiddify/sonar/sonar_updater.dart';
import 'package:hiddify/sonar/sonar_windows.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// «Sonar · Основной» → «Основной»; автовыбор Hiddify показывается как «Лучший канал».
String sonarChannelLabel(String tag) {
  final t = tag.trim();
  final lower = t.toLowerCase();
  if (t.isEmpty || ['auto', 'lowest', 'select', 'balance'].any(lower.contains)) {
    return 'Лучший канал';
  }
  return t.replaceFirst(RegExp(r'^Sonar\s*·\s*'), '');
}

/// Главный экран: собирает состояние ядра в данные для SonarHomeView.
class SonarHome extends HookConsumerWidget {
  const SonarHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(connectionNotifierProvider);
    final proxy = ref.watch(activeProxyNotifierProvider).unwrapPrevious().valueOrNull;
    final delay = proxy?.urlTestDelay ?? 0;
    final keyStatus = ref.watch(sonarKeyProvider);
    final hasProfile = ref.watch(hasAnyProfileProvider).valueOrNull ?? false;
    final smart = ref.watch(rulesNotifierProvider).sonarSmart;
    final connected = status.valueOrNull is Connected;
    final recovery = ref.watch(sonarConnectionRecoveryProvider);
    final connecting = recovery.wanted && !recovery.paused && !connected;
    final disconnecting = status.valueOrNull is Disconnecting;
    final proxyMode = Platform.isWindows && ref.watch(ConfigOptions.serviceMode) == ServiceMode.systemProxy;
    final failure = _connectionFailure(status);
    final needsAdmin = _needsAdmin(status);
    final tunFailure = Platform.isWindows && _hasTunnelFailure(status);
    final validDelay = ConnectionConst.isValidDelay(delay);
    final stats = connected ? ref.watch(statsNotifierProvider).valueOrNull : null;

    // С какого момента в сети: для счётчика времени
    final since = useState<DateTime?>(null);
    useEffect(() {
      if (connected && since.value == null) since.value = DateTime.now();
      if (!connected) since.value = null;
      return null;
    }, [connected]);

    // Режим VPN без прав (например, Sonar запустился сам при входе в Windows): задача с
    // правами уже есть, поэтому перезапускаемся через неё сами, без вопросов, один раз
    final elevating = useRef(false);
    ref.listen(connectionNotifierProvider, (_, next) async {
      if (!elevating.value &&
          recovery.wanted &&
          !recovery.paused &&
          _needsAdmin(next) &&
          !await SonarWindows.isAdmin() &&
          await SonarWindows.hasTask()) {
        if (!context.mounted ||
            !ref.read(sonarConnectionRecoveryProvider).wanted ||
            ref.read(sonarConnectionRecoveryProvider).paused) {
          return;
        }
        elevating.value = true;
        await SonarWindows.restartAsAdmin(ref);
      }
    });
    useEffect(() {
      Future.microtask(() async {
        await SonarWindows.ensureAutomaticStartup(ref);
        if (!context.mounted) return;
      });
      return null;
    }, const []);

    final sphere = switch (status) {
      _ when recovery.wanted && recovery.retryScheduled => SphereState.connecting,
      _ when connecting => SphereState.connecting,
      _ when keyStatus is SonarKeyFailed && !connected => SphereState.failed,
      AsyncError() => SphereState.failed,
      AsyncValue(valueOrNull: Disconnected(connectionFailure: _?)) => SphereState.failed,
      AsyncValue(valueOrNull: Connecting()) || AsyncValue(valueOrNull: Disconnecting()) => SphereState.connecting,
      AsyncValue(valueOrNull: Connected()) => SphereState.connected,
      // ядро ещё не сообщило состояние: показываем запуск, а не «нажмите»
      AsyncLoading(valueOrNull: null) => SphereState.connecting,
      _ => SphereState.idle,
    };

    // Автовыбор Sonar держит один канал; на экране видно, какой именно
    final guard = ref.watch(sonarChannelGuardProvider);
    final picked = sonarChannelLabel(proxy?.groupSelectedTagDisplay ?? '');
    final channel = guard.auto && picked != 'Лучший канал' ? 'Авто · $picked' : picked;
    final title = switch (sphere) {
      _ when disconnecting => 'Отключаю VPN…',
      _ when recovery.paused => 'Подготавливаю обновление…',
      _ when needsAdmin && !recovery.wanted => 'Нужны права Windows',
      _ when tunFailure => 'Адаптер VPN недоступен',
      _ when recovery.wanted && recovery.retryScheduled => 'Восстанавливаю соединение…',
      _ when connecting && keyStatus is SonarKeyIssuing => 'Получаю личный ключ…',
      _ when connecting && status.valueOrNull is! Connecting => 'Готовлю подключение…',
      _ when !connected && keyStatus is SonarKeyFailed => 'Ключ не получен',
      _ when failure is MissingVpnPermission || failure is MissingNotificationPermission => 'Требуется разрешение',
      SphereState.connected when proxyMode => 'Прокси включён',
      SphereState.connected when delay > 0 && !validDelay => 'Канал не ответил',
      SphereState.connected when !validDelay => 'VPN подключён',
      SphereState.connected => 'Подключено',
      SphereState.connecting when status.valueOrNull == null => 'Запускаю Sonar…',
      SphereState.connecting => 'Подключаю VPN…',
      SphereState.failed => 'Не удалось подключиться',
      SphereState.idle => hasProfile ? 'Готов к подключению' : 'Подключитесь, чтобы начать',
    };
    final subtitle = switch (sphere) {
      _ when tunFailure =>
        recovery.retryScheduled
            ? 'Отключите другой VPN, если он включён. Sonar повторит попытку автоматически.'
            : 'Отключите другой VPN и повторите попытку или включите прокси для браузера.',
      _ when recovery.wanted && recovery.retryScheduled =>
        'Повторю попытку автоматически. Вы можете запустить её сразу.',
      _ when failure is MissingVpnPermission => 'Нажмите «Подключить снова» и разрешите создание VPN в Android.',
      _ when failure is MissingNotificationPermission => 'Разрешите уведомления Sonar, чтобы запустить службу VPN.',
      _ when !connected && keyStatus is SonarKeyFailed => keyStatus.message,
      SphereState.connected when proxyMode => 'Через Sonar идут браузеры и программы с системным прокси.',
      SphereState.connected when validDelay =>
        smart ? '$channel · через Sonar только заблокированное' : '$channel · через Sonar всё, кроме РФ',
      SphereState.connected when delay > 0 => 'Соединение с VPN открыто. Можно выбрать другой канал.',
      SphereState.connected => 'Проверяю доступность канала.',
      SphereState.failed => _failure(status),
      SphereState.idle =>
        smart ? 'Умный режим: через Sonar только заблокированное' : 'Через Sonar всё, кроме российских сайтов',
      _ => '',
    };

    Future<void> onTap() async {
      final controller = ref.read(sonarConnectionRecoveryProvider.notifier);
      final intent = ref.read(sonarConnectionRecoveryProvider);
      final live = ref.read(connectionNotifierProvider).valueOrNull;
      if (intent.paused || live is Disconnecting) return;
      if (intent.wanted || live is Connected || live is Connecting) return controller.stop();
      await controller.start();
    }

    Future<void> useBrowserProxy() async {
      final controller = ref.read(sonarConnectionRecoveryProvider.notifier);
      await controller.connectWith(() async {
        await SonarWindows.setVpn(ref, false);
      });
    }

    return SonarHomeView(
      data: SonarHomeData(
        sphere: sphere,
        title: title,
        subtitle: subtitle,
        smart: smart,
        channel: channel,
        version: ref.watch(appInfoProvider).valueOrNull?.presentVersion ?? '',
        ping: validDelay ? delay : 0,
        connectedSince: since.value,
        down: stats?.downlink.toInt() ?? 0,
        up: stats?.uplink.toInt() ?? 0,
        downTotal: stats?.downlinkTotal.toInt() ?? 0,
        upTotal: stats?.uplinkTotal.toInt() ?? 0,
        tappable:
            !disconnecting &&
            !recovery.paused &&
            (recovery.wanted || status.valueOrNull is Connecting || sphere != SphereState.connecting),
        canRetryKey: !recovery.paused && (needsAdmin || recovery.retryScheduled),
        retryLabel: needsAdmin ? 'Перезапустить с правами администратора' : 'Повторить сейчас',
        channelEnabled: hasProfile,
      ),
      banner: const SonarUpdateBanner(),
      onTap: onTap,
      onRetryKey: needsAdmin
          ? () => SonarWindows.restartAsAdmin(ref)
          : ref.read(sonarConnectionRecoveryProvider.notifier).retryNow,
      onBrowserProxy: tunFailure && !proxyMode && !recovery.paused ? useBrowserProxy : null,
      onMode: (v) => ref.read(rulesNotifierProvider.notifier).setSonarSmart(v),
      onChannel: () => showSonarChannels(context),
      onReconnect: connected && !recovery.paused
          ? () async {
              final profile = await ref.read(activeProfileProvider.future);
              if (context.mounted && profile != null) {
                await ref.read(connectionNotifierProvider.notifier).reconnect(profile);
              }
            }
          : null,
      onAuto: () async {
        await ref.read(sonarChannelGuardProvider.notifier).choose('');
        if (context.mounted &&
            !ref.read(sonarConnectionRecoveryProvider).wanted &&
            ref.read(connectionNotifierProvider).valueOrNull is Disconnected) {
          await ref.read(sonarConnectionRecoveryProvider.notifier).start();
        }
      },
      onSettings: () => context.go('/settings'),
    );
  }

  static Object? _connectionFailure(AsyncValue<ConnectionStatus> status) => switch (status) {
    AsyncValue(valueOrNull: Disconnected(:final connectionFailure)) => connectionFailure,
    AsyncError(:final error) => error,
    _ => null,
  };

  static bool _needsAdmin(AsyncValue<ConnectionStatus> status) {
    final failure = _connectionFailure(status);
    return Platform.isWindows && (failure is MissingPrivilege || failure.toString().contains('Access is denied'));
  }

  static String _failure(AsyncValue<ConnectionStatus> status) {
    if (_needsAdmin(status)) {
      return 'Для режима VPN Windows нужны права администратора. Sonar перезапустится и попросит их.';
    }
    if (_hasTunnelFailure(status)) {
      return 'Windows не смогла создать VPN-адаптер. Закройте другие VPN и перезагрузите компьютер; '
          'временно можно выключить режим VPN в настройках Sonar.';
    }
    return 'Соединение прервано. Проверьте доступ к сети; Sonar повторит попытку, пока вы не остановите подключение.';
  }

  static bool _hasTunnelFailure(AsyncValue<ConnectionStatus> status) {
    final failure = _connectionFailure(status);
    final text = failure.toString().toLowerCase();
    return failure is TunAddressInUse ||
        text.contains('create adapter') ||
        text.contains('configure tun interface') ||
        text.contains('set ipv4 address') ||
        text.contains('open existing adapter');
  }
}
