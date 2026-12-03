import 'package:dartx/dartx.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/app_info/app_info_provider.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/gen/assets.gen.dart';
import 'package:hiddify/sonar/sonar.dart';
import 'package:hiddify/sonar/sonar_home.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class HomePage extends HookConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Sonar: сфера вместо карточки профиля и кнопки Hiddify
    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: const Color(Sonar.night0),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: Colors.white,
        systemOverlayStyle: SystemUiOverlayStyle.light.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: const Color(0xFF3279F5),
          systemNavigationBarIconBrightness: Brightness.light,
        ),
        titleSpacing: 20,
        title: Row(
          children: [
            Assets.images.logo.svg(height: 26),
            const Gap(10),
            const Text(
              'Sonar',
              style: TextStyle(fontFamily: 'Jost', fontSize: 24, fontWeight: FontWeight.w600),
            ),
            const Gap(10),
            const Flexible(child: AppVersionLabel(color: Color(0xFF08243A))),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Настройки',
            icon: const Icon(Icons.tune_rounded),
            onPressed: () => context.go('/settings'),
          ),
          const Gap(8),
        ],
      ),
      body: const SonarHome(),
    );
  }
}

class AppVersionLabel extends HookConsumerWidget {
  const AppVersionLabel({super.key, this.color});

  final Color? color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final theme = Theme.of(context);

    final version = ref.watch(appInfoProvider).requireValue.presentVersion;
    if (version.isBlank) return const SizedBox();

    return Semantics(
      label: t.common.version,
      button: false,
      child: Text(
        version,
        textDirection: TextDirection.ltr,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(color: color ?? const Color(Sonar.feather).withValues(alpha: .7)),
      ),
    );
  }
}
