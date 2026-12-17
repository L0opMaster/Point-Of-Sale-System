import 'package:flutter/material.dart';

/// The waiter app's design tokens — same visual language as
/// `frontend-flutter-pos`'s `PosTheme` (brand color, spacing/radius scale,
/// AppBar/Card/Button shapes), kept as its own copy rather than a shared
/// import (see that class's doc comment: no shared package exists across
/// the app fleet, each app carries its own copy of the pattern). Only the
/// light theme is ported — this app has no dark-mode requirement.
class WaiterTheme {
  WaiterTheme._();

  // Same default brand color and persistence key (`app_main_color`, see
  // `main_color_provider.dart`) as every other app in the fleet, so a
  // color chosen in one app's Settings looks the same conceptually here.
  static Color _mainColor = const Color(0xFF009688);

  static Color get primaryGreen => _mainColor;
  static Color get primaryGreenDark => _shade(_mainColor, -0.11);
  static Color get primaryGreenLight => _shade(_mainColor, 0.35);

  /// Called from main.dart on every build with the current
  /// mainColorProvider value, right before MaterialApp's theme is built.
  static void applyMainColor(final Color color) {
    _mainColor = color;
  }

  static Color _shade(final Color color, final double amount) {
    final hsl = HSLColor.fromColor(color);
    final lightness = (hsl.lightness + amount).clamp(0.0, 1.0);
    return hsl.withLightness(lightness).toColor();
  }

  static const Color accentBlue = Color(0xFF2196F3);
  static const Color accentBlueLight = Color(0xFFE3F2FD);

  static const Color textPrimary = Color(0xFF212121);
  static const Color textSecondary = Color(0xFF757575);
  static const Color textHint = Color(0xFFBDBDBD);

  static const Color backgroundPage = Color(0xFFF5F5F5);
  static const Color backgroundCard = Color(0xFFFFFFFF);
  static const Color dividerColor = Color(0xFFE0E0E0);
  static const Color borderColor = Color(0xFFEEEEEE);

  static const Color errorRed = Color(0xFFD32F2F);
  static const Color warningAmber = Color(0xFFB86A00);
  static const Color successGreen = Color(0xFF2E7D32);

  // ── Status colors — WCAG AA accessible with white text & on light cards. ──
  static const Color statusSubmitted = Color(0xFF616161);
  static const Color statusAccepted = Color(0xFF7E57C2);
  static const Color statusWaiting = warningAmber;
  static const Color statusCooking = accentBlue;
  static const Color statusFinished = successGreen;
  static const Color statusCustomerReceived = Color(0xFF00897B);
  static const Color statusCancelled = errorRed;

  static const double radiusSmall = 6.0;
  static const double radiusMedium = 8.0;
  static const double radiusLarge = 12.0;
  static const double radiusPill = 24.0;

  static const double spacingXs = 4.0;
  static const double spacingSm = 8.0;
  static const double spacingMd = 12.0;
  static const double spacingLg = 16.0;
  static const double spacingXl = 24.0;
  static const double spacingXxl = 32.0;

  static const double fontSizeXs = 11.0;
  static const double fontSizeSm = 13.0;
  static const double fontSizeMd = 15.0;
  static const double fontSizeLg = 18.0;
  static const double fontSizeXl = 22.0;
  static const double fontSizeXxl = 28.0;

  static ThemeData get lightTheme {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: primaryGreen,
      primary: primaryGreen,
      secondary: accentBlue,
      surface: backgroundCard,
      error: errorRed,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: backgroundPage,

      // Khmer script falls back to this bundled font wherever the default
      // font lacks the glyphs — same approach as frontend-flutter-pos.
      fontFamilyFallback: const ['NotoSansKhmer'],

      // Ported from frontend-flutter-pos's PosTheme.lightTheme — hover/
      // press/focus overlays tinted with the main color instead of
      // Material's neutral gray default, for every widget that sets none
      // of these itself (InkWell -> `Theme.of(context).hoverColor`/etc.,
      // e.g. the language switch's PopupMenuButton). A widget with its own
      // `overlayColor`/style, like the elevated/outlined/text buttons
      // below, is unaffected. Opacities follow Material 3's own
      // state-layer spec (hover 8%, focus 10%, pressed 10-12%).
      hoverColor: primaryGreen.withValues(alpha: 0.08),
      focusColor: primaryGreen.withValues(alpha: 0.10),
      splashColor: primaryGreen.withValues(alpha: 0.12),
      highlightColor: primaryGreen.withValues(alpha: 0.08),

      appBarTheme: AppBarTheme(
        backgroundColor: primaryGreen,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
        iconTheme: const IconThemeData(color: Colors.white),
        actionsIconTheme: const IconThemeData(color: Colors.white),
        titleTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.w600,
        ),
      ),

      cardTheme: CardThemeData(
        elevation: 0,
        color: backgroundCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
          side: const BorderSide(color: borderColor, width: 0.5),
        ),
        margin: EdgeInsets.zero,
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryGreen,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(
            horizontal: spacingLg,
            vertical: spacingMd,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMedium),
          ),
          textStyle: const TextStyle(
            fontSize: fontSizeMd,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textSecondary,
          side: const BorderSide(color: borderColor),
          padding: const EdgeInsets.symmetric(
            horizontal: spacingLg,
            vertical: spacingMd,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMedium),
          ),
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: accentBlue),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: backgroundPage,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
          borderSide: const BorderSide(color: borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
          borderSide: const BorderSide(color: borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
          borderSide: BorderSide(color: primaryGreen, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: spacingLg,
          vertical: spacingMd,
        ),
        hintStyle: const TextStyle(color: textHint, fontSize: fontSizeSm),
      ),

      dividerTheme: const DividerThemeData(
        color: dividerColor,
        thickness: 0.5,
        space: 0,
      ),

      chipTheme: ChipThemeData(
        backgroundColor: backgroundPage,
        selectedColor: primaryGreenLight,
        labelStyle: const TextStyle(fontSize: fontSizeSm),
        padding: const EdgeInsets.symmetric(
          horizontal: spacingSm,
          vertical: spacingXs,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusPill),
        ),
      ),
    );
  }
}
