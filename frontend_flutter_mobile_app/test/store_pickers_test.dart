// The purchase-order and transfer forms offer only the user's permitted stores (never GET /api/stores), and a stock
// adjustment is recorded in the SELECTED store. NOTE: the narrowing in the two forms is a usability change, not a
// security control - those backend endpoints do not authorize by store yet.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/create_purchase_order.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/create_transfer_order.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/stock_adjustments_screen.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/store_context_support.dart';

final _l10n = AppLocalizationsEn();

Map<String, Object?> _row(int id, String name) => {
  'id': id,
  'name': name,
  'address': null,
};

ScriptedBackend _backend(List<Map<String, Object?>> stores) =>
    ScriptedBackend((call) {
      switch ('${call.method} ${call.path}') {
        case 'GET /api/users/me/stores':
          return (200, stores);
        case 'GET /api/products/pos-catalog':
          return (
            200,
            [
              {
                'id': 1,
                'nameEn': 'Cola',
                'nameKm': 'Cola',
                'sku': 'C1',
                'price': 1,
                'active': true,
              },
            ],
          );
        case 'POST /api/inventory/adjust':
          return (200, {'productId': 1, 'storeId': 5});
        default:
          return (200, <Object>[]);
      }
    });

Future<void> _pump(
  WidgetTester tester,
  ScriptedBackend backend,
  Widget home,
) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(412, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  backend.install();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [signedInAs(testUser)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openDropdown(WidgetTester tester, String label) async {
  await tester.tap(
    find.widgetWithText(DropdownButtonFormField<int>, label).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'purchase order: only permitted stores, none preselected when there are several',
    (tester) async {
      final backend = _backend([_row(5, 'Store A'), _row(9, 'Store B')]);
      await _pump(tester, backend, const CreatePurchaseOrder());
      await _openDropdown(tester, _l10n.createPurchaseOrderDeliverToStore);
      expect(find.text('Store A'), findsWidgets);
      expect(find.text('Store B'), findsWidgets);
      expect(find.text('Main Store'), findsNothing);
      expect(
        backend.calls.where((c) => c.path == '/api/stores'),
        isEmpty,
        reason: 'GET /api/stores is not used',
      );
    },
  );

  testWidgets('purchase order: the single permitted store is preselected', (
    tester,
  ) async {
    await _pump(
      tester,
      _backend([_row(5, 'Store A')]),
      const CreatePurchaseOrder(),
    );
    expect(find.text('Store A'), findsOneWidget);
  });

  testWidgets('transfer order: the From picker lists only permitted stores', (
    tester,
  ) async {
    final backend = _backend([_row(5, 'Store A'), _row(9, 'Store B')]);
    await _pump(tester, backend, const CreateTransferOrder());
    await _openDropdown(tester, _l10n.createTransferOrderFromStore);
    expect(find.text('Store A'), findsWidgets);
    expect(find.text('Store B'), findsWidgets);
    expect(backend.calls.where((c) => c.path == '/api/stores'), isEmpty);
    // The To picker is no longer fed by the permitted stores: see transfer_destination_picker_test.dart.
  });

  testWidgets('stock adjustment: recorded in the selected store, not store 1', (
    tester,
  ) async {
    final backend = _backend([_row(5, 'Store A')]);
    await _pump(tester, backend, const StockAdjustmentsScreen());

    await tester.tap(find.text(_l10n.stockAdjustmentsNewButton).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(_l10n.stockAdjustmentsProductLabel).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cola').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '3');
    await tester.tap(find.text(_l10n.commonSave.toUpperCase()));
    await tester.pumpAndSettle();

    final post =
        backend.where('POST', '/api/inventory/adjust').single.body as Map;
    expect(post['storeId'], 5);
    expect(post['productId'], 1);
    expect(
      backend
          .where('GET', '/api/inventory/movements')
          .every((c) => c.query['storeId'] == 5),
      isTrue,
    );
  });
}
