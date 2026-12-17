// Level 3 of the Inventory permissions: a sensitive button is offered only to a user who holds its action permission (or the legacy
// permission the server still accepts for it). The screen's _VIEW alone shows the screen, never the buttons.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/inventory/models/daily_purchase_models.dart';
import 'package:frontend_flutter_pos/features/inventory/models/inventory_models.dart';
import 'package:frontend_flutter_pos/features/inventory/providers/inventory_provider.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/daily_purchases_screen.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/purchase_orders_screen.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/suppliers_screen.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/transfer_orders_screen.dart';
import 'package:frontend_flutter_pos/features/inventory/services/daily_purchase_service.dart';
import 'package:frontend_flutter_pos/features/inventory/services/inventory_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'inventory_store_support.dart';
import 'test_l10n_helper.dart';

final _l10n = AppLocalizationsEn();

class _Inventory implements InventoryService {
  @override
  Future<List<PurchaseOrder>> getPurchaseOrders() async => [
        PurchaseOrder.fromJson({'id': 1, 'referenceNumber': 'PO-DRAFT', 'supplierId': 1, 'supplierName': 'Acme', 'status': 'DRAFT'}),
        PurchaseOrder.fromJson({'id': 2, 'referenceNumber': 'PO-SUBMITTED', 'supplierId': 1, 'supplierName': 'Acme', 'status': 'SUBMITTED'}),
        PurchaseOrder.fromJson({'id': 3, 'referenceNumber': 'PO-APPROVED', 'supplierId': 1, 'supplierName': 'Acme', 'status': 'APPROVED'}),
      ];

  @override
  Future<List<TransferOrder>> getTransferOrders() async => [
        TransferOrder.fromJson({
          'id': 5, 'transferNumber': 'TR-1', 'fromStoreId': 2, 'fromStoreName': 'Store Two', 'toStoreId': 3, 'toStoreName': 'Three', 'status': 'DRAFT',
        }),
      ];

  @override
  Future<List<Supplier>> getSuppliers() async => [Supplier.fromJson({'id': 9, 'name': 'Acme Foods'})];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _Daily extends DailyPurchaseService {
  _Daily() : super(ApiService());
  @override
  Future<List<DailyPurchase>> list({required String from, required String to}) async => [
        DailyPurchase.fromJson({'id': 1, 'purchaseDate': from, 'itemName': 'Ice', 'quantity': 2, 'unitPrice': 3, 'totalPrice': 6}),
      ];
  @override
  Future<DailyPurchaseSummary> summary({required String from, required String to}) => throw UnimplementedError();
}

User _who(List<String> permissions) => User(id: 3, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: permissions);

Future<void> _pump(WidgetTester tester, Widget screen, User user) async {
  tester.view.physicalSize = const Size(1400, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      ...trustedStore(storeId: 2, storeName: 'Store Two'),
      currentUserProvider.overrideWith((ref) => user),
      inventoryServiceProvider.overrideWithValue(_Inventory()),
      dailyPurchaseServiceProvider.overrideWithValue(_Daily()),
    ],
    child: MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: screen,
    ),
  ));
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The labels of the actions menu of the row showing [reference] (the second popup of the row; the first is Print / Save PDF).
Future<List<String>> _menuOf(WidgetTester tester, String reference) async {
  final row = find.ancestor(of: find.text(reference), matching: find.byType(Row)).first;
  final popups = find.descendant(of: find.ancestor(of: row, matching: find.byType(Column)).first, matching: find.byType(PopupMenuButton<String>));
  if (popups.evaluate().length < 2) return const [];
  await tester.tap(popups.at(1));
  await tester.pumpAndSettle();
  final items = tester.widgetList<PopupMenuItem<String>>(find.byType(PopupMenuItem<String>)).map((i) => (i.child as Text).data!).toList();
  await tester.tapAt(const Offset(5, 5)); // close
  await tester.pumpAndSettle();
  return items;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  group('Purchases', () {
    testWidgets('a _VIEW alone: the orders are listed, no New button and no actions menu', (tester) async {
      await _pump(tester, const PurchaseOrdersScreen(), _who(['INV_PURCHASES_VIEW']));
      expect(find.text('PO-DRAFT'), findsWidgets);
      expect(find.widgetWithText(ElevatedButton, _l10n.purchaseOrdersNewButton), findsNothing);
      expect(await _menuOf(tester, 'PO-DRAFT'), isEmpty);
      expect(await _menuOf(tester, 'PO-SUBMITTED'), isEmpty);
    });

    testWidgets('create offers New, submit and send - but not approve, cancel or receive', (tester) async {
      await _pump(tester, const PurchaseOrdersScreen(), _who(['INV_PURCHASES_VIEW', 'INV_PURCHASES_CREATE']));
      expect(find.widgetWithText(ElevatedButton, _l10n.purchaseOrdersNewButton), findsWidgets);
      expect(await _menuOf(tester, 'PO-DRAFT'), [_l10n.commonSubmit]);
      expect(await _menuOf(tester, 'PO-SUBMITTED'), [_l10n.purchaseOrdersActionSendToSupplier]);
      expect(await _menuOf(tester, 'PO-APPROVED'), [_l10n.purchaseOrdersActionSendToSupplier]);
    });

    testWidgets('approve is its own permission', (tester) async {
      await _pump(tester, const PurchaseOrdersScreen(), _who(['INV_PURCHASES_VIEW', 'INV_PURCHASES_APPROVE']));
      expect(await _menuOf(tester, 'PO-SUBMITTED'), [_l10n.purchaseOrdersActionApprove]);
      expect(await _menuOf(tester, 'PO-DRAFT'), isEmpty);
      expect(find.widgetWithText(ElevatedButton, _l10n.purchaseOrdersNewButton), findsNothing);
    });

    testWidgets('cancel and receive are theirs too', (tester) async {
      await _pump(tester, const PurchaseOrdersScreen(), _who(['INV_PURCHASES_VIEW', 'INV_PURCHASES_CANCEL', 'INV_PURCHASES_RECEIVE']));
      expect(await _menuOf(tester, 'PO-DRAFT'), [_l10n.commonCancel]);
      expect(await _menuOf(tester, 'PO-APPROVED'), [_l10n.purchaseOrdersActionReceive, _l10n.commonCancel]);
    });

    testWidgets('the purged PURCHASE_MANAGE no longer gives any button (with only the view, the list is read-only)', (tester) async {
      await _pump(tester, const PurchaseOrdersScreen(), _who(['INV_PURCHASES_VIEW', 'PURCHASE_MANAGE']));
      expect(find.widgetWithText(ElevatedButton, _l10n.purchaseOrdersNewButton), findsNothing);
      expect(await _menuOf(tester, 'PO-SUBMITTED'), isEmpty);
    });
  });

  group('Transfers', () {
    testWidgets('a _VIEW alone: no New, no complete / cancel menu', (tester) async {
      await _pump(tester, const TransferOrdersScreen(), _who(['INV_TRANSFERS_VIEW']));
      expect(find.text('TR-1'), findsWidgets);
      expect(find.widgetWithText(ElevatedButton, _l10n.transferOrdersNewButton), findsNothing);
      expect(await _menuOf(tester, 'TR-1'), isEmpty);
    });

    testWidgets('complete alone offers only Complete', (tester) async {
      await _pump(tester, const TransferOrdersScreen(), _who(['INV_TRANSFERS_VIEW', 'INV_TRANSFERS_COMPLETE']));
      expect(await _menuOf(tester, 'TR-1'), [_l10n.transferOrdersMarkComplete]);
    });

    testWidgets('cancel alone offers only Cancel', (tester) async {
      await _pump(tester, const TransferOrdersScreen(), _who(['INV_TRANSFERS_VIEW', 'INV_TRANSFERS_CANCEL']));
      expect(await _menuOf(tester, 'TR-1'), [_l10n.commonCancel]);
    });

    testWidgets('create alone offers New but no menu', (tester) async {
      await _pump(tester, const TransferOrdersScreen(), _who(['INV_TRANSFERS_VIEW', 'INV_TRANSFERS_CREATE']));
      expect(find.widgetWithText(ElevatedButton, _l10n.transferOrdersNewButton), findsWidgets);
      expect(await _menuOf(tester, 'TR-1'), isEmpty);
    });
  });

  group('Suppliers', () {
    testWidgets('a _VIEW alone: the list only', (tester) async {
      await _pump(tester, const SuppliersScreen(), _who(['INV_SUPPLIERS_VIEW']));
      expect(find.text('Acme Foods'), findsWidgets);
      expect(find.widgetWithText(ElevatedButton, _l10n.suppliersAddButton), findsNothing);
      expect(find.byTooltip(_l10n.suppliersDeleteSelectedTooltip), findsNothing);
    });

    testWidgets('manage adds and edits, but does not delete', (tester) async {
      await _pump(tester, const SuppliersScreen(), _who(['INV_SUPPLIERS_VIEW', 'INV_SUPPLIERS_MANAGE']));
      expect(find.widgetWithText(ElevatedButton, _l10n.suppliersAddButton), findsWidgets);
      expect(find.byTooltip(_l10n.suppliersDeleteSelectedTooltip), findsNothing);
    });

    testWidgets('delete is separate: it offers the delete button only', (tester) async {
      await _pump(tester, const SuppliersScreen(), _who(['INV_SUPPLIERS_VIEW', 'INV_SUPPLIERS_DELETE']));
      expect(find.widgetWithText(ElevatedButton, _l10n.suppliersAddButton), findsNothing);
      expect(find.byTooltip(_l10n.suppliersDeleteSelectedTooltip), findsOneWidget);
    });
  });

  group('Daily purchases', () {
    testWidgets('a _VIEW alone: entries are listed, no Add button and no row menu', (tester) async {
      await _pump(tester, const DailyPurchasesScreen(), _who(['INV_DAILY_PURCHASE_VIEW']));
      expect(find.text('Ice'), findsWidgets);
      expect(find.text(_l10n.dailyPurchasesAdd), findsNothing);
      expect(find.byType(PopupMenuButton<String>), findsNothing);
    });

    testWidgets('manage offers Add and Edit, not Delete', (tester) async {
      await _pump(tester, const DailyPurchasesScreen(), _who(['INV_DAILY_PURCHASE_VIEW', 'INV_DAILY_PURCHASE_MANAGE']));
      expect(find.text(_l10n.dailyPurchasesAdd), findsOneWidget);
      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      expect(find.text(_l10n.commonEdit), findsOneWidget);
      expect(find.text(_l10n.commonDelete), findsNothing);
    });

    testWidgets('delete offers only Delete (no Add, no Edit)', (tester) async {
      await _pump(tester, const DailyPurchasesScreen(), _who(['INV_DAILY_PURCHASE_VIEW', 'INV_DAILY_PURCHASE_DELETE']));
      expect(find.text(_l10n.dailyPurchasesAdd), findsNothing);
      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      expect(find.text(_l10n.commonDelete), findsOneWidget);
      expect(find.text(_l10n.commonEdit), findsNothing);
    });
  });
}
