import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:creative_scan/app/router/app_router.dart';
import 'package:creative_scan/app/theme/app_theme.dart';
import 'package:creative_scan/app/theme/theme_controller.dart';
import 'package:creative_scan/core/constants/app_constants.dart';

/// Root widget for Creative Scan.
class CreativeScanApp extends ConsumerWidget {
  const CreativeScanApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themePreference = ref.watch(themePreferenceProvider);
    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: themePreference == AppThemePreference.amoled
          ? AppTheme.amoled()
          : AppTheme.dark(),
      themeMode: themePreference.toThemeMode(),
      routerConfig: router,
    );
  }
}
