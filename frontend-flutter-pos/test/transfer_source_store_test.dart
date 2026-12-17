// POS transfers (Phase 1): the stock leaves THIS device's store. The form fixes the source to the device's trusted
// store (the backend refuses any other source) while the destination can still be any other store (warehouse ->
// branch), and the list offers Complete / Cancel only for transfers this store sends.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/inventory/models/inventory_models.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/create_transfer_order.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/transfer_orders_screen.dart';
import 'package:frontend_flutter_pos/features/inventory/services/inventory_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/services/demo_product_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/product_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'inventory_store_support.dart';
import 'test_l10n_helper.dart';

class _FakeTransferService implements InventoryService {
  _FakeTransferService({this.orders = const []});

  final List<TransferOrder> orders;
  final List<TransferOrder> created = [];

  @override
  Future<List<StoreLocation>> getLocations() async => [
        StoreLocation(id: 7, name: 'Store Seven'),
        StoreLocation(id: 9, name: 'Branch Nine'),
        StoreLocation(id: 11, name: 'Other Eleven'),
      ];

  @override
  Future<List<TransferOrder>> getTransferOrders() async => orders;

  @override
  Future<TransferOrder> createTransferOrder(TransferOrder order) async {
    created.add(order);
    return order;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _FakeProducts extends ProductService {
  @override
  Future<List<Product>> getProducts(
          {String? query, int? categoryId, int page = 0, int size = 100}) async =>
      [Product.sample()];

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pump(WidgetTester tester, Widget home, _FakeTransferService service, List<Override> device) async {
  SharedPreferences.setMockInitialValues({'app_language': 'en'});
  tester.view.physicalSize = const Size(1000, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      ...device,
      currentUserProvider.overrideWith((ref) => testInventoryManager),
      inventoryServiceProvider.overrideWithValue(service),
      productServiceProvider.overrideWithValue(_FakeProducts()),
    ],
    child: MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: home,
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the source is the device\'s own store and can not be changed; the destination excludes it', (tester) async {
    final service = _FakeTransferService();
    await _pump(tester, const CreateTransferOrder(), service, trustedStore(storeId: 7, storeName: 'Store Seven'));

    final from = tester.widget<DropdownButtonFormField<int>>(find.byKey(const ValueKey('transfer-from-7')));
    expect(from.onChanged, isNull, reason: 'no way to pick another source');
    expect(find.text('Store Seven'), findsOneWidget);

    // open the destination picker: every other store is offered, the source is not
    await tester.tap(find.widgetWithText(DropdownButtonFormField<int>, 'To Store *'));
    await tester.pumpAndSettle();
    expect(find.text('Branch Nine'), findsWidgets);
    expect(find.text('Other Eleven'), findsWidgets);
    expect(find.text('Store Seven'), findsOneWidget, reason: 'the source is not offered as a destination');
  });

  testWidgets('saving sends the device\'s store as the source and the chosen store as the destination', (tester) async {
    final service = _FakeTransferService();
    await _pump(tester, const CreateTransferOrder(), service, trustedStore(storeId: 7, storeName: 'Store Seven'));

    await tester.tap(find.widgetWithText(DropdownButtonFormField<int>, 'To Store *'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Branch Nine').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<Product>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sample Product').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(service.created, hasLength(1));
    expect(service.created.single.fromStoreId, 7);
    expect(service.created.single.toStoreId, 9);
  });

  testWidgets('nothing is created, and nothing is shown to edit, until the device\'s store is known', (tester) async {
    final service = _FakeTransferService();
    // an unbound device has no trusted store
    await _pump(tester, const CreateTransferOrder(), service,
        deviceOverrides(FakeDeviceService((_) => unboundDeviceJson)));
    expect(find.byKey(const ValueKey('transfer-from-7')), findsNothing);
    expect(find.text('To Store *'), findsNothing);
    expect(service.created, isEmpty);
  });

  testWidgets('Complete / Cancel are offered only for transfers this store sends', (tester) async {
    final service = _FakeTransferService(orders: [
      TransferOrder(id: 1, fromStoreId: 7, fromStoreName: 'Store Seven', toStoreId: 9, toStoreName: 'Branch Nine', status: 'DRAFT'),
      TransferOrder(id: 2, fromStoreId: 9, fromStoreName: 'Branch Nine', toStoreId: 7, toStoreName: 'Store Seven', status: 'DRAFT'),
    ]);
    await _pump(tester, const TransferOrdersScreen(), service, trustedStore(storeId: 7, storeName: 'Store Seven'));

    final buttons = tester.widgetList<PopupMenuButton<String>>(find.byType(PopupMenuButton<String>)).toList();
    final context = tester.element(find.byType(TransferOrdersScreen));
    final withComplete = buttons.where((b) => b.itemBuilder(context).any((e) => e is PopupMenuItem<String> && e.value == 'complete'));
    expect(withComplete, hasLength(1), reason: 'only the transfer this store sends can be completed or cancelled here');
  });
}
