import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:hiddify/sonar/sonar_sphere.dart';

/// Shared night palette for the dashboard, channels and settings.
abstract class SonarPalette {
  static const sky = Color(0xFFC9BAFF);
  static const blue = Color(0xFFAF80FF);
  static const blueDeep = Color(0xFFC6ABFF);
  static const canvas = Color(0xFF090912);
  static const ink = Color(0xFFF9F8FF);
  static const muted = Color(0xFFB8B8D0);
  static const line = Color(0xFF33334A);
  static const white = Colors.white;
  static const success = Color(0xFF78ED97);
  static const failure = Color(0xFFFF8CA5);
  static const hero = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF17142B), Color(0xFF090912), Color(0xFF0A0913)],
  );
}

/// Цвет и энергия экрана: от них зависят и фон, и капля. Меняются плавно.
@immutable
class SonarMood {
  const SonarMood(this.primary, this.secondary, this.energy);

  final Color primary;
  final Color secondary;

  /// 0 тишина, 1 подключено и всё течёт
  final double energy;

  static const idle = SonarMood(SonarPalette.sky, SonarPalette.blue, .38);
  static const connecting = SonarMood(Color(0xFF63D1F2), SonarPalette.blueDeep, .7);
  static const connected = SonarMood(Color(0xFF7DE6F4), SonarPalette.blue, 1);
  static const failed = SonarMood(Color(0xFFDA6A83), SonarPalette.blueDeep, .5);

  static SonarMood of(SphereState s) => switch (s) {
    SphereState.idle => idle,
    SphereState.connecting => connecting,
    SphereState.connected => connected,
    SphereState.failed => failed,
  };

  factory SonarMood.lerp(SonarMood a, SonarMood b, double t) => SonarMood(
    Color.lerp(a.primary, b.primary, t)!,
    Color.lerp(a.secondary, b.secondary, t)!,
    lerpDouble(a.energy, b.energy, t)!,
  );

  @override
  bool operator ==(Object other) =>
      other is SonarMood && other.primary == primary && other.secondary == secondary && other.energy == energy;

  @override
  int get hashCode => Object.hash(primary, secondary, energy);
}

class SonarMoodTween extends Tween<SonarMood> {
  SonarMoodTween({super.begin, super.end});

  @override
  SonarMood lerp(double t) => SonarMood.lerp(begin!, end!, t);
}

abstract class SonarText {
  static const _f = 'Jost';
  static const title = TextStyle(
    fontFamily: _f,
    fontSize: 30,
    fontWeight: FontWeight.w400,
    height: 1.15,
    letterSpacing: -.2,
    color: SonarPalette.ink,
  );
  static const body = TextStyle(fontFamily: _f, fontSize: 15, height: 1.5, color: SonarPalette.muted);
  static const label = TextStyle(
    fontFamily: _f,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    letterSpacing: .7,
    color: SonarPalette.muted,
  );
  static const value = TextStyle(
    fontFamily: _f,
    fontSize: 17,
    fontWeight: FontWeight.w500,
    color: SonarPalette.ink,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const item = TextStyle(fontFamily: _f, fontSize: 16, fontWeight: FontWeight.w500, color: SonarPalette.ink);
  static const hint = TextStyle(fontFamily: _f, fontSize: 13, height: 1.35, color: SonarPalette.muted);
}

/// Тональный слой ночной воды. Выбор читается без свечения и размытия.
BoxDecoration sonarGlass({double radius = 16, bool active = false, Color? glow}) => BoxDecoration(
  borderRadius: BorderRadius.circular(radius),
  gradient: LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: active ? const [Color(0xFF392C5E), Color(0xFF221D39)] : const [Color(0xFF191927), Color(0xFF10101D)],
  ),
  border: Border.all(color: active ? SonarPalette.blue : SonarPalette.line),
);

/// Пинг цветом: быстрый бирюзовый, средний янтарный, плохой розовый.
Color sonarPingColor(int ms) => ms <= 0
    ? SonarPalette.muted
    : ms < 90
    ? SonarPalette.success
    : ms < 220
    ? const Color(0xFFFBC76B)
    : SonarPalette.failure;

String sonarSpeed(int bytesPerSecond) {
  if (bytesPerSecond < 1024) return '$bytesPerSecond Б/с';
  if (bytesPerSecond < 1024 * 1024) return '${(bytesPerSecond / 1024).round()} КБ/с';
  final mb = bytesPerSecond / 1048576;
  return '${mb.toStringAsFixed(mb < 10 ? 1 : 0).replaceAll('.', ',')} МБ/с';
}

/// Объём по-русски: «840 КБ», «1,2 ГБ».
String sonarBytes(int bytes) {
  if (bytes < 1024) return '$bytes Б';
  const units = ['КБ', 'МБ', 'ГБ', 'ТБ'];
  var v = bytes / 1024;
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  final digits = v < 10 && i > 0 ? 1 : 0;
  return '${v.toStringAsFixed(digits).replaceAll('.', ',')} ${units[i]}';
}

/// Промежуток по-русски: «10 мин», «2 ч».
String sonarDuration(Duration d) {
  if (d.inMinutes < 1) return '${d.inSeconds} с';
  if (d.inMinutes < 60 || d.inMinutes % 60 != 0) return '${d.inMinutes} мин';
  return '${d.inHours} ч';
}

String sonarElapsed(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}
