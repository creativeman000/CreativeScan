import 'package:flutter/material.dart';

/// Spacing, radius, and responsive breakpoint tokens synced with `DESIGN.md`.
abstract final class AppSpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;

  static const double cardRadius = 20;
  static const double buttonRadius = 14;
  static const double chipRadius = 12;
  static const double minTouchTarget = 48;
  static const double tabletBreakpoint = 720;
  static const double extendedRailBreakpoint = 1024;
}

/// Color tokens synced directly with Stitch `DESIGN.md` (Light, Dark & AMOLED).
abstract final class AppColors {
  // Brand cobalt family
  static const Color primary = Color(0xFF003FB1);
  static const Color primaryContainer = Color(0xFF1A56DB);
  static const Color primaryGlow = Color(0xFF3B6EF2);
  static const Color primaryLight = Color(0xFFB5C4FF);
  static const Color secondary = Color(0xFF4B5C92);
  static const Color secondaryContainerLight = Color(0xFFDBE1FF);
  static const Color onSecondaryContainerLight = Color(0xFF1B2D61);
  static const Color secondaryContainerDark = Color(0xFF334479);

  // Light surfaces
  static const Color lightBackground = Color(0xFFFAF8FF);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceLow = Color(0xFFF3F3FE);
  static const Color lightSurfaceHigh = Color(0xFFE7E7F3);
  static const Color lightSurfaceHighest = Color(0xFFE2E1ED);
  static const Color lightOutline = Color(0xFFC3C5D7);
  static const Color lightText = Color(0xFF191B23);
  static const Color lightTextMuted = Color(0xFF434654);

  // Dark surfaces
  static const Color darkBackground = Color(0xFF11131B);
  static const Color darkSurface = Color(0xFF1D1F27);
  static const Color darkSurfaceLow = Color(0xFF191B23);
  static const Color darkSurfaceHigh = Color(0xFF282A32);
  static const Color darkOutline = Color(0xFF33343D);
  static const Color darkText = Color(0xFFE2E1ED);
  static const Color darkTextMuted = Color(0xFF9EA2B5);

  // True-black AMOLED surfaces
  static const Color amoledBackground = Color(0xFF000000);
  static const Color amoledSurfaceLow = Color(0xFF0A0C12);
  static const Color amoledSurface = Color(0xFF12151E);
  static const Color amoledOutline = Color(0xFF242938);

  // Semantic colors
  static const Color success = Color(0xFF0F766E);
  static const Color successContainer = Color(0xFFCCFBF1);
  static const Color onSuccessContainer = Color(0xFF115E59);
  static const Color warning = Color(0xFFB45309);
  static const Color warningContainer = Color(0xFFFEF3C7);
  static const Color onWarningContainer = Color(0xFF78350F);
  static const Color error = Color(0xFFBA1A1A);
  static const Color errorDark = Color(0xFFFFB4AB);
  static const Color privacyAccent = Color(0xFF0F766E);
  static const Color scanBeamTeal = Color(0xFF2DD4BF);
}
