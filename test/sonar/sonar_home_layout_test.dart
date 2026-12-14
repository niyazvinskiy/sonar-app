import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/sonar/sonar_home_view.dart';
import 'package:hiddify/sonar/sonar_settings.dart';
import 'package:hiddify/sonar/sonar_sphere.dart';

const _connected = SonarHomeData(
  sphere: SphereState.connected,
  title: 'Всё открыто',
  subtitle: 'Основной · через Sonar только заблокированное',
  channel: 'Основной',
  ping: 51,
  down: 2516582,
  up: 131072,
  downTotal: 1288490188,
  upTotal: 88080384,
);

Widget _app(Widget child, {double scale = 1, bool reducedMotion = true}) => MaterialApp(
  theme: ThemeData.dark(),
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(scale), disableAnimations: reducedMotion),
    child: Scaffold(body: child),
  ),
);

void main() {
  testWidgets('wide dashboard keeps quick actions, protection and statistics reachable', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var actions = 0;
    await tester.pumpWidget(
      _app(SonarHomeView(data: _connected, onReconnect: () => actions++, onAuto: () => actions++)),
    );
    await tester.tap(find.text('Выбрать лучший канал'));
    await tester.tap(find.text('Переподключить'));
    expect(actions, 2);
    await tester.tap(find.text('Безопасность'));
    await tester.pump();
    expect(find.text('Канал  ·  Основной'), findsOneWidget);
    await tester.tap(find.text('Статистика'));
    await tester.pump();
    expect(find.text('Трафик за сеанс'), findsOneWidget);
    await tester.tap(find.text('Главная'));
    await tester.pump();
    expect(find.text('Трафик в реальном времени'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('connection, mode and channel actions keep their callbacks', (tester) async {
    tester.view.physicalSize = const Size(1080, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var disconnected = false;
    var channel = false;
    bool? mode;
    await tester.pumpWidget(
      _app(
        SonarHomeView(
          data: _connected,
          onTap: () => disconnected = true,
          onMode: (value) => mode = value,
          onChannel: () => channel = true,
        ),
      ),
    );
    await tester.tap(find.text('Отключить'));
    await tester.tap(find.text('Всё через Sonar'));
    await tester.tap(find.text('Основной'));
    expect(disconnected, isTrue);
    expect(mode, isFalse);
    expect(channel, isTrue);
    expect(find.text('51 мс'), findsOneWidget);
    expect(find.textContaining('Хельсинки'), findsNothing);
  });

  testWidgets('connecting disables the action when data forbids stopping', (tester) async {
    await tester.pumpWidget(
      _app(
        SonarHomeView(
          data: const SonarHomeData(sphere: SphereState.connecting, title: 'Подключаю…', subtitle: '', tappable: false),
          onTap: () => fail('Disabled action must not connect twice'),
        ),
      ),
    );
    final button = tester.widget<FilledButton>(find.byWidgetPredicate((widget) => widget is FilledButton));
    expect(button.onPressed, isNull);
    expect(find.text('Подключение…'), findsOneWidget);
    expect(find.text('Показатели появятся после подключения.'), findsOneWidget);
  });

  testWidgets('a pending connection can be cancelled and bottom pills use real actions', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var stopped = 0;
    var channels = 0;
    var settings = 0;
    bool? routing;
    await tester.pumpWidget(
      _app(
        SonarHomeView(
          data: const SonarHomeData(sphere: SphereState.connecting, title: 'Подключаю…', subtitle: ''),
          onTap: () => stopped++,
          onChannel: () => channels++,
          onSettings: () => settings++,
          onMode: (value) => routing = value,
        ),
      ),
    );
    await tester.tap(find.text('Остановить'));
    await tester.tap(find.byTooltip('Выбрать канал'));
    await tester.tap(find.byTooltip('Включить всё через Sonar'));
    await tester.tap(find.byTooltip('Настройки'));
    expect(stopped, 1);
    expect(channels, 1);
    expect(settings, 1);
    expect(routing, isFalse);
    expect(tester.takeException(), isNull);
  });

  for (final scale in [1.0, 1.8]) {
    testWidgets('380px window keeps controls reachable at text scale $scale', (tester) async {
      tester.view.physicalSize = const Size(380, 620);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          SonarHomeView(data: _connected, onTap: () {}, onChannel: () {}, onMode: (_) {}),
          scale: scale,
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Отключить'));
      await tester.tap(find.text('Отключить'));
      await tester.ensureVisible(find.text('Основной'));
      await tester.tap(find.text('Основной'));
      await tester.ensureVisible(find.textContaining('За сеанс:'));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('reduced motion stops both ambient and sphere animation', (tester) async {
    await tester.pumpWidget(_app(const SonarHomeView(data: _connected)));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings row wraps long explanations in narrow enlarged layout', (tester) async {
    tester.view.physicalSize = const Size(380, 620);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        SingleChildScrollView(
          child: SonarSettingsGroup(
            children: [
              SonarSettingsTile(
                icon: Icons.power_settings_new_rounded,
                title: 'Запускать вместе с Windows',
                subtitle: 'Sonar будет запускаться при входе в вашу учётную запись.',
                trailing: Switch(value: true, onChanged: (_) {}),
              ),
            ],
          ),
        ),
        scale: 1.8,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Запускать вместе с Windows'), findsOneWidget);
    expect(find.byType(Switch), findsOneWidget);
  });
}
