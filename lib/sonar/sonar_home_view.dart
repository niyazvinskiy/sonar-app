import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import 'package:hiddify/sonar/sonar_aurora.dart';
import 'package:hiddify/sonar/sonar_sphere.dart';
import 'package:hiddify/sonar/sonar_style.dart';

/// Всё, что показывает главный экран. Собирается из состояния ядра в SonarHome,
/// а в тестах подставляется руками, чтобы рисовать экран без ядра.
@immutable
class SonarHomeData {
  const SonarHomeData({
    required this.sphere,
    required this.title,
    required this.subtitle,
    this.smart = true,
    this.channel = 'Лучший канал',
    this.ping = 0,
    this.connectedSince,
    this.down = 0,
    this.up = 0,
    this.downTotal = 0,
    this.upTotal = 0,
    this.tappable = true,
    this.canRetryKey = false,
    this.retryLabel = 'Попробовать ещё раз',
    this.channelEnabled = true,
  });

  final SphereState sphere;
  final String title;
  final String subtitle;
  final bool smart;
  final String channel;
  final int ping;
  final DateTime? connectedSince;
  final int down;
  final int up;

  /// Сколько прошло за это подключение
  final int downTotal;
  final int upTotal;
  final bool tappable;
  final bool canRetryKey;
  final String retryLabel;
  final bool channelEnabled;

  bool get connected => sphere == SphereState.connected;
}

class SonarHomeView extends HookWidget {
  const SonarHomeView({
    super.key,
    required this.data,
    this.banner,
    this.onTap,
    this.onMode,
    this.onChannel,
    this.onRetryKey,
    this.onBrowserProxy,
    this.onSettings,
  });
  final SonarHomeData data;
  final Widget? banner;
  final VoidCallback? onTap;
  final ValueChanged<bool>? onMode;
  final VoidCallback? onChannel;
  final VoidCallback? onRetryKey;
  final VoidCallback? onBrowserProxy;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final controller = useScrollController();
    return SonarAurora(
      mood: SonarMood.of(data.sphere),
      child: LayoutBuilder(
        builder: (context, bounds) {
          final wide = bounds.maxWidth >= 800;
          final hero = _ConnectionStage(
            data: data,
            wide: wide,
            compact: bounds.maxHeight < 710,
            onTap: onTap,
            onRetryKey: onRetryKey,
            onBrowserProxy: onBrowserProxy,
          );
          final details = Padding(
            padding: EdgeInsets.fromLTRB(24, wide ? 28 : 0, 24, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ConnectionCard(data: data, onTap: data.channelEnabled ? onChannel : null),
                const SizedBox(height: 24),
                const Text('Маршрут', style: SonarText.item),
                const SizedBox(height: 10),
                SonarModeSwitch(smart: data.smart, onChanged: onMode),
                const SizedBox(height: 20),
                _Session(data: data),
              ],
            ),
          );
          return Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  controller: controller,
                  key: const ValueKey('sonar-home-scroll'),
                  padding: EdgeInsets.only(
                    top: wide
                        ? 80
                        : (MediaQuery.paddingOf(context).top > 0 ? MediaQuery.paddingOf(context).top + 20 : 68),
                    bottom: 24,
                  ),
                  child: Center(
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1100),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (banner != null) Padding(padding: const EdgeInsets.all(16), child: banner),
                          if (wide)
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(36),
                                child: ColoredBox(
                                  color: SonarPalette.canvas,
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Expanded(child: hero),
                                      Expanded(child: details),
                                    ],
                                  ),
                                ),
                              ),
                            )
                          else ...[
                            hero,
                            ColoredBox(color: SonarPalette.canvas, child: details),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              _BottomPills(
                onHome: () {
                  if (controller.hasClients) {
                    controller.animateTo(
                      0,
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                    );
                  }
                },
                onChannel: data.channelEnabled ? onChannel : null,
                onMode: onMode == null ? null : () => onMode!(!data.smart),
                onSettings: onSettings,
                smart: data.smart,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _BottomPills extends StatelessWidget {
  const _BottomPills({this.onHome, this.onChannel, this.onMode, this.onSettings, required this.smart});
  final VoidCallback? onHome;
  final VoidCallback? onChannel;
  final VoidCallback? onMode;
  final VoidCallback? onSettings;
  final bool smart;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: EdgeInsets.fromLTRB(18, 8, 18, 10 + MediaQuery.paddingOf(context).bottom),
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF1F67C3), Color(0xFF1858AF)],
      ),
    ),
    child: Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            if (MediaQuery.textScalerOf(context).scale(13) > 18 || MediaQuery.sizeOf(context).width < 340)
              _NavPill(icon: Icons.home_outlined, tooltip: 'Главная', onTap: onHome, active: true)
            else
              TextButton.icon(
                onPressed: onHome,
                style: TextButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: SonarPalette.ink,
                  minimumSize: const Size(48, 52),
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  textStyle: SonarText.item.copyWith(fontSize: 13),
                ),
                icon: const Icon(Icons.home_outlined, size: 23),
                label: const Text('Главная'),
              ),
            _NavPill(icon: Icons.hub_outlined, tooltip: 'Выбрать канал', onTap: onChannel),
            _NavPill(
              icon: Icons.bolt_rounded,
              tooltip: smart ? 'Включить всё через Sonar' : 'Включить умный режим',
              onTap: onMode,
            ),
            _NavPill(icon: Icons.tune_rounded, tooltip: 'Настройки', onTap: onSettings),
          ],
        ),
      ),
    ),
  );
}

class _NavPill extends StatelessWidget {
  const _NavPill({required this.icon, required this.tooltip, this.onTap, this.active = false});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool active;
  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onTap,
    tooltip: tooltip,
    icon: Icon(icon, size: 24),
    style: IconButton.styleFrom(
      foregroundColor: active ? SonarPalette.ink : Colors.white,
      disabledForegroundColor: const Color(0xFF355481),
      backgroundColor: active ? Colors.white : Colors.white.withValues(alpha: .18),
      minimumSize: const Size(50, 52),
      side: BorderSide(color: Colors.white.withValues(alpha: .55)),
    ),
  );
}

class _ConnectionStage extends StatelessWidget {
  const _ConnectionStage({
    required this.data,
    required this.wide,
    required this.compact,
    this.onTap,
    this.onRetryKey,
    this.onBrowserProxy,
  });
  final SonarHomeData data;
  final bool wide;
  final bool compact;
  final VoidCallback? onTap;
  final VoidCallback? onRetryKey;
  final VoidCallback? onBrowserProxy;

  @override
  Widget build(BuildContext context) {
    final action = switch (data.sphere) {
      SphereState.connected => 'Отключить',
      SphereState.connecting => data.tappable ? 'Остановить' : 'Подключение…',
      SphereState.failed => 'Подключить снова',
      SphereState.idle => 'Подключить',
    };
    final available = data.tappable ? onTap : null;
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 22;
    final buttonSize = wide ? 204.0 : (compact ? 142.0 : 164.0);
    return Stack(
      children: [
        if (wide)
          const Positioned.fill(
            child: DecoratedBox(decoration: BoxDecoration(gradient: SonarPalette.hero)),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: buttonSize / 2 + 82 + (data.canRetryKey ? 48 : 0) + (onBrowserProxy == null ? 0 : 48),
          child: const DecoratedBox(
            decoration: BoxDecoration(
              color: SonarPalette.canvas,
              borderRadius: BorderRadius.vertical(top: Radius.circular(42)),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(24, wide ? 32 : 16, 24, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (data.connected) ...[
                _Elapsed(since: data.connectedSince, compact: largeText || compact),
                const SizedBox(height: 6),
              ],
              Semantics(
                liveRegion: true,
                child: Text(
                  data.title,
                  textAlign: TextAlign.center,
                  style: SonarText.item.copyWith(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
                ),
              ),
              if (data.subtitle.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  data.subtitle,
                  textAlign: TextAlign.center,
                  style: SonarText.hint.copyWith(color: const Color(0xFF08243A), fontSize: 13),
                ),
              ],
              SizedBox(height: compact ? 14 : 22),
              Center(
                child: ExcludeSemantics(
                  child: SonarSphere(state: data.sphere, onTap: available, size: buttonSize),
                ),
              ),
              const SizedBox(height: 8),
              Center(
                child: FilledButton(
                  onPressed: available,
                  style: FilledButton.styleFrom(
                    foregroundColor: data.connected ? SonarPalette.ink : Colors.white,
                    backgroundColor: data.connected ? Colors.white : SonarPalette.blueDeep,
                    disabledForegroundColor: SonarPalette.muted,
                    disabledBackgroundColor: const Color(0xFFE0E7EF),
                    shadowColor: Colors.transparent,
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                    textStyle: SonarText.item,
                    shape: const StadiumBorder(),
                  ),
                  child: Text(action, textAlign: TextAlign.center),
                ),
              ),
              if (data.canRetryKey)
                TextButton(
                  onPressed: onRetryKey,
                  child: Text(data.retryLabel, textAlign: TextAlign.center),
                ),
              if (onBrowserProxy != null)
                TextButton(onPressed: onBrowserProxy, child: const Text('Прокси для браузера')),
            ],
          ),
        ),
      ],
    );
  }
}

class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard({required this.data, this.onTap});
  final SonarHomeData data;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(28),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF236FAD), Color(0xFF1760BF), Color(0xFF214D9F)],
      ),
      border: Border.all(color: Colors.white, width: 1.5),
      boxShadow: const [BoxShadow(color: Color(0x24326DA8), offset: Offset(0, 6), blurRadius: 18)],
    ),
    child: Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(28),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.hub_outlined, color: Colors.white, size: 25),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      data.channelEnabled ? data.channel : 'Канал пока недоступен',
                      style: SonarText.title.copyWith(fontSize: 25, color: Colors.white),
                    ),
                  ),
                  if (onTap != null) const Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 20),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                data.channelEnabled
                    ? 'Канал Sonar${data.connected && data.ping > 0 ? ' · ${data.ping} мс' : ''}'
                    : 'Появится после получения ключа',
                style: SonarText.hint.copyWith(color: const Color(0xFFF3F8FF)),
              ),
              const SizedBox(height: 22),
              LayoutBuilder(
                builder: (context, bounds) {
                  final stacked = MediaQuery.textScalerOf(context).scale(14) > 21;
                  Widget measure(IconData icon, String name, int speed) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(icon, size: 15, color: Colors.white),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(name, style: SonarText.hint.copyWith(color: Colors.white)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        data.connected ? sonarSpeed(speed) : '—',
                        style: SonarText.value.copyWith(color: Colors.white, fontSize: 20),
                      ),
                    ],
                  );
                  if (stacked) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        measure(Icons.south_rounded, 'Загрузка', data.down),
                        const SizedBox(height: 16),
                        measure(Icons.north_rounded, 'Отдача', data.up),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: measure(Icons.south_rounded, 'Загрузка', data.down)),
                      const SizedBox(width: 16),
                      Expanded(child: measure(Icons.north_rounded, 'Отдача', data.up)),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Session extends StatelessWidget {
  const _Session({required this.data});
  final SonarHomeData data;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('Текущий сеанс', style: SonarText.item),
      const SizedBox(height: 6),
      if (data.connected) ...[
        if (data.ping > 0) Text('${data.ping} мс', style: SonarText.value),
        const SizedBox(height: 6),
        Text(
          'За сеанс: получено ${sonarBytes(data.downTotal)}, отправлено ${sonarBytes(data.upTotal)}',
          style: SonarText.hint,
        ),
      ] else
        const Text('Показатели появятся после подключения.', style: SonarText.hint),
    ],
  );
}

class _Elapsed extends HookWidget {
  const _Elapsed({required this.since, this.compact = false});
  final DateTime? since;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final tick = useState(0);
    useEffect(() {
      if (since == null) return null;
      final timer = Timer.periodic(const Duration(seconds: 1), (_) => tick.value++);
      return timer.cancel;
    }, [since]);
    final elapsed = since == null ? Duration.zero : DateTime.now().difference(since!);
    final duration = elapsed.isNegative ? Duration.zero : elapsed;
    final hours = duration.inHours.toString().padLeft(2, '0');
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return Text(
      '$hours:$minutes:$seconds',
      textAlign: TextAlign.center,
      style: SonarText.value.copyWith(
        color: Colors.white,
        fontSize: compact ? 38 : 62,
        fontWeight: FontWeight.w400,
        height: 1.1,
        letterSpacing: -1.5,
      ),
    );
  }
}

class SonarModeSwitch extends StatelessWidget {
  const SonarModeSwitch({super.key, required this.smart, this.onChanged});
  final bool smart;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) {
    Widget option(bool value, String title) {
      final selected = smart == value;
      return Expanded(
        child: Semantics(
          selected: selected,
          child: TextButton(
            onPressed: onChanged == null || selected ? null : () => onChanged!(value),
            style: TextButton.styleFrom(
              foregroundColor: selected ? SonarPalette.blueDeep : SonarPalette.muted,
              disabledForegroundColor: selected ? SonarPalette.blueDeep : SonarPalette.muted,
              backgroundColor: selected ? Colors.white : Colors.transparent,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
              shape: const StadiumBorder(),
              textStyle: SonarText.item.copyWith(fontSize: 14),
            ),
            child: Text(title, textAlign: TextAlign.center),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: const Color(0xFFDCE6F1), borderRadius: BorderRadius.circular(32)),
          child: Row(
            children: [option(true, 'Умный режим'), const SizedBox(width: 4), option(false, 'Всё через Sonar')],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          smart
              ? 'Через Sonar — заблокированные сервисы. Игры и российские сайты — напрямую.'
              : 'Весь трафик через Sonar. Российские сайты — напрямую.',
          style: SonarText.hint,
        ),
      ],
    );
  }
}
