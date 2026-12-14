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
    this.version = '',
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
  final String version;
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
    final tab = useState(0);
    final samples = useValueNotifier<List<int>>([], [data.connectedSince, data.connected]);
    useListenable(samples);
    final speed = useRef(0);
    speed.value = data.down + data.up;
    useEffect(() {
      if (!data.connected) return null;
      final timer = Timer.periodic(const Duration(seconds: 1), (_) {
        final recent = samples.value;
        samples.value = [...recent.skip(recent.length >= 40 ? 1 : 0), speed.value];
      });
      return timer.cancel;
    }, [data.connectedSince, data.connected]);
    final channel = data.channelEnabled ? onChannel : null;
    final stats = _Traffic(data: data, samples: data.connected ? samples.value : const []);
    final mode = _Mode(data: data, onMode: onMode);
    void showRules() {
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: SonarPalette.canvas,
        builder: (_) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: _Mode(
              data: data,
              onMode: (v) {
                Navigator.pop(context);
                onMode?.call(v);
              },
            ),
          ),
        ),
      );
    }

    final nav = <(IconData, String, VoidCallback?, String)>[
      (Icons.home_outlined, 'Главная', () => tab.value = 0, 'Главная'),
      (Icons.layers_outlined, 'Серверы', channel, 'Выбрать канал'),
      (Icons.bar_chart_rounded, 'Статистика', () => tab.value = 2, 'Статистика'),
      (Icons.alt_route_rounded, 'Правила', showRules, 'Правила'),
      (Icons.settings_outlined, 'Настройки', onSettings, 'Настройки'),
    ];
    return SonarAurora(
      mood: SonarMood.of(data.sphere),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, b) {
            final wide = b.maxHeight >= 515 && b.maxWidth >= 940 && MediaQuery.textScalerOf(context).scale(14) < 20;
            final side = wide ? b.maxWidth * .195 : 0.0;
            final compact = b.maxHeight < 710;
            Widget destination(int i) {
              final (icon, name, action, hint) = nav[i];
              final selected = i == tab.value;
              final color = action == null
                  ? SonarPalette.muted.withValues(alpha: .5)
                  : selected
                  ? SonarPalette.sky
                  : SonarPalette.ink;
              final glyph = Icon(
                icon,
                color: color,
                size: 22,
                shadows: selected ? const [Shadow(color: SonarPalette.blue, blurRadius: 14)] : null,
              );
              final title = Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: SonarText.item.copyWith(color: color, fontSize: wide ? 15 : 11),
              );
              return Semantics(
                selected: selected,
                button: true,
                child: Tooltip(
                  message: hint,
                  child: Material(
                    color: wide && selected ? const Color(0xFF32294F) : Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                      side: BorderSide(color: wide && selected ? const Color(0xFF64518F) : Colors.transparent),
                    ),
                    child: InkWell(
                      onTap: action,
                      borderRadius: BorderRadius.circular(13),
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: wide ? 14 : 9, horizontal: wide ? 16 : 1),
                        child: wide
                            ? Row(
                                children: [
                                  glyph,
                                  const SizedBox(width: 16),
                                  Expanded(child: title),
                                ],
                              )
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  glyph,
                                  const SizedBox(height: 4),
                                  FittedBox(fit: BoxFit.scaleDown, child: title),
                                ],
                              ),
                      ),
                    ),
                  ),
                ),
              );
            }

            final header = Padding(
              padding: EdgeInsets.fromLTRB(wide ? 12 : 6, 4, 6, 6),
              child: Row(
                children: [
                  const _Brand(),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Sonar VPN',
                      style: TextStyle(
                        fontFamily: 'Jost',
                        fontSize: 21,
                        fontWeight: FontWeight.w600,
                        color: SonarPalette.ink,
                      ),
                    ),
                  ),
                  if (!wide)
                    IconButton(
                      tooltip: data.smart ? 'Включить всё через Sonar' : 'Включить умный режим',
                      onPressed: onMode == null ? null : () => onMode!(!data.smart),
                      icon: Icon(data.smart ? Icons.alt_route_rounded : Icons.public_rounded, color: SonarPalette.sky),
                    ),
                ],
              ),
            );
            final center = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (banner != null) banner!,
                if (tab.value == 2) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => tab.value = 0,
                      icon: const Icon(Icons.arrow_back),
                      label: const Text('На главную'),
                    ),
                  ),
                  const SizedBox(height: 14),
                  stats,
                  const SizedBox(height: 16),
                  _Metrics(data: data),
                  const SizedBox(height: 16),
                  _Server(data: data, onTap: channel),
                ] else ...[
                  _Stage(
                    data: data,
                    wide: wide,
                    height: b.maxHeight,
                    compact: compact,
                    onTap: onTap,
                    onRetry: onRetryKey,
                    onProxy: onBrowserProxy,
                  ),
                  const SizedBox(height: 14),
                  _Metrics(data: data),
                  const SizedBox(height: 12),
                  _Server(data: data, onTap: channel),
                  if (!wide)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        data.connected
                            ? 'За сеанс: ${sonarBytes(data.downTotal + data.upTotal)}  ·  ${data.smart ? 'Умный режим' : 'Всё через Sonar'}'
                            : data.smart
                            ? 'Умный режим'
                            : 'Всё через Sonar',
                        textAlign: TextAlign.center,
                        style: SonarText.hint,
                      ),
                    ),
                ],
              ],
            );
            Widget scroll(Widget child) => SingleChildScrollView(
              primary: false,
              child: Padding(padding: const EdgeInsets.only(bottom: 12), child: child),
            );
            if (!wide) {
              return Column(
                children: [
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: header),
                  Expanded(
                    child: scroll(
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 580),
                          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: center),
                        ),
                      ),
                    ),
                  ),
                  DecoratedBox(
                    decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: SonarPalette.line)),
                    ),
                    child: Row(
                      children: [
                        for (final i in [0, 1, 2, 4]) Expanded(child: destination(i)),
                      ],
                    ),
                  ),
                ],
              );
            }
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1440),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: side.clamp(180.0, 238.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            header,
                            const SizedBox(height: 36),
                            for (final i in [0, 1, 3, 2, 4])
                              Padding(padding: const EdgeInsets.only(bottom: 6), child: destination(i)),
                            const Spacer(),
                            Padding(
                              padding: const EdgeInsets.only(left: 14, bottom: 12),
                              child: Text(
                                data.version.isEmpty ? 'Sonar VPN' : 'Sonar VPN  ·  ${data.version}',
                                style: SonarText.hint,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        flex: 17,
                        child: Container(
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            color: SonarPalette.canvas,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: SonarPalette.line),
                          ),
                          child: scroll(Padding(padding: const EdgeInsets.fromLTRB(18, 16, 18, 4), child: center)),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        flex: 10,
                        child: scroll(
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (tab.value == 0) ...[stats, const SizedBox(height: 16)],
                              mode,
                              const SizedBox(height: 16),
                              Container(
                                decoration: sonarGlass(),
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const _Title(Icons.bolt_outlined, 'Быстрое подключение'),
                                    const SizedBox(height: 14),
                                    _Server(
                                      data: data,
                                      onTap: data.connected
                                          ? channel
                                          : data.tappable
                                          ? onTap
                                          : null,
                                      quick: true,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand();
  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: -.62,
    child: SizedBox(
      width: 36,
      height: 36,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final width in [19.0, 37.0, 19.0])
            Container(
              width: width,
              height: 6,
              margin: const EdgeInsets.symmetric(vertical: 1.6),
              decoration: const BoxDecoration(
                borderRadius: BorderRadius.all(Radius.elliptical(20, 5)),
                gradient: LinearGradient(colors: [Color(0xFF8557F7), Color(0xFFEDE5FF)]),
              ),
            ),
        ],
      ),
    ),
  );
}

class _Stage extends StatelessWidget {
  const _Stage({
    required this.data,
    required this.wide,
    required this.compact,
    required this.height,
    this.onTap,
    this.onRetry,
    this.onProxy,
  });
  final SonarHomeData data;
  final bool wide;
  final bool compact;
  final double height;
  final VoidCallback? onTap;
  final VoidCallback? onRetry;
  final VoidCallback? onProxy;
  @override
  Widget build(BuildContext context) {
    final action = switch (data.sphere) {
      SphereState.connected => 'Отключить',
      SphereState.connecting => data.tappable ? 'Остановить' : 'Подключение…',
      SphereState.failed => 'Подключить снова',
      SphereState.idle => 'Подключить',
    };
    final bad = data.sphere == SphereState.failed || onProxy != null || data.canRetryKey;
    final tap = data.tappable ? onTap : null;
    final status = Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              bad
                  ? Icons.warning_amber_rounded
                  : data.connected
                  ? Icons.verified_user_outlined
                  : Icons.shield_outlined,
              color: bad
                  ? SonarPalette.failure
                  : data.connected && data.ping > 0
                  ? SonarPalette.success
                  : SonarPalette.sky,
              size: wide ? 30 : 24,
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                data.title,
                textAlign: TextAlign.center,
                style: SonarText.title.copyWith(fontSize: wide ? 27 : 22, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          bad ||
                  data.sphere == SphereState.connecting ||
                  data.title.contains('Прокси') ||
                  data.title.contains('не ответил')
              ? data.subtitle
              : 'Германия   ·   Франкфурт',
          textAlign: TextAlign.center,
          style: SonarText.body,
        ),
      ],
    );
    final globe = SizedBox(
      width: double.infinity,
      height: wide ? (height * .29).clamp(170.0, 320.0) : ((height - 580) * .56 + 91).clamp(95.0, 285.0),
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
          stops: [0, .15, .68, 1],
        ).createShader(bounds),
        child: const Image(
          image: AssetImage('assets/images/sonar-earth.png'),
          fit: BoxFit.cover,
          alignment: Alignment(0, -.52),
        ),
      ),
    );
    return Column(
      children: [
        if (wide) ...[
          const SizedBox(height: 12),
          status,
          globe,
        ] else ...[
          globe,
          status,
          SizedBox(height: compact ? 13 : 30),
        ],
        SonarSphere(
          state: data.sphere,
          size: compact
              ? 92
              : wide
              ? 118
              : 124,
          onTap: tap,
          semanticLabel: action,
        ),
        FilledButton(
          onPressed: tap,
          style: FilledButton.styleFrom(
            backgroundColor: Colors.transparent,
            disabledBackgroundColor: Colors.transparent,
            foregroundColor: SonarPalette.sky,
            disabledForegroundColor: SonarPalette.muted,
            textStyle: SonarText.item.copyWith(fontSize: 14),
            minimumSize: const Size(100, 40),
          ),
          child: Text(action),
        ),
        if (data.canRetryKey) OutlinedButton(onPressed: onRetry, child: Text(data.retryLabel)),
        if (onProxy != null) TextButton(onPressed: onProxy, child: const Text('Включить прокси для браузера')),
        if (!data.connected && !data.tappable)
          const Text('Показатели появятся после подключения.', style: SonarText.hint),
      ],
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.icon, this.title);
  final IconData icon;
  final String title;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 22, color: SonarPalette.sky),
      const SizedBox(width: 9),
      Flexible(child: Text(title, style: SonarText.item)),
    ],
  );
}

class _Metrics extends StatelessWidget {
  const _Metrics({required this.data});
  final SonarHomeData data;
  @override
  Widget build(BuildContext context) {
    Widget metric(IconData icon, String name, String value) => Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: SonarPalette.sky, size: 19),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: SonarText.value.copyWith(fontSize: 15)),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(name, style: SonarText.hint),
          ),
        ],
      ),
    );
    final divider = Container(height: 34, width: 1, color: SonarPalette.line);
    return Container(
      decoration: sonarGlass(),
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      child: Row(
        children: [
          metric(Icons.south_rounded, 'Загрузка', data.connected ? sonarSpeed(data.down) : '—'),
          divider,
          metric(Icons.north_rounded, 'Отправка', data.connected ? sonarSpeed(data.up) : '—'),
          divider,
          metric(Icons.monitor_heart_outlined, 'Пинг', data.connected && data.ping > 0 ? '${data.ping} мс' : '—'),
        ],
      ),
    );
  }
}

class _Server extends StatelessWidget {
  const _Server({required this.data, this.onTap, this.quick = false});
  final SonarHomeData data;
  final VoidCallback? onTap;
  final bool quick;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: sonarGlass(active: quick),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 29,
              height: 29,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFF08080C),
                    Color(0xFF08080C),
                    Color(0xFFF93642),
                    Color(0xFFF93642),
                    Color(0xFFFFCC47),
                    Color(0xFFFFCC47),
                  ],
                  stops: [0, .33, .33, .67, .67, 1],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(quick ? 'Германия' : 'Германия — Франкфурт', style: SonarText.item.copyWith(fontSize: 15)),
                  if (!quick) Text(data.channel, style: SonarText.hint),
                ],
              ),
            ),
            if (data.connected && data.ping > 0)
              Icon(Icons.signal_cellular_alt, color: sonarPingColor(data.ping), size: 22),
            const SizedBox(width: 8),
            Icon(quick && !data.connected ? Icons.play_arrow_rounded : Icons.expand_more, color: SonarPalette.sky),
          ],
        ),
      ),
    ),
  );
}

class _Mode extends StatelessWidget {
  const _Mode({required this.data, this.onMode});
  final SonarHomeData data;
  final ValueChanged<bool>? onMode;
  @override
  Widget build(BuildContext context) => Container(
    decoration: sonarGlass(),
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Title(Icons.alt_route_rounded, 'Маршрут'),
        const SizedBox(height: 12),
        for (final smart in [true, false])
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: TextButton(
              onPressed: onMode == null ? null : () => onMode!(smart),
              style: TextButton.styleFrom(
                backgroundColor: smart == data.smart ? const Color(0xFF35294F) : Colors.transparent,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
              ),
              child: Row(
                children: [
                  Icon(
                    smart == data.smart ? Icons.radio_button_checked : Icons.radio_button_off,
                    size: 18,
                    color: SonarPalette.blueDeep,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      smart ? 'Умный режим' : 'Всё через Sonar',
                      style: SonarText.item.copyWith(fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
          ),
        Text(
          data.smart
              ? 'Только выбранные сервисы через VPN. Игры и российские сайты напрямую.'
              : 'Через VPN идёт весь трафик, кроме российских сайтов.',
          style: SonarText.hint,
        ),
      ],
    ),
  );
}

class _Traffic extends HookWidget {
  const _Traffic({required this.data, required this.samples});
  final SonarHomeData data;
  final List<int> samples;
  @override
  Widget build(BuildContext context) {
    final tick = useState(0);
    useEffect(() {
      if (data.connectedSince == null) return null;
      final timer = Timer.periodic(const Duration(seconds: 1), (_) => tick.value++);
      return timer.cancel;
    }, [data.connectedSince]);
    return Container(
      decoration: sonarGlass(),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Title(Icons.monitor_heart_outlined, 'Трафик за сеанс'),
          const SizedBox(height: 12),
          Text(sonarBytes(data.upTotal + data.downTotal), style: SonarText.title.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 16,
            children: [
              Text('Вход  ${sonarBytes(data.downTotal)}', style: SonarText.hint.copyWith(color: SonarPalette.success)),
              Text('Выход  ${sonarBytes(data.upTotal)}', style: SonarText.hint.copyWith(color: SonarPalette.sky)),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 64,
            child: CustomPaint(painter: _Chart(samples)),
          ),
          const SizedBox(height: 10),
          Text(
            data.connectedSince == null
                ? 'График появится после подключения'
                : 'В сети  ·  ${sonarElapsed(DateTime.now().difference(data.connectedSince!))}',
            style: SonarText.hint,
          ),
        ],
      ),
    );
  }
}

class _Chart extends CustomPainter {
  const _Chart(this.values);
  final List<int> values;
  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 1; i <= 3; i++) {
      final y = size.height * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), Paint()..color = SonarPalette.line);
    }
    if (values.length < 2) return;
    final max = values.fold<int>(1, (a, b) => a > b ? a : b);
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = i * size.width / (values.length - 1);
      final y = (size.height - 3) * (1 - values[i] / max) + 1;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = SonarPalette.blueDeep
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
    path
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xAA8A4EF7), Color(0x088A4EF7)],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_Chart oldDelegate) => values != oldDelegate.values;
}
