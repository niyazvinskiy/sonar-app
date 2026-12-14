import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hiddify/sonar/sonar_home.dart';
import 'package:hiddify/sonar/sonar_style.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});
  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light.copyWith(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: SonarPalette.canvas,
    ),
    child: const Scaffold(backgroundColor: SonarPalette.canvas, body: SonarHome()),
  );
}
