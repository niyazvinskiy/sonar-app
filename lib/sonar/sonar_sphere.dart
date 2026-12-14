import 'package:flutter/material.dart';
import 'package:hiddify/sonar/sonar_style.dart';

enum SphereState { idle, connecting, connected, failed }

/// Power control with a luminous rim and a separate pending state.
class SonarSphere extends StatelessWidget {
  const SonarSphere({super.key, required this.state, this.mood, this.onTap, this.size = 190, this.semanticLabel});
  final SphereState state;
  final SonarMood? mood;
  final VoidCallback? onTap;
  final double size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final busy = state == SphereState.connecting;
    final glow = state == SphereState.failed ? SonarPalette.failure : SonarPalette.blue;
    final live = state == SphereState.connected;
    return Semantics(
      label: semanticLabel,
      button: true,
      enabled: onTap != null,
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * .027),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: SweepGradient(colors: [glow, const Color(0xFF9C59FF), glow, Colors.white, glow]),
          boxShadow: [
            BoxShadow(
              color: glow.withValues(alpha: live ? .52 : .27),
              blurRadius: size * .27,
              spreadRadius: 2,
            ),
            BoxShadow(color: glow.withValues(alpha: .14), blurRadius: size * .5, spreadRadius: 8),
          ],
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [const Color(0xFF171329), const Color(0xFF0C0B19), const Color(0xFF302059), glow],
              stops: const [0, .65, .89, 1],
            ),
          ),
          child: Material(
            color: Colors.transparent,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: Center(
                child: busy && !MediaQuery.disableAnimationsOf(context)
                    ? SizedBox.square(
                        dimension: size * .34,
                        child: const CircularProgressIndicator(strokeWidth: 3, color: Colors.white),
                      )
                    : Icon(
                        busy ? Icons.stop_rounded : Icons.power_settings_new_rounded,
                        color: Colors.white,
                        size: size * .41,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
