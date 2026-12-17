import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

/// Automated CI Parity Guard (Release B — H-10 / M-06):
/// Ensures zero drift between:
/// 1. Backend `FeatureModuleService.java` module keys and `pos_core_commons` `ModuleKeys.all`.
/// 2. Admin Web `permission_tree.dart` and POS Desktop `permission_tree.dart` placed permission keys.
void main() {
  String readRepoFile(String relativeFromMenaLeabTest) {
    final candidates = [
      File('../$relativeFromMenaLeabTest'),
      File('MenaLeabTest/$relativeFromMenaLeabTest'),
    ];
    for (final f in candidates) {
      if (f.existsSync()) return f.readAsStringSync();
    }
    fail('Could not locate $relativeFromMenaLeabTest from ${Directory.current.path}');
  }

  Set<String> extractPermissionNodeKeys(String dartSource) {
    final re = RegExp(r"PermissionNode\(\s*'([A-Z0-9_]+)'");
    return re.allMatches(dartSource).map((m) => m.group(1)!).toSet();
  }

  test('Admin Web and POS Desktop permission_tree.dart have 100% identical placed permission keys', () {
    final adminTree = readRepoFile('admin_panel_flutter_web/lib/features/access/permission_tree.dart');
    final posTree = readRepoFile('frontend-flutter-pos/lib/features/pos/models/permission_tree.dart');

    final adminKeys = extractPermissionNodeKeys(adminTree);
    final posKeys = extractPermissionNodeKeys(posTree);

    final onlyInAdmin = adminKeys.difference(posKeys);
    final onlyInPos = posKeys.difference(adminKeys);

    expect(onlyInAdmin, isEmpty, reason: 'Keys present in Admin Web tree but missing in POS tree: $onlyInAdmin');
    expect(onlyInPos, isEmpty, reason: 'Keys present in POS tree but missing in Admin Web tree: $onlyInPos');
    expect(adminKeys.length, greaterThanOrEqualTo(145));
  });

  test('Backend FeatureModuleService and pos_core_commons ModuleKeys match 11/11', () {
    final backend = readRepoFile('backend-spring-boot/src/main/java/com/kaknnea/pos/service/FeatureModuleService.java');
    final re = RegExp(r'public static final String [A-Z0-9_]+ = "([A-Z0-9_]+)";');
    final backendKeys = re.allMatches(backend).map((m) => m.group(1)!).toSet();
    final commonsKeys = ModuleKeys.all.toSet();

    expect(backendKeys, equals(commonsKeys), reason: 'ModuleKeys drift between backend and pos_core_commons');
    expect(commonsKeys.length, 11);
  });

  test('FeatureGate.moduleForRoute maps HR sub-routes, recurring invoices, QR menu, and branches', () {
    expect(FeatureGate.moduleForRoute('payroll-runs'), ModuleKeys.hrEmployees);
    expect(FeatureGate.moduleForRoute('departments'), ModuleKeys.hrEmployees);
    expect(FeatureGate.moduleForRoute('recurring-invoices'), ModuleKeys.customersLoyalty);
    expect(FeatureGate.moduleForRoute('qr-menu'), ModuleKeys.qrMenu);
    expect(FeatureGate.moduleForRoute('stores-branches'), ModuleKeys.selfServiceBranches);
  });
}
