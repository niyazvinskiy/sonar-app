import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hiddify/sonar/sonar_style.dart';

enum SphereState { idle, connecting, connected, failed }

/// Glass-blue power control, seated in a porcelain ring at the panel seam.
class SonarSphere extends StatelessWidget {
  const SonarSphere({super.key, required this.state, this.mood, this.onTap, this.size = 190, this.semanticLabel});
  final SphereState state;
  final SonarMood? mood;
  final VoidCallback? onTap;
  final double size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final failed = state == SphereState.failed;
    return Semantics(
      label: semanticLabel,
      button: true,
      enabled: onTap != null,
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
          child: Padding(
            padding: EdgeInsets.all(size * .145),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const RadialGradient(
                  center: Alignment(-.25, -.45),
                  radius: 1.05,
                  colors: [Color(0xFF69D4F1), Color(0xFF1EACE4), Color(0xFF2273DC), Color(0xFF90E1F7)],
                  stops: [0, .45, .8, 1],
                ),
                border: Border.all(color: const Color(0xFFB4EDFC), width: 2),
                boxShadow: const [BoxShadow(color: Color(0x493482D2), blurRadius: 16, offset: Offset(0, 9))],
              ),
              child: Material(
                color: Colors.transparent,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onTap == null
                      ? null
                      : () {
                          HapticFeedback.selectionClick();
                          onTap!();
                        },
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (state == SphereState.connecting)
                        SizedBox.square(
                          dimension: size * .5,
                          child: CircularProgressIndicator(
                            value: reduced ? .7 : null,
                            color: Colors.white,
                            backgroundColor: Colors.white24,
                            strokeWidth: 2,
                          ),
                        ),
                      Icon(
                        failed ? Icons.refresh_rounded : Icons.power_settings_new_rounded,
                        size: size * .31,
                        color: onTap == null ? const Color(0xFFC6EAF9) : const Color(0xFFD6FCFF),
                      ),
                      Positioned(
                        top: size * .055,
                        child: Container(
                          width: size * .31,
                          height: size * .06,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(80),
                            gradient: const LinearGradient(colors: [Colors.white10, Colors.white54, Colors.white10]),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
