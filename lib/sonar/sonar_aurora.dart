import 'package:flutter/material.dart';
import 'package:hiddify/sonar/sonar_style.dart';

/// Still, inexpensive backdrop. Connection activity belongs to the power control.
class SonarAurora extends StatelessWidget {
  const SonarAurora({super.key, required this.mood, this.child, this.calm = false});
  final SonarMood mood;
  final Widget? child;
  final bool calm;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: SonarPalette.canvas,
      gradient: calm
          ? const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [SonarPalette.canvas, Color(0xFFE8F0FC)],
            )
          : SonarPalette.hero,
    ),
    child: child,
  );
}
