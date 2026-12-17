// Screens must take their green from the configurable main color
// (`PosTheme.primaryGreen`, or its `primaryGreenDark` / `primaryGreenLight`
// shades), never from a fixed literal. Three fixed greens used to be baked
// into screens and ignored the main color — most visibly with a blue main
// color, where they stayed green:
//
//   0xFF99D267 — the list avatar circles (customers, items, tables, ...)
//   0xFF8BCB3F — the modifier screens' buttons, icon circle and switches
//   0xFF73B52E — the modifier screens' "ADD OPTION" text button
//
// The customer, item, table and modifier screens are covered by real widget
// tests (customer_detail_history_test, item_management_filters_test,
// table_management_status_filter_test, modifier_screens_main_color_test). The
// other list screens — purchase orders, transfer orders, productions,
// suppliers, employees, user accounts, roles — each need their own service
// fakes to pump, so this guards the whole tree against the literals coming
// back.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const fixedGreens = {
    '0xFF99D267': 'list avatar circles',
    '0xFF8BCB3F': 'modifier screens\' main green',
    '0xFF73B52E': 'modifier screens\' dark green',
  };

  for (final entry in fixedGreens.entries) {
    test('no screen hard-codes ${entry.key} (${entry.value})', () {
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        if (entity.readAsStringSync().contains(entry.key)) {
          offenders.add(entity.path);
        }
      }
      expect(offenders, isEmpty,
          reason: 'use PosTheme.primaryGreen (or primaryGreenDark/Light) so it '
              'follows the main color');
    });
  }
}
