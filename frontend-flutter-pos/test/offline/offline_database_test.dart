import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/storage/offline_database.dart';

void main() {
  late OfflineDatabase db;

  setUp(() async {
    db = OfflineDatabase.inMemory();
    await db.open();
  });

  tearDown(() async {
    await db.close();
  });

  test('bootstrap snapshot caches catalog, barcode, categories, settings & customers', () async {
    await db.replaceBootstrapSnapshot(
      storeId: 1,
      settingsJson: <String, dynamic>{
        'businessName': 'KAKNNEA Cafe',
        'currency': 'USD',
        'taxInclusive': false,
        'exchangeRateKhr': 4100,
      },
      categoriesJson: <Map<String, dynamic>>[
        <String, dynamic>{'id': 10, 'nameEn': 'Coffee', 'nameKm': 'កាហ្វេ', 'active': true},
      ],
      productsJson: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 100,
          'sku': 'ESP-01',
          'barcode': '885000111222',
          'nameEn': 'Espresso',
          'nameKm': 'អេស្ព្រេសសូ',
          'price': 3.00,
          'effectiveTaxRate': 0.10,
          'taxRate': 0.10,
          'taxEnabled': true,
          'trackInventory': true,
          'availableSaleQty': 15.0,
          'saleUnitAllowsFraction': false,
          'categoryId': 10,
        },
      ],
      paymentMethodsJson: <Map<String, dynamic>>[
        <String, dynamic>{'id': 1, 'code': 'CASH', 'name': 'Cash', 'cash': true, 'active': true},
      ],
      customersJson: <Map<String, dynamic>>[
        <String, dynamic>{'id': 50, 'code': 'C50', 'displayName': 'Dara Sok', 'phone': '012999888', 'loyaltyPoints': 25},
      ],
      generatedAt: '2026-12-16T10:00:00Z',
    );

    final prods = await db.queryCachedProducts(storeId: 1, query: 'espr');
    expect(prods, hasLength(1));
    expect(prods.first['sku'], 'ESP-01');

    final byBarcode = await db.findCachedProductByBarcode(storeId: 1, barcode: '885000111222');
    expect(byBarcode?['id'], 100);

    final cats = await db.queryCachedCategories();
    expect(cats, hasLength(1));

    final customers = await db.queryCachedCustomers(query: '012999');
    expect(customers.first['displayName'], 'Dara Sok');

    final settings = await db.getCachedSettings(1);
    expect(settings?['businessName'], 'KAKNNEA Cafe');
  });

  test('recordOfflineSale allocates monotonic OFF numbers, queues outbox atomically, and handles sync lifecycle', () async {
    await db.replaceBootstrapSnapshot(
      storeId: 1,
      settingsJson: const <String, dynamic>{'businessName': 'Test'},
      categoriesJson: const <Map<String, dynamic>>[],
      productsJson: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 100,
          'sku': 'LATTE',
          'barcode': '12345',
          'nameEn': 'Latte',
          'price': 4.00,
          'availableSaleQty': 2.0,
        },
      ],
      paymentMethodsJson: const <Map<String, dynamic>>[],
      customersJson: const <Map<String, dynamic>>[],
      generatedAt: '2026-12-16T10:00:00Z',
    );

    final first = await db.recordOfflineSale(
      clientRef: 'ref-1',
      terminalShortCode: 'TERM',
      storeId: 1,
      shiftId: 12,
      grandTotal: 12.0,
      paidAmount: 12.0,
      syncPayload: <String, dynamic>{'lines': <Object>[], 'payments': <Object>[]},
      stockDeductions: const <({int productId, double qty})>[(productId: 100, qty: 3.0)],
    );
    final second = await db.recordOfflineSale(
      clientRef: 'ref-2',
      terminalShortCode: 'TERM',
      storeId: 1,
      shiftId: 12,
      grandTotal: 4.0,
      paidAmount: 4.0,
      syncPayload: <String, dynamic>{'lines': <Object>[], 'payments': <Object>[]},
      stockDeductions: const <({int productId, double qty})>[],
    );

    expect(first.offlineReceiptRef.endsWith('-0001'), isTrue);
    expect(second.offlineReceiptRef.endsWith('-0002'), isTrue);

    final prodsAfter = await db.queryCachedProducts(storeId: 1);
    expect((prodsAfter.first['availableSaleQty'] as num).toDouble(), 2.0); // json_payload stays snapshot; column decremented
    final counts = await db.getOutboxCounts();
    expect(counts.pending, 2);

    final claimed1 = await db.claimNextDuePendingOutboxItem();
    expect(claimed1?.clientRef, 'ref-1');
    await db.markOutboxConflict(outboxId: claimed1!.id, clientRef: 'ref-1', error: 'Bad item');

    final countsMid = await db.getOutboxCounts();
    expect(countsMid.pending, 1);
    expect(countsMid.conflict, 1);

    await db.retryConflictItem('ref-1');
    final countsAfterRetry = await db.getOutboxCounts();
    expect(countsAfterRetry.pending, 2);
    expect(countsAfterRetry.conflict, 0);
  });

  test('tracked product stock decrements are reflected in hydrated queries and multi-store keys do not collide', () async {
    await db.replaceBootstrapSnapshot(
      storeId: 1,
      settingsJson: const <String, dynamic>{'businessName': 'Store One'},
      categoriesJson: const <Map<String, dynamic>>[],
      productsJson: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 100,
          'sku': 'LATTE-S1',
          'barcode': '111',
          'nameEn': 'Latte',
          'price': 4.00,
          'trackInventory': true,
          'availableSaleQty': 5.0,
        },
      ],
      paymentMethodsJson: const <Map<String, dynamic>>[],
      customersJson: const <Map<String, dynamic>>[],
      generatedAt: '2026-12-16T10:00:00Z',
    );
    await db.replaceBootstrapSnapshot(
      storeId: 2,
      settingsJson: const <String, dynamic>{'businessName': 'Store Two'},
      categoriesJson: const <Map<String, dynamic>>[],
      productsJson: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 100,
          'sku': 'LATTE-S2',
          'barcode': '111',
          'nameEn': 'Latte',
          'price': 4.50,
          'trackInventory': true,
          'availableSaleQty': 9.0,
        },
      ],
      paymentMethodsJson: const <Map<String, dynamic>>[],
      customersJson: const <Map<String, dynamic>>[],
      generatedAt: '2026-12-16T10:01:00Z',
    );

    await db.recordOfflineSale(
      clientRef: 'ref-s1',
      terminalShortCode: 'T1',
      storeId: 1,
      shiftId: 1,
      grandTotal: 8.0,
      paidAmount: 8.0,
      syncPayload: <String, dynamic>{'lines': <Object>[], 'payments': <Object>[]},
      stockDeductions: const <({int productId, double qty})>[(productId: 100, qty: 2.0)],
    );

    final store1Prods = await db.queryCachedProducts(storeId: 1);
    final store2Prods = await db.queryCachedProducts(storeId: 2);
    expect((store1Prods.first['availableSaleQty'] as num).toDouble(), 3.0);
    expect((store2Prods.first['availableSaleQty'] as num).toDouble(), 9.0);
    expect(await db.getMetadata('last_bootstrap_store_id'), '2');

    final barcodeStore1 = await db.findCachedProductByBarcode(storeId: 1, barcode: '111');
    expect((barcodeStore1?['availableSaleQty'] as num).toDouble(), 3.0);
  });

  test('local offline held tickets allocate distinct negative integer IDs and clean up cleanly', () async {
    final first = await db.upsertHeldTicket(<String, dynamic>{
      'status': 'open',
      'cart': <Object>[],
    });
    final second = await db.upsertHeldTicket(<String, dynamic>{
      'status': 'open',
      'cart': <Object>[],
    });
    expect(first['id'], -1);
    expect(second['id'], -2);

    final released = await db.releaseLocalInProgressTicket('-1');
    expect(released?['status'], 'open');

    await db.deleteHeldTicket('-1');
    final list = await db.listHeldTickets();
    expect(list.map((e) => e['id']).toList(), <Object>[-2]);
  });

  test('replaceBootstrapSnapshot preserves stock deductions for unsynced offline sales', () async {
    await db.recordOfflineSale(
      clientRef: 'pending-stock-1',
      terminalShortCode: 'T1',
      storeId: 1,
      shiftId: 1,
      grandTotal: 4.0,
      paidAmount: 4.0,
      syncPayload: <String, dynamic>{
        'lines': <Map<String, dynamic>>[
          <String, dynamic>{'productId': 100, 'quantity': 3.0},
        ],
        'payments': <Object>[],
      },
      stockDeductions: const <({int productId, double qty})>[],
    );

    await db.replaceBootstrapSnapshot(
      storeId: 1,
      settingsJson: const <String, dynamic>{'businessName': 'Store One'},
      categoriesJson: const <Map<String, dynamic>>[],
      productsJson: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 100,
          'sku': 'LATTE-S1',
          'barcode': '111',
          'nameEn': 'Latte',
          'price': 4.00,
          'trackInventory': true,
          'availableSaleQty': 10.0,
        },
      ],
      paymentMethodsJson: const <Map<String, dynamic>>[],
      customersJson: const <Map<String, dynamic>>[],
      generatedAt: '2026-12-16T10:05:00Z',
    );

    final prods = await db.queryCachedProducts(storeId: 1);
    expect((prods.first['availableSaleQty'] as num).toDouble(), 7.0);
  });
}
