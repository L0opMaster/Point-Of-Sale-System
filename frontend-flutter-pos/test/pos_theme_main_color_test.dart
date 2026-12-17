import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/pos_theme.dart';

void main() {
  // PosTheme.applyMainColor mutates process-global state; reset to the
  // default main color after every test so other test files (and other
  // tests in this file) aren't affected by ordering.
  tearDown(() {
    PosTheme.applyMainColor(const Color(0xFF009688));
  });

  test('primaryGreen defaults to the default main color (teal)', () {
    expect(PosTheme.primaryGreen, const Color(0xFF009688));
  });

  test('applyMainColor updates primaryGreen for every subsequent read', () {
    const blue = Color(0xFF2196F3);
    PosTheme.applyMainColor(blue);

    expect(PosTheme.primaryGreen, blue);
  });

  test('applyMainColor derives distinct dark/light shades from the new color',
      () {
    const purple = Color(0xFF9C27B0);
    PosTheme.applyMainColor(purple);

    expect(PosTheme.primaryGreenDark, isNot(purple));
    expect(PosTheme.primaryGreenLight, isNot(purple));
    expect(PosTheme.primaryGreenDark, isNot(PosTheme.primaryGreenLight));

    final baseLightness = HSLColor.fromColor(purple).lightness;
    final darkLightness =
        HSLColor.fromColor(PosTheme.primaryGreenDark).lightness;
    final lightLightness =
        HSLColor.fromColor(PosTheme.primaryGreenLight).lightness;
    expect(darkLightness, lessThan(baseLightness));
    expect(lightLightness, greaterThan(baseLightness));
  });

  test('semantic colors stay fixed regardless of the selected main color', () {
    const originalError = PosTheme.errorRed;
    const originalWarning = PosTheme.warningAmber;
    const originalSuccess = PosTheme.successGreen;

    PosTheme.applyMainColor(const Color(0xFFE53935)); // pick red main color
    PosTheme.applyMainColor(const Color(0xFF9C27B0));

    expect(PosTheme.errorRed, originalError);
    expect(PosTheme.warningAmber, originalWarning);
    expect(PosTheme.successGreen, originalSuccess);
  });

  test('lightTheme.colorScheme.primary reflects the applied main color', () {
    const orange = Color(0xFFFF9800);
    PosTheme.applyMainColor(orange);

    expect(PosTheme.lightTheme.colorScheme.primary, orange);
  });

  test('darkTheme still builds and stays legible after a main color change',
      () {
    const teal = Color(0xFF009688);
    PosTheme.applyMainColor(teal);

    final darkTheme = PosTheme.darkTheme;
    expect(darkTheme.brightness, Brightness.dark);
    // The dark theme should still expose a usable primary/onPrimary pair.
    expect(darkTheme.colorScheme.primary, isNotNull);
    expect(
      darkTheme.colorScheme.onPrimary,
      isNotNull,
    );
  });

  // hoverColor/splashColor/focusColor/highlightColor are what a plain
  // ListTile/InkWell falls back to when it sets none of its own (see
  // InkResponse: `overlayColor?.resolve(hovered) ?? widget.hoverColor ??
  // theme.hoverColor`) — this is how the drawer's nav rows and
  // ExpansionTile headers (`_pos_drawer.dart`, none of which set their own)
  // pick up a color at all, so these values are load-bearing, not cosmetic.
  group('interaction-state overlays follow the main color', () {
    test(
        'hover/focus/splash/highlight are tinted with the CURRENT main '
        'color, in both themes', () {
      const purple = Color(0xFF9C27B0);
      PosTheme.applyMainColor(purple);

      for (final theme in [PosTheme.lightTheme, PosTheme.darkTheme]) {
        for (final color in [
          theme.hoverColor,
          theme.focusColor,
          theme.splashColor,
          theme.highlightColor,
        ]) {
          expect(color.r, closeTo(purple.r, 0.001));
          expect(color.g, closeTo(purple.g, 0.001));
          expect(color.b, closeTo(purple.b, 0.001));
        }
      }
    });

    test(
        'hover/splash/highlight follow a LATER main-color change too — '
        'not fixed at first read', () {
      PosTheme.applyMainColor(const Color(0xFF2196F3));
      const orange = Color(0xFFFF9800);
      PosTheme.applyMainColor(orange);

      expect(PosTheme.lightTheme.hoverColor.r, closeTo(orange.r, 0.001));
    });

    test('every overlay is translucent, not a solid block over the tile', () {
      PosTheme.applyMainColor(const Color(0xFF009688));

      final theme = PosTheme.lightTheme;
      for (final color in [
        theme.hoverColor,
        theme.focusColor,
        theme.splashColor,
        theme.highlightColor,
      ]) {
        expect(color.a, greaterThan(0), reason: 'visible at all');
        expect(color.a, lessThan(0.3), reason: 'a state layer, not a fill');
      }
    });

    test(
        'the four overlays are NOT all the same opacity — pressed reads '
        'stronger than hover, matching Material 3\'s own state-layer scale',
        () {
      final theme = PosTheme.lightTheme;

      expect(theme.splashColor.a, greaterThan(theme.hoverColor.a));
      expect(theme.focusColor.a, greaterThan(theme.hoverColor.a));
    });
  });
}
