import 'package:flutter_test/flutter_test.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

void main() {
  test('FeatureGate enforces disabled modules and bypasses for SUPER_ADMIN', () {
    const enabled = [ModuleKeys.finance, ModuleKeys.diningWaiter];
    expect(FeatureGate.isEnabled(enabled, ModuleKeys.finance), isTrue);
    expect(FeatureGate.isEnabled(enabled, ModuleKeys.inventory), isFalse);
    expect(FeatureGate.isEnabled(enabled, ModuleKeys.inventory, isSuperAdmin: true), isTrue);
    expect(FeatureGate.isEnabled(null, ModuleKeys.inventory), isTrue);
    expect(FeatureGate.moduleForRoute('inventory'), ModuleKeys.inventory);
    expect(FeatureGate.moduleForRoute('purchase-orders'), ModuleKeys.purchasing);
    expect(FeatureGate.moduleForRoute('stores-branches'), ModuleKeys.selfServiceBranches);
    expect(FeatureGate.moduleForRoute('stores-registers'), isNull);
    expect(FeatureGate.moduleForRoute('permission'), isNull);
  });

  test('PagedResult parses PageResponse and computes 1-based row indices', () {
    final page = PagedResult.fromDynamic<String>(
      {
        'items': [
          {'name': 'A'},
          {'name': 'B'},
        ],
        'page': 2,
        'size': 25,
        'totalElements': 52,
        'totalPages': 3,
        'hasNext': false,
        'hasPrevious': true,
      },
      (m) => m['name'] as String,
    );
    expect(page.items, ['A', 'B']);
    expect(page.rowNumber(0), 51);
    expect(page.rowNumber(1), 52);
    expect(page.hasPrevious, isTrue);
    expect(page.hasNext, isFalse);
  });

  test('PagedResult coerces double and string pagination numbers safely', () {
    final page = PagedResult.fromDynamic<String>(
      {
        'content': [
          {'name': 'X'},
        ],
        'number': 1.0,
        'size': '10',
        'totalElements': 11.0,
        'last': true,
        'first': false,
      },
      (m) => m['name'] as String,
    );
    expect(page.page, 1);
    expect(page.size, 10);
    expect(page.totalElements, 11);
    expect(page.totalPages, 2);
    expect(page.hasNext, isFalse);
    expect(page.hasPrevious, isTrue);
  });
}
