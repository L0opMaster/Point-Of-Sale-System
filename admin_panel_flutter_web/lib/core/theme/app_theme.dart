// The panel's look: one seed colour, the system colour or the store's own (see core/stores/store_theme.dart).
//
// A store can choose any #RRGGBB, so the seed cannot be painted as it comes: white on a pale yellow cannot be read. The fidelity variant keeps
// the seed's hue and gives two usable colours - [ColorScheme.primaryContainer] stays on the seed with a readable text colour, so whatever is
// FILLED with the brand uses it (App Bar, primary buttons); [ColorScheme.primary] is a darker shade of it that reads on a light surface, so
// whatever is DRAWN on the page uses it (selected menu entries, switches, focused fields, selected table rows).
import 'package:flutter/material.dart';

/// The system colour: the POS's default main colour (`kMainColorOptions.first`).
const Color kSystemColor = Color(0xFF009688);

ThemeData appTheme(final Color seed) {
  final ColorScheme scheme = ColorScheme.fromSeed(seedColor: seed, dynamicSchemeVariant: DynamicSchemeVariant.fidelity);
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surfaceContainerLowest,
    appBarTheme: AppBarTheme(backgroundColor: scheme.primaryContainer, foregroundColor: scheme.onPrimaryContainer),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(backgroundColor: scheme.primaryContainer, foregroundColor: scheme.onPrimaryContainer),
    ),
  );
}
