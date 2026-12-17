import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/providers/currency_provider.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/create_purchase_order.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/create_recipe.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/create_supplier.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/create_transfer_order.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/inventory_counts_screen.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/inventory_history_screen.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/inventory_hub_screen.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/inventory_valuation_screen.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/productions_screen.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/purchase_orders_screen.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/stock_adjustments_screen.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/suppliers_screen.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/transfer_orders_screen.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_backend.dart';
import 'support/store_context_support.dart';

/// Every inventory list endpoint answers with an empty list.
FakeBackend _empty() => FakeBackend({
  // The signed-in user's one permitted store (the gated screens need a selected store).
  '/api/users/me/stores': [
    {'id': 1, 'name': 'Main Store With A Long Name', 'address': null},
  ],
  '/api/inventory/valuation': {'items': [], 'totalValue': 0},
}, fallback: <dynamic>[]);

const _long = 'A Rather Long Product Name That Must Not Break The Row';
final _store = {'id': 1, 'name': 'Main Store With A Long Name', 'active': true};
final _data = FakeBackend({
  // The signed-in user's one permitted store (the gated screens need a selected store).
  '/api/users/me/stores': [
    {'id': _store['id'], 'name': _store['name'], 'address': 'A Rather Long Street Name, Phnom Penh'},
  ],
  '/api/products/pos-catalog': [
    {
      'id': 1,
      'nameEn': _long,
      'nameKm': 'ឈ្មោះផលិតផលវែងណាស់',
      'sku': 'SKU-1',
      'price': 2.5,
      'active': true,
    },
    {
      'id': 2,
      'nameEn': 'Tea',
      'nameKm': 'តែ',
      'sku': 'SKU-2',
      'price': 1,
      'active': true,
    },
  ],
  '/api/suppliers': [
    {
      'id': 1,
      'name': 'Phnom Penh Beverage Supply Company Limited',
      'active': true,
      'phone': '012 345 678',
      'email': 'orders@supplier.example.com',
      'openPayable': 125.5,
      'catalogItemCount': 12,
    },
  ],
  '/api/purchase-orders': [
    {
      'id': 1,
      'status': 'DRAFT',
      'supplierName': 'Phnom Penh Beverage Supply Company Limited',
      'storeName': 'Main Store With A Long Name',
      'referenceNumber': 'PO-2026-0001',
      'subtotal': 100,
      'taxAmount': 10,
      'totalAmount': 110,
      'lines': [
        {
          'id': 1,
          'productId': 1,
          'productNameEn': _long,
          'quantity': 10,
          'receivedQuantity': 0,
          'unitCost': 10,
          'lineTotal': 100,
        },
      ],
    },
  ],
  '/api/inventory/transfers': [
    {
      'id': 1,
      'transferNumber': 'TR-0001',
      'status': 'PENDING',
      'fromStoreName': 'Main Store With A Long Name',
      'toStoreName': 'Second',
      'lines': [
        {
          'productId': 1,
          'productNameEn': _long,
          'quantity': 5,
          'stockUnitCode': 'PCS',
        },
      ],
    },
  ],
  '/api/inventory/movements': [
    {
      'id': 1,
      'productId': 1,
      'productNameEn': _long,
      'movementType': 'ADJUSTMENT',
      'quantity': -3,
      'reason': 'Damaged goods found during the morning check',
      'storeName': 'Main Store With A Long Name',
      'createdBy': 'cashier@example.com',
      'createdAt': '2026-10-04T10:00:00Z',
    },
  ],
  '/api/inventory/valuation': {
    'valuedAt': '2026-10-04T10:00:00Z',
    'totalValue': 1234.5,
    'items': [
      {
        'productId': 1,
        'productCode': 'SKU-1',
        'productNameEn': _long,
        'quantity': 10,
        'unitCost': 2.5,
        'totalValue': 25,
      },
    ],
  },
  '/api/production/recipes': [
    {
      'id': 1,
      'name': 'Iced coffee base recipe',
      'active': true,
      'outputProductId': 1,
      'outputProductNameEn': _long,
      'outputQuantity': 10,
      'lines': [
        {
          'id': 1,
          'componentProductId': 2,
          'componentProductNameEn': 'Tea',
          'componentQuantity': 2,
          'componentStockUnitCode': 'KG',
        },
      ],
    },
  ],
  '/api/production/orders': [
    {
      'id': 1,
      'orderNumber': 'PRD-0001',
      'status': 'PLANNED',
      'recipeName': 'Iced coffee base recipe',
      'storeName': 'Main Store With A Long Name',
      'plannedQuantity': 10,
      'producedQuantity': 0,
      'lines': [],
    },
  ],
}, fallback: <dynamic>[]);

Widget _app(Widget home) {
  SharedPreferences.setMockInitialValues({});
  return ProviderScope(
    overrides: [
      currencyCodeProvider.overrideWith((ref) async => 'USD'),
      signedInAs(testUser),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    ),
  );
}

void main() {
  final screens = <String, Widget Function()>{
    'hub': () => const InventoryHubScreen(),
    'purchase orders': () => const PurchaseOrdersScreen(),
    'create purchase order': () => const CreatePurchaseOrder(),
    'suppliers': () => const SuppliersScreen(),
    'create supplier': () => const CreateSupplier(),
    'transfer orders': () => const TransferOrdersScreen(),
    'create transfer order': () => const CreateTransferOrder(),
    'stock adjustments': () => const StockAdjustmentsScreen(),
    'counts': () => const InventoryCountsScreen(),
    'productions': () => const ProductionsScreen(),
    'create recipe': () => const CreateRecipe(),
    'history': () => const InventoryHistoryScreen(),
    'valuation': () => const InventoryValuationScreen(),
  };

  for (final entry in screens.entries) {
    testWidgets('${entry.key} (with data) at 360 dp', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      _data.install();
      await tester.pumpWidget(_app(entry.value()));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('${entry.key} (empty data) at 360 dp', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      _empty().install();
      await tester.pumpWidget(_app(entry.value()));
      await tester.pumpAndSettle();
      // Let any debounce timer finish before the test ends.
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
    });
  }
}
