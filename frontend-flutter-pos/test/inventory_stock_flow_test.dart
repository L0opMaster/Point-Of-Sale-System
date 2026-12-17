// Walks one test item through the Inventory flow with in-memory data (no
// backend, no database):
//   add a new item -> stock adjustment in -> stock adjustment out -> stock
//   count -> the Stock Lookup screen's Low / Out-of-stock cards.
//
// The fake services below stand in for the backend: they keep the stock
// numbers the real server would keep. What is under test is the app side —
// the providers, the request payloads and the Stock Lookup screen.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/inventory/models/inventory_models.dart';
import 'package:frontend_flutter_pos/features/inventory/providers/inventory_provider.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/inventory_hub_screen.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/receive_goods_dialog.dart';
import 'package:frontend_flutter_pos/features/inventory/services/inventory_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/product_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/demo_product_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/product_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'inventory_store_support.dart';
import 'test_l10n_helper.dart';

/// In-memory catalog — the shared "database" for both fakes.
class _MemoryProductService extends ProductService {
  final List<Product> store = [];

  @override
  Future<List<Product>> getProducts({
    String? query,
    int? categoryId,
    int page = 0,
    int size = 100,
  }) async =>
      List.of(store);

  @override
  Future<Product> createProduct(Product product) async {
    final created = product.copyWith(id: store.length + 1);
    store.add(created);
    return created;
  }

  @override
  Future<Product> updateProduct(Product product) async {
    final i = store.indexWhere((p) => p.id == product.id);
    if (i != -1) store[i] = product;
    return product;
  }

  @override
  Future<void> deleteProduct(int id) async =>
      store.removeWhere((p) => p.id == id);

  @override
  Future<List<Category>> getCategories() async => [];

  @override
  Future<List<Product>> getPopularProducts({int limit = 10}) async => [];

  @override
  Future<List<Product>> getLowStockProducts() async => [];
}

/// In-memory inventory backend: applies adjustments to [catalog]'s stock and
/// keeps the movement log, like `/api/inventory/adjust` + `/movements`.
class _MemoryInventoryService implements InventoryService {
  _MemoryInventoryService(this.catalog);

  final _MemoryProductService catalog;
  final List<StockMovementEntry> movements = [];
  final List<StockAdjustmentRequest> requests = [];

  // Stock count state: productId -> counted quantity, and whether it's posted.
  final Map<int, double> counted = {};
  bool counting = false;
  bool posted = false;

  final List<Supplier> suppliers = [];

  // Purchase orders and the goods receipts posted against them.
  final List<PurchaseOrder> orders = [];
  final List<Map<String, dynamic>> receiptPayloads = [];

  @override
  Future<List<PurchaseOrder>> getPurchaseOrders() async => List.of(orders);

  @override
  Future<String?> receiveGoods({
    required int purchaseOrderId,
    int? storeId,
    String? notes,
    required List<GoodsReceiptLineInput> lines,
  }) async {
    receiptPayloads.add({
      'purchaseOrderId': purchaseOrderId,
      'storeId': storeId,
      'notes': notes,
      'lines': lines.map((l) => l.toJson()).toList(),
    });
    final oi = orders.indexWhere((o) => o.id == purchaseOrderId);
    final order = orders[oi];
    final newLines = <PurchaseOrderLine>[];
    for (final line in order.lines) {
      final got = lines
          .where((l) => l.purchaseOrderLineId == line.id)
          .fold<double>(0, (sum, l) => sum + l.quantity);
      if (got > line.openQuantity) {
        throw Exception('Received quantity exceeds open quantity');
      }
      if (got > 0) {
        final pi = _indexOf(line.productId);
        catalog.store[pi] =
            catalog.store[pi].copyWith(stock: catalog.store[pi].stock + got);
      }
      newLines.add(PurchaseOrderLine(
        id: line.id,
        productId: line.productId,
        productNameEn: line.productNameEn,
        quantity: line.quantity,
        receivedQuantity: (line.receivedQuantity ?? 0) + got,
        unitCost: line.unitCost,
      ));
    }
    final allDone = newLines.every((l) => l.openQuantity == 0);
    orders[oi] = PurchaseOrder(
      id: order.id,
      referenceNumber: order.referenceNumber,
      supplierId: order.supplierId,
      storeId: order.storeId,
      status: allDone ? 'RECEIVED' : 'PARTIALLY_RECEIVED',
      lines: newLines,
    );
    return 'GRN-TEST-${receiptPayloads.length}';
  }

  int _indexOf(int productId) =>
      catalog.store.indexWhere((p) => p.id == productId);

  @override
  Future<StockMovementEntry> createAdjustment(
    StockAdjustmentRequest request,
  ) async {
    requests.add(request);
    final i = _indexOf(request.productId);
    final product = catalog.store[i];
    catalog.store[i] =
        product.copyWith(stock: product.stock + request.quantity);
    final entry = StockMovementEntry(
      id: movements.length + 1,
      productId: product.id,
      productName: product.nameEn,
      storeId: request.storeId,
      movementType: 'ADJUSTMENT',
      quantity: request.quantity,
      reason: request.reason,
    );
    movements.insert(0, entry);
    return entry;
  }

  @override
  Future<List<StockMovementEntry>> getMovements({
    int? productId,
    int? storeId,
  }) async =>
      movements
          .where((m) => productId == null || m.productId == productId)
          .toList();

  @override
  Future<InventoryCount> getCount(String snapshotDate,
      {int storeId = 1}) async {
    final items = <InventoryCountItem>[
      if (counting)
        for (final p in catalog.store)
          InventoryCountItem(
            snapshotId: p.id,
            productId: p.id,
            productName: p.nameEn,
            snapshotStock: p.stock,
            // set only once the line is counted (what the backend freezes at count time)
            expectedAtCount: counted.containsKey(p.id) ? p.stock : null,
            countedStock: counted[p.id],
            discrepancy:
                counted.containsKey(p.id) ? counted[p.id]! - p.stock : null,
            countStatus: posted
                ? 'POSTED'
                : counted.containsKey(p.id)
                    ? 'COUNTED'
                    : 'SNAPSHOT',
          ),
    ];
    return InventoryCount(
      snapshotDate: snapshotDate,
      status: posted
          ? CountStatus.completed
          : counted.isNotEmpty
              ? CountStatus.inProgress
              : CountStatus.draft,
      items: items,
    );
  }

  @override
  Future<void> startCount(String snapshotDate, {int storeId = 1}) async {
    counting = true;
  }

  @override
  Future<void> recordCountEntry({
    required String snapshotDate,
    required int storeId,
    required int snapshotId,
    required double countedQuantity,
    String? notes,
  }) async {
    counted[snapshotId] = countedQuantity;
  }

  @override
  Future<void> postCount(String snapshotDate, {int storeId = 1}) async {
    // Posting writes each counted quantity back as the item's real stock.
    for (final entry in counted.entries) {
      final i = _indexOf(entry.key);
      catalog.store[i] = catalog.store[i].copyWith(stock: entry.value);
    }
    posted = true;
  }

  @override
  Future<List<Supplier>> getSuppliers() async => List.of(suppliers);

  @override
  Future<Supplier> createSupplier(Supplier supplier) async {
    final created = Supplier(
      id: suppliers.length + 1,
      name: supplier.name,
      phone: supplier.phone,
    );
    suppliers.add(created);
    return created;
  }

  @override
  Future<void> deleteSupplier(int id) async {
    suppliers.removeWhere((s) => s.id == id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

/// The test item: tracked stock, starts with none on hand.
Product _testItem() => Product.sample().copyWith(
      sku: 'TEST-001',
      nameEn: 'Test Cola 330ml',
      stock: 0,
    );

({
  ProviderContainer container,
  _MemoryProductService catalog,
  _MemoryInventoryService inventory
}) _setUp() {
  final catalog = _MemoryProductService();
  final inventory = _MemoryInventoryService(catalog);
  final container = ProviderContainer(
    overrides: [
      productServiceProvider.overrideWithValue(catalog),
      inventoryServiceProvider.overrideWithValue(inventory),
      ...trustedStore(), // store 7: nothing in these tests may assume store 1
    ],
  );
  return (container: container, catalog: catalog, inventory: inventory);
}

Product _stockOf(ProviderContainer c) =>
    c.read(productsProvider).products.single;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('add a new item: it is listed with 0 stock', () async {
    final s = _setUp();
    addTearDown(s.container.dispose);

    final products = s.container.read(productsProvider.notifier);
    await products.loadProducts();
    expect(s.container.read(productsProvider).products, isEmpty);

    await products.addProduct(_testItem());

    final item = _stockOf(s.container);
    expect(item.nameEn, 'Test Cola 330ml');
    expect(item.sku, 'TEST-001');
    expect(item.stock, 0);
  });

  test('stock adjustment: +24 in, then -21 out, each one logged', () async {
    final s = _setUp();
    addTearDown(s.container.dispose);
    final products = s.container.read(productsProvider.notifier);
    await products.addProduct(_testItem());
    final id = _stockOf(s.container).id;
    await storeReady(s.container);
    final movements = s.container.read(movementsProvider.notifier);

    // Goods received from a supplier: +24.
    await movements.createAdjustment(productId: id, quantity: 24, reason: 'Opening stock');
    await products.loadProducts();
    expect(_stockOf(s.container).stock, 24);

    // Breakage / wastage: -21 (a NEGATIVE quantity takes stock out).
    await movements.createAdjustment(productId: id, quantity: -21, reason: 'Damaged');
    await products.loadProducts();
    expect(_stockOf(s.container).stock, 3);

    // What the app sent to the backend.
    expect(s.inventory.requests.map((r) => r.toJson()), [
      {
        'productId': id,
        'quantity': 24.0,
        'storeId': 7, // the device's store, not a default
        'reason': 'Opening stock',
      },
      {
        'productId': id,
        'quantity': -21.0,
        'storeId': 7, // the device's store, not a default
        'reason': 'Damaged',
      },
    ]);

    // Inventory History: newest first, both present.
    final log = s.container.read(movementsProvider).value!;
    expect(log.map((m) => m.quantity), [-21, 24]);
    expect(log.map((m) => m.reason), ['Damaged', 'Opening stock']);
  });

  test('stock count: start, enter the counted quantity, post', () async {
    final s = _setUp();
    addTearDown(s.container.dispose);
    final products = s.container.read(productsProvider.notifier);
    await products.addProduct(_testItem());
    final id = _stockOf(s.container).id;
    await storeReady(s.container);
    await s.container
        .read(movementsProvider.notifier)
        .createAdjustment(productId: id, quantity: 10);

    final count = s.container.read(inventoryCountProvider.notifier);
    await count.startCount();
    var current = s.container.read(inventoryCountProvider).value!;
    expect(current.status, CountStatus.draft);
    expect(current.items.single.expectedStock, 10);

    // The shelf really holds 8, not 10.
    await count.recordEntry(snapshotId: id, countedQuantity: 8);
    current = s.container.read(inventoryCountProvider).value!;
    expect(current.status, CountStatus.inProgress);
    expect(current.items.single.discrepancy, -2);

    await count.post();
    current = s.container.read(inventoryCountProvider).value!;
    expect(current.status, CountStatus.completed);

    // Posting made 8 the item's real stock.
    await products.loadProducts();
    expect(_stockOf(s.container).stock, 8);
  });

  test('supplier: create then delete', () async {
    final s = _setUp();
    addTearDown(s.container.dispose);
    final suppliers = s.container.read(suppliersProvider.notifier);

    await suppliers
        .createSupplier(Supplier(name: 'Test Drinks Co', phone: '012345678'));
    expect(s.container.read(suppliersProvider).value!.single.name,
        'Test Drinks Co');

    await suppliers.deleteSupplier(1);
    expect(s.container.read(suppliersProvider).value, isEmpty);
  });

  testWidgets('Stock Lookup screen counts In / Low / Out of stock',
      (tester) async {
    final s = _setUp();
    addTearDown(s.container.dispose);
    // Three items: out (0), low (3), healthy (24).
    final base = Product.sample();
    await s.catalog.createProduct(
        base.copyWith(sku: 'T-OUT', nameEn: 'Out Item', stock: 0));
    await s.catalog.createProduct(
        base.copyWith(sku: 'T-LOW', nameEn: 'Low Item', stock: 3));
    await s.catalog.createProduct(
        base.copyWith(sku: 'T-OK', nameEn: 'Healthy Item', stock: 24));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: s.container,
        child: const MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: InventoryHubScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(InventoryHubScreen)),
    );

    // The big number on a summary card is the first Text in its Column.
    String cardValue(String label) {
      final column = find
          .ancestor(of: find.text(label), matching: find.byType(Column))
          .first;
      return tester
          .widget<Text>(
              find.descendant(of: column, matching: find.byType(Text)).first)
          .data!;
    }

    expect(cardValue(l10n.inventoryHubTotalLabel), '3');
    expect(cardValue(l10n.inventoryHubLowStockLabel), '1');
    expect(cardValue(l10n.inventoryHubOutOfStockLabel), '1');

    // Every item is listed with its SKU.
    expect(find.text('Out Item'), findsOneWidget);
    expect(find.text('Low Item'), findsOneWidget);
    expect(find.text('Healthy Item'), findsOneWidget);
  });

  test('low stock follows each item\'s own low-stock number, not a fixed 5',
      () {
    final base = Product.sample();
    // Threshold 20: 8 on hand IS low (the old fixed 5 said it was fine).
    final bigTicket = base.copyWith(stock: 8, lowStockThreshold: 20);
    // Threshold 2: 3 on hand is NOT low (the old fixed 5 said it was).
    final slowMover = base.copyWith(stock: 3, lowStockThreshold: 2);
    final empty = base.copyWith(stock: 0, lowStockThreshold: 20);
    final exactlyAtLimit = base.copyWith(stock: 5, lowStockThreshold: 5);

    expect(bigTicket.isLowOnStock, isTrue);
    expect(slowMover.isLowOnStock, isFalse);
    expect(exactlyAtLimit.isLowOnStock, isTrue);

    // Zero is "out", never "low".
    expect(empty.isOutOfStockNow, isTrue);
    expect(empty.isLowOnStock, isFalse);
    expect(bigTicket.isOutOfStockNow, isFalse);
  });

  // ── Receive Goods ─────────────────────────────────────────────────────

  PurchaseOrder _approvedOrder(int productId) => PurchaseOrder(
        id: 1,
        referenceNumber: 'PO-TEST-1',
        supplierId: 1,
        storeId: 1,
        status: 'APPROVED',
        lines: [
          PurchaseOrderLine(
            id: 11,
            productId: productId,
            productNameEn: 'Test Cola 330ml',
            quantity: 30,
            receivedQuantity: 0,
            unitCost: 1400,
          ),
          // Already fully delivered: nothing left to receive on this one.
          PurchaseOrderLine(
            id: 12,
            productId: productId,
            productNameEn: 'Already Delivered',
            quantity: 10,
            receivedQuantity: 10,
            unitCost: 500,
          ),
        ],
      );

  testWidgets('receive dialog: pre-fills the open quantity, receives it all',
      (tester) async {
    final order = _approvedOrder(280);
    ReceiveGoodsResult? result;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                result = await showReceiveGoodsDialog(context, order),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Line 1 starts at what is still open (30); line 2 is already delivered (0).
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('receive-qty-0')))
          .controller!
          .text,
      '30',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('receive-qty-1')))
          .controller!
          .text,
      '0',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('receive-qty-1')))
          .enabled,
      isFalse,
    );

    await tester.tap(find.text('Receive'));
    await tester.pumpAndSettle();

    // Only the line with a quantity is posted, tied to its PO line.
    expect(result, isNotNull);
    expect(result!.lines.map((l) => l.toJson()), [
      {
        'productId': 280,
        'purchaseOrderLineId': 11,
        'quantity': 30.0,
        'unitCost': 1400.0
      },
    ]);
  });

  testWidgets('receive dialog: partial delivery, and over-receiving is blocked',
      (tester) async {
    final order = _approvedOrder(280);
    ReceiveGoodsResult? result;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                result = await showReceiveGoodsDialog(context, order),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final l10n =
        AppLocalizations.of(tester.element(find.byType(ReceiveGoodsDialog)));

    // 31 of 30 open: refused, dialog stays open, nothing returned.
    await tester.enterText(find.byKey(const ValueKey('receive-qty-0')), '31');
    await tester.tap(find.text('Receive'));
    await tester.pumpAndSettle();
    expect(find.text(l10n.receiveGoodsTooMany), findsOneWidget);
    expect(find.byType(ReceiveGoodsDialog), findsOneWidget);
    expect(result, isNull);

    // Nothing entered at all: refused too.
    await tester.enterText(find.byKey(const ValueKey('receive-qty-0')), '0');
    await tester.tap(find.text('Receive'));
    await tester.pumpAndSettle();
    expect(find.text(l10n.receiveGoodsNothingToReceive), findsOneWidget);

    // 20 of 30 (the supplier delivered part of it) + a note.
    await tester.enterText(find.byKey(const ValueKey('receive-qty-0')), '20');
    await tester.enterText(find.byType(TextField).last, 'Truck 1');
    await tester.tap(find.text('Receive'));
    await tester.pumpAndSettle();
    expect(result!.lines.single.quantity, 20);
    expect(result!.notes, 'Truck 1');
  });

  test(
      'receiving goods adds the stock and moves the PO to PARTIALLY_RECEIVED, then RECEIVED',
      () async {
    final s = _setUp();
    addTearDown(s.container.dispose);
    final products = s.container.read(productsProvider.notifier);
    await products.addProduct(_testItem());
    final id = _stockOf(s.container).id;
    s.inventory.orders.add(_approvedOrder(id));

    final pos = s.container.read(purchaseOrdersProvider.notifier);
    await pos.loadOrders();
    var order = s.container.read(purchaseOrdersProvider).value!.single;
    expect(order.status, 'APPROVED');

    // First truck: 20 of the 30.
    final ref1 = await pos.receiveGoods(
      order,
      [
        GoodsReceiptLineInput(
            purchaseOrderLineId: 11,
            productId: id,
            quantity: 20,
            unitCost: 1400)
      ],
      notes: 'Truck 1',
    );
    expect(ref1, 'GRN-TEST-1');
    await products.loadProducts();
    expect(_stockOf(s.container).stock, 20);
    order = s.container.read(purchaseOrdersProvider).value!.single;
    expect(order.status, 'PARTIALLY_RECEIVED');
    expect(order.lines.first.openQuantity, 10);

    // What the app sent to POST /api/goods-receipts.
    expect(s.inventory.receiptPayloads.single, {
      'purchaseOrderId': 1,
      'storeId': 1,
      'notes': 'Truck 1',
      'lines': [
        {
          'productId': id,
          'purchaseOrderLineId': 11,
          'quantity': 20.0,
          'unitCost': 1400.0
        },
      ],
    });

    // Second truck: the remaining 10 -> fully received.
    await pos.receiveGoods(
      order,
      [
        GoodsReceiptLineInput(
            purchaseOrderLineId: 11,
            productId: id,
            quantity: 10,
            unitCost: 1400)
      ],
    );
    await products.loadProducts();
    expect(_stockOf(s.container).stock, 30);
    expect(s.container.read(purchaseOrdersProvider).value!.single.status,
        'RECEIVED');
  });
}
