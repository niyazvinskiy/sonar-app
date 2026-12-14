part of 'sonar_home_view.dart';

class _Desktop extends HookWidget {
  const _Desktop({
    required this.home,
    required this.history,
    required this.stats,
    required this.mode,
    required this.openRules,
  });
  final SonarHomeView home;
  final List<(int, int)> history;
  final Widget stats;
  final Widget mode;
  final VoidCallback openRules;

  @override
  Widget build(BuildContext context) {
    final d = home.data;
    final page = useState(0);
    final advanced = useState(false);
    final channel = d.channelEnabled ? home.onChannel : null;
    final tap = d.tappable ? home.onTap : null;
    final live = d.connected && d.ping > 0;
    final proxy = d.title.contains('Прокси');
    final bad = d.sphere == SphereState.failed || d.canRetryKey || home.onBrowserProxy != null;
    final accent = bad
        ? SonarPalette.failure
        : live
        ? SonarPalette.success
        : SonarPalette.blue;
    final action = switch (d.sphere) {
      SphereState.connected => 'Отключить',
      SphereState.connecting => d.tappable ? 'Остановить' : 'Подключение…',
      SphereState.failed => 'Подключить снова',
      SphereState.idle => 'Подключить',
    };
    return LayoutBuilder(
      builder: (context, b) {
        final w = b.maxWidth.clamp(940.0, 1700.0);
        final h = b.maxHeight.clamp(610.0, 1060.0);
        final small = h < 790 || w < 1180;
        final gap = small ? 10.0 : 17.0;
        final pad = small ? 12.0 : 18.0;
        final radius = BorderRadius.circular(14);
        final rail = (w * .17).clamp(182.0, 258.0);
        final controls = (w * .295).clamp(296.0, 480.0);
        final size = (h * .17).clamp(100.0, 172.0);
        Widget label(String text, {double? size, Color? color, bool bold = false}) => Text(
          text,
          style: SonarText.body.copyWith(
            fontSize: size ?? (small ? 13 : 15),
            height: 1.28,
            color: color ?? SonarPalette.ink,
            fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
          ),
        );
        Widget card(List<Widget> children) => Container(
          padding: EdgeInsets.all(pad),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF151522), Color(0xFF0D0D19)],
            ),
            border: Border.all(color: const Color(0xFF2A293E)),
            borderRadius: radius,
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        );
        Widget heading(String text) => Padding(
          padding: EdgeInsets.only(bottom: gap),
          child: label(text, size: small ? 15 : 17, bold: true),
        );
        Widget control(IconData icon, String name, VoidCallback? fn, {bool selected = false, bool vertical = false}) {
          final color = fn == null
              ? const Color(0xFF818096)
              : selected
              ? Colors.white
              : const Color(0xFFE0DCF3);
          final glyph = Icon(
            icon,
            color: color,
            size: vertical ? 23 : 21,
            shadows: selected ? const [Shadow(color: Color(0xFFAA7AFF), blurRadius: 12)] : null,
          );
          final text = Text(
            name,
            textAlign: vertical ? TextAlign.center : TextAlign.start,
            style: SonarText.body.copyWith(
              height: 1.2,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              fontSize: vertical ? (small ? 11 : 13) : (small ? 13 : 15),
              color: color,
            ),
          );
          return Material(
            color: Colors.transparent,
            child: Ink(
              decoration: BoxDecoration(
                borderRadius: radius,
                gradient: selected ? const LinearGradient(colors: [Color(0xFF413073), Color(0xFF201B37)]) : null,
                color: !selected && vertical ? const Color(0xFF1A192A) : null,
                border: Border.all(
                  color: selected
                      ? const Color(0xFF694AAA)
                      : vertical
                      ? SonarPalette.line
                      : Colors.transparent,
                ),
              ),
              child: InkWell(
                onTap: fn,
                borderRadius: radius,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: vertical ? 3 : 12, vertical: small ? 10 : 14),
                  child: vertical
                      ? Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            glyph,
                            const SizedBox(height: 8),
                            FittedBox(fit: BoxFit.scaleDown, child: text),
                          ],
                        )
                      : Row(
                          children: [
                            glyph,
                            SizedBox(width: gap),
                            Expanded(
                              child: FittedBox(alignment: Alignment.centerLeft, fit: BoxFit.scaleDown, child: text),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          );
        }

        final sidebar = Container(
          width: rail,
          decoration: const BoxDecoration(
            border: Border(right: BorderSide(color: Color(0xFF232238))),
            gradient: RadialGradient(
              center: Alignment(-.7, .58),
              radius: .96,
              colors: [Color(0xFF302056), Color(0xFF100F20), Color(0xFF0D0D17)],
            ),
          ),
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: b.maxHeight),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(pad, h * .045, pad, h * .052),
                      child: Row(
                        children: [
                          const _Brand(),
                          SizedBox(width: gap),
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  label('Sonar VPN', size: 22, bold: true),
                                  label('Secure  ·  Fast  ·  Global', size: 12, color: SonarPalette.muted),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Column(
                        children: [
                          control(Icons.home_outlined, 'Главная', () => page.value = 0, selected: page.value == 0),
                          SizedBox(height: gap * .5),
                          control(Icons.layers_outlined, 'Серверы', channel),
                          SizedBox(height: gap * .5),
                          control(Icons.swap_horiz_rounded, 'Маршрутизация', openRules),
                          SizedBox(height: gap * .5),
                          control(
                            Icons.verified_user_outlined,
                            'Безопасность',
                            () => page.value = 1,
                            selected: page.value == 1,
                          ),
                          SizedBox(height: gap * .5),
                          control(
                            Icons.bar_chart_rounded,
                            'Статистика',
                            () => page.value = 2,
                            selected: page.value == 2,
                          ),
                          SizedBox(height: gap * .5),
                          control(Icons.settings_outlined, 'Настройки', home.onSettings),
                        ],
                      ),
                    ),
                    const Spacer(),
                    SizedBox(
                      height: h * .11,
                      child: const CustomPaint(painter: _Waves()),
                    ),
                    Padding(
                      padding: EdgeInsets.all(pad),
                      child: card([
                        Row(
                          children: [
                            const Icon(Icons.timer_outlined, color: SonarPalette.sky, size: 19),
                            const SizedBox(width: 8),
                            label('Сеанс', bold: true),
                          ],
                        ),
                        const SizedBox(height: 5),
                        label(
                          d.connectedSince == null
                              ? 'Нет подключения'
                              : sonarElapsed(DateTime.now().difference(d.connectedSince!)),
                          color: SonarPalette.sky,
                        ),
                      ]),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(pad, 0, pad, pad),
                      child: Row(
                        children: [
                          const Icon(Icons.account_circle_outlined, color: SonarPalette.sky),
                          const SizedBox(width: 8),
                          Expanded(child: label('Sonar  ${d.version}', size: 13, color: SonarPalette.muted)),
                          IconButton(
                            onPressed: home.onSettings,
                            tooltip: 'Настройки',
                            icon: const Icon(Icons.more_horiz, color: SonarPalette.sky),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        String rate(int bytes) {
          final mb = bytes * 8 / 1000000;
          return '${mb.toStringAsFixed(mb < 10 ? 1 : 0).replaceAll(".", ",")} Мбит/с';
        }

        Widget metric(IconData icon, String name, String value, {Color color = SonarPalette.sky}) => Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              children: [
                Icon(icon, color: color, size: 24),
                const SizedBox(width: 9),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    label(name, size: 12, color: SonarPalette.muted),
                    label(value, size: 18, bold: true),
                  ],
                ),
              ],
            ),
          ),
        );
        final bar = Container(
          width: 1,
          height: 30,
          color: SonarPalette.line,
          margin: EdgeInsets.symmetric(horizontal: gap),
        );
        final metrics = card([
          Row(
            children: [
              metric(Icons.bolt_outlined, 'Загрузка', d.connected ? rate(d.down) : '—'),
              bar,
              metric(Icons.north_rounded, 'Отправка', d.connected ? rate(d.up) : '—'),
              bar,
              metric(Icons.signal_cellular_alt, 'Пинг', live ? '${d.ping} мс' : '—'),
              bar,
              metric(
                Icons.verified_user_outlined,
                'Защита',
                proxy
                    ? 'Прокси'
                    : live
                    ? 'Активна'
                    : d.connected
                    ? 'Проверка'
                    : 'Нет',
                color: accent,
              ),
            ],
          ),
        ]);
        Widget legend(Color color, String name, int value) => Row(
          children: [
            Icon(Icons.circle, size: 9, color: color),
            const SizedBox(width: 6),
            label(name, size: 12, color: SonarPalette.muted),
            const SizedBox(width: 10),
            label(d.connected ? rate(value) : '—', size: 12, bold: true),
          ],
        );
        final graph = card([
          label('Трафик в реальном времени', bold: true),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: h * .066,
                  child: history.length < 2
                      ? Align(
                          alignment: Alignment.centerLeft,
                          child: label(
                            d.connected ? 'Измеряю скорость…' : 'Нет подключения',
                            size: 12,
                            color: SonarPalette.muted,
                          ),
                        )
                      : CustomPaint(painter: _Rates(history)),
                ),
              ),
              SizedBox(width: gap),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  legend(SonarPalette.blue, 'Загрузка', d.down),
                  const SizedBox(height: 5),
                  legend(SonarPalette.muted, 'Отправка', d.up),
                ],
              ),
            ],
          ),
        ]);
        final hero = SizedBox(
          height: h * .715,
          child: Stack(
            children: [
              Positioned.fill(
                top: h * .047,
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (r) => const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.white, Colors.white, Color(0xAAFFFFFF), Colors.transparent],
                    stops: [0, .16, .44, .64, .96],
                  ).createShader(r),
                  child: const Image(
                    image: AssetImage('assets/images/sonar-earth.png'),
                    fit: BoxFit.cover,
                    alignment: Alignment(0, -.8),
                  ),
                ),
              ),
              Positioned(
                top: h * .035,
                left: pad * 1.6,
                right: 8,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    label('Добро пожаловать', size: small ? 14 : 17, color: SonarPalette.muted),
                    Text(
                      'Sonar VPN',
                      style: SonarText.title.copyWith(fontSize: small ? 39 : 54, fontWeight: FontWeight.w600),
                    ),
                    label('Приватный интернет. Без ограничений.', color: const Color(0xFFD8D5F4)),
                  ],
                ),
              ),
              Positioned(
                bottom: 0,
                left: 8,
                right: 8,
                child: Column(
                  children: [
                    DecoratedBox(
                      decoration: const BoxDecoration(
                        gradient: RadialGradient(radius: 3.25, colors: [Color(0xF6090912), Color(0x00090912)]),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.circle, color: accent, size: 13),
                              const SizedBox(width: 10),
                              Flexible(
                                child: Text(
                                  d.title,
                                  textAlign: TextAlign.center,
                                  style: SonarText.title.copyWith(
                                    fontWeight: FontWeight.w600,
                                    fontSize: small ? 22 : 27,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            bad || proxy || d.sphere == SphereState.connecting || d.title.contains('не ответил')
                                ? d.subtitle
                                : 'Германия   ·   Франкфурт',
                            textAlign: TextAlign.center,
                            style: SonarText.body.copyWith(fontSize: small ? 13 : 16),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: h * .028),
                    Tooltip(
                      message: action,
                      child: SonarSphere(state: d.sphere, size: size, semanticLabel: action, onTap: tap),
                    ),
                    SizedBox(height: gap),
                  ],
                ),
              ),
            ],
          ),
        );
        final body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (home.banner != null)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: pad),
                child: home.banner,
              ),
            if (page.value == 0)
              hero
            else
              Padding(
                padding: EdgeInsets.fromLTRB(pad, 2 * pad, pad, pad),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextButton.icon(
                      onPressed: () => page.value = 0,
                      icon: const Icon(Icons.arrow_back),
                      label: const Text('На главную'),
                    ),
                    SizedBox(height: gap),
                    heading(page.value == 1 ? 'Безопасность' : 'Статистика'),
                    if (page.value == 2)
                      stats
                    else
                      card([
                        heading(d.connected ? d.title : 'VPN отключён'),
                        label(
                          proxy
                              ? 'Защищён только трафик приложений, использующих системный прокси.'
                              : !d.connected
                              ? 'Подключитесь для защиты трафика.'
                              : d.smart
                              ? 'Через VPN идут выбранные сервисы. Остальной трафик идёт напрямую.'
                              : 'Через VPN идёт трафик за исключением прямых маршрутов.',
                        ),
                        SizedBox(height: gap),
                        label('Сервер  ·  Германия, Франкфурт', color: SonarPalette.sky),
                        if (d.connected) label('Канал  ·  ${d.channel}', color: SonarPalette.sky),
                      ]),
                  ],
                ),
              ),
            if (d.canRetryKey) TextButton(onPressed: home.onRetryKey, child: Text(d.retryLabel)),
            if (home.onBrowserProxy != null)
              TextButton(onPressed: home.onBrowserProxy, child: const Text('Включить прокси для браузера')),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: pad * 1.35),
              child: Column(
                children: [
                  metrics,
                  SizedBox(height: gap),
                  graph,
                  SizedBox(height: gap),
                ],
              ),
            ),
          ],
        );
        Widget segment(String title, IconData icon, bool value) => Expanded(
          child: TextButton(
            onPressed: () => advanced.value = value,
            style: TextButton.styleFrom(
              backgroundColor: value == advanced.value ? const Color(0xFF36265E) : Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: value == advanced.value ? const Color(0xFF8859DC) : Colors.transparent),
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                children: [
                  Icon(icon, size: 17, color: SonarPalette.sky),
                  const SizedBox(width: 5),
                  label(title, size: 13),
                ],
              ),
            ),
          ),
        );
        final quality = !d.connected
            ? 'Нет соединения'
            : !live
            ? 'Проверяем канал'
            : d.ping < 90
            ? 'Отличное'
            : d.ping < 220
            ? 'Хорошее'
            : 'Высокая задержка';
        final right = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              decoration: sonarGlass(),
              padding: const EdgeInsets.all(7),
              child: Row(
                children: [
                  segment('Быстрое подключение', Icons.bolt_outlined, false),
                  segment('Расширенный режим', Icons.grid_view_rounded, true),
                ],
              ),
            ),
            SizedBox(height: gap),
            card([
              heading('Сервер'),
              _Server(data: d, onTap: channel),
              SizedBox(height: gap),
              Container(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xff563999), Color(0xff392062), Color(0xff523097)]),
                  borderRadius: radius,
                  border: Border.all(color: const Color(0xff9666F0)),
                ),
                child: TextButton.icon(
                  onPressed: d.tappable ? home.onAuto ?? channel : null,
                  icon: const Icon(Icons.auto_awesome_outlined, color: Colors.white, size: 19),
                  label: label('Выбрать лучший канал', bold: true),
                ),
              ),
            ]),
            SizedBox(height: gap),
            if (advanced.value)
              mode
            else
              card([
                heading('Быстрые действия'),
                Row(
                  children: [
                    Expanded(child: control(Icons.refresh_rounded, 'Переподключить', home.onReconnect, vertical: true)),
                    const SizedBox(width: 6),
                    Expanded(child: control(Icons.alt_route_rounded, 'Раздельный\nтуннель', openRules, vertical: true)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: control(
                        d.connected ? Icons.pause_rounded : Icons.power_settings_new_rounded,
                        action,
                        tap,
                        vertical: true,
                      ),
                    ),
                  ],
                ),
              ]),
            SizedBox(height: gap),
            card([
              heading('Качество соединения'),
              Row(
                children: [
                  Icon(Icons.signal_cellular_alt, size: 39, color: live ? sonarPingColor(d.ping) : SonarPalette.muted),
                  SizedBox(width: gap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        label(quality, size: small ? 16 : 19, bold: true),
                        label(
                          live ? 'По задержке выбранного канала' : 'Показатели появятся после проверки',
                          size: 12,
                          color: SonarPalette.muted,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ]),
            SizedBox(height: gap),
            card([
              heading('Маршрутизация'),
              Row(
                children: [
                  for (final v in [true, false])
                    Expanded(
                      child: TextButton(
                        onPressed: home.onMode == null ? null : () => home.onMode!(v),
                        style: TextButton.styleFrom(
                          backgroundColor: v == d.smart ? const Color(0xFF332653) : Colors.transparent,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: label(v ? 'Умный режим' : 'Всё через Sonar', size: 13),
                        ),
                      ),
                    ),
                ],
              ),
              SizedBox(height: gap),
              label(
                d.smart ? 'Через VPN • YouTube, Discord, ChatGPT и другие сервисы' : 'Российские сайты идут напрямую',
                size: 12,
                color: SonarPalette.muted,
              ),
            ]),
          ],
        );
        return ColoredBox(
          color: SonarPalette.canvas,
          child: Center(
            child: SizedBox(
              width: w,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  sidebar,
                  Expanded(child: SingleChildScrollView(primary: false, child: body)),
                  SizedBox(
                    width: controls + pad,
                    child: SingleChildScrollView(
                      primary: false,
                      padding: EdgeInsets.fromLTRB(0, h * .036, pad, pad),
                      child: right,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Waves extends CustomPainter {
  const _Waves();
  @override
  void paint(Canvas canvas, Size s) {
    for (var i = 0; i < 36; i++) {
      final p = Path()
        ..moveTo(0, s.height * (.2 + i * .02))
        ..cubicTo(
          s.width * .4,
          s.height * (1 - i * .03),
          s.width * .48,
          s.height * (-.4 + i * .04),
          s.width,
          s.height * (.75 + i * .008),
        );
      canvas.drawPath(
        p,
        Paint()
          ..color = SonarPalette.blue.withValues(alpha: .42 - i * .011)
          ..style = PaintingStyle.stroke
          ..strokeWidth = .7,
      );
    }
  }

  @override
  bool shouldRepaint(_Waves oldDelegate) => false;
}

class _Rates extends CustomPainter {
  const _Rates(this.points);
  final List<(int, int)> points;
  @override
  void paint(Canvas canvas, Size s) {
    var peak = 1;
    for (final (x, y) in points) {
      if (x > peak) peak = x;
      if (y > peak) peak = y;
    }
    for (final down in [true, false]) {
      final color = down ? SonarPalette.blue : SonarPalette.muted;
      final p = Path();
      final dx = s.width / (points.length - 1);
      var last = 0.0;
      for (var i = 0; i < points.length; i++) {
        final y = (s.height - 3) * (1 - (down ? points[i].$1 : points[i].$2) / peak) + 1;
        if (i == 0) {
          p.moveTo(0, y);
        } else {
          p.cubicTo((i - .5) * dx, last, (i - .5) * dx, y, i * dx, y);
        }
        last = y;
      }
      canvas.drawPath(
        p,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
      p
        ..lineTo(s.width, s.height)
        ..lineTo(0, s.height)
        ..close();
      canvas.drawPath(
        p,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color.withValues(alpha: .32), color.withValues(alpha: 0)],
          ).createShader(Offset.zero & s),
      );
    }
  }

  @override
  bool shouldRepaint(_Rates oldDelegate) => points != oldDelegate.points;
}
