import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// User-selectable theme options including true-black AMOLED mode.
enum AppThemePreference {
  system('System', 'Match device appearance'),
  light('Light', 'Bright blue and white workspace'),
  dark('Dark', 'Low-light slate theme'),
  amoled('AMOLED Black', 'True black background for OLED screens');

  const AppThemePreference(this.label, this.description);

  final String label;
  final String description;

  ThemeMode toThemeMode() {
    switch (this) {
      case AppThemePreference.system:
        return ThemeMode.system;
      case AppThemePreference.light:
        return ThemeMode.light;
      case AppThemePreference.dark:
      case AppThemePreference.amoled:
        return ThemeMode.dark;
    }
  }
}

/// Manages active theme mode in memory during Stage 1.
/// Persistence via Drift `app_settings` is wired in [themePreferenceProvider].
class ThemePreferenceNotifier extends Notifier<AppThemePreference> {
  @override
  AppThemePreference build() => AppThemePreference.system;

  void setPreference(AppThemePreference preference) {
    state = preference;
  }
}

final themePreferenceProvider =
    NotifierProvider<ThemePreferenceNotifier, AppThemePreference>(
      ThemePreferenceNotifier.new,
    );
