import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/storage/offline_database.dart';
import 'package:path/path.dart' as p;

void main() {
  late OfflineDatabase db;

  setUp(() async {
    db = OfflineDatabase.inMemory();
    await db.open();
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'bootstrap snapshot caches catalog, barcode, categories, settings & customers',
    () async {
      await db.replaceBootstrapSnapshot(
        storeId: 1,
        settingsJson: <String, dynamic>{
          'businessName': 'KAKNNEA Cafe',
          'currency': 'USD',
          'taxInclusive': false,
          'exchangeRateKhr': 4100,
        },
        categoriesJson: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 10,
            'nameEn': 'Coffee',
            'nameKm': 'កាហ្វេ',
            'active': true,
          },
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
          <String, dynamic>{
            'id': 1,
            'code': 'CASH',
            'name': 'Cash',
            'cash': true,
            'active': true,
          },
        ],
        customersJson: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 50,
            'code': 'C50',
            'displayName': 'Dara Sok',
            'phone': '012999888',
            'loyaltyPoints': 25,
          },
        ],
        generatedAt: '2026-12-16T10:00:00Z',
      );

      final prods = await db.queryCachedProducts(storeId: 1, query: 'espr');
      expect(prods, hasLength(1));
      expect(prods.first['sku'], 'ESP-01');

      final byBarcode = await db.findCachedProductByBarcode(
        storeId: 1,
        barcode: '885000111222',
      );
      expect(byBarcode?['id'], 100);

      final cats = await db.queryCachedCategories();
      expect(cats, hasLength(1));

      final customers = await db.queryCachedCustomers(query: '012999');
      expect(customers.first['displayName'], 'Dara Sok');

      final settings = await db.getCachedSettings(1);
      expect(settings?['businessName'], 'KAKNNEA Cafe');
    },
  );

  test(
    'recordOfflineSale allocates monotonic OFF numbers, queues outbox atomically, and handles sync lifecycle',
    () async {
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
        syncPayload: <String, dynamic>{
          'lines': <Object>[],
          'payments': <Object>[],
        },
        stockDeductions: const <({int productId, double qty})>[
          (productId: 100, qty: 3.0),
        ],
      );
      final second = await db.recordOfflineSale(
        clientRef: 'ref-2',
        terminalShortCode: 'TERM',
        storeId: 1,
        shiftId: 12,
        grandTotal: 4.0,
        paidAmount: 4.0,
        syncPayload: <String, dynamic>{
          'lines': <Object>[],
          'payments': <Object>[],
        },
        stockDeductions: const <({int productId, double qty})>[],
      );

      expect(first.offlineReceiptRef.endsWith('-0001'), isTrue);
      expect(second.offlineReceiptRef.endsWith('-0002'), isTrue);

      final prodsAfter = await db.queryCachedProducts(storeId: 1);
      expect((prodsAfter.first['availableSaleQty'] as num).toDouble(), 2.0);
      final counts = await db.getOutboxCounts();
      expect(counts.pending, 2);

      final claimed1 = await db.claimNextDuePendingOutboxItem();
      expect(claimed1?.clientRef, 'ref-1');
      await db.markOutboxConflict(
        outboxId: claimed1!.id,
        clientRef: 'ref-1',
        error: 'Bad item',
      );

      final countsMid = await db.getOutboxCounts();
      expect(countsMid.pending, 1);
      expect(countsMid.conflict, 1);

      await db.retryConflictItem('ref-1');
      final countsAfterRetry = await db.getOutboxCounts();
      expect(countsAfterRetry.pending, 2);
      expect(countsAfterRetry.conflict, 0);
    },
  );

  test(
    'tracked product stock decrements are reflected in hydrated queries and multi-store keys do not collide',
    () async {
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
        syncPayload: <String, dynamic>{
          'lines': <Object>[],
          'payments': <Object>[],
        },
        stockDeductions: const <({int productId, double qty})>[
          (productId: 100, qty: 2.0),
        ],
      );

      final store1Prods = await db.queryCachedProducts(storeId: 1);
      final store2Prods = await db.queryCachedProducts(storeId: 2);
      expect((store1Prods.first['availableSaleQty'] as num).toDouble(), 3.0);
      expect((store2Prods.first['availableSaleQty'] as num).toDouble(), 9.0);
      expect(await db.getMetadata('last_bootstrap_store_id'), '2');

      final barcodeStore1 = await db.findCachedProductByBarcode(
        storeId: 1,
        barcode: '111',
      );
      expect((barcodeStore1?['availableSaleQty'] as num).toDouble(), 3.0);

      final store1Sales = await db.listOfflineSales(storeId: 1);
      final store2Sales = await db.listOfflineSales(storeId: 2);
      expect(store1Sales, hasLength(1));
      expect(store2Sales, isEmpty);
    },
  );

  test(
    'local offline held tickets allocate distinct negative integer IDs, isolate stores, and clean up cleanly',
    () async {
      final first = await db.upsertHeldTicket(<String, dynamic>{
        'storeId': 1,
        'status': 'open',
        'cart': <Object>[],
      });
      final second = await db.upsertHeldTicket(<String, dynamic>{
        'storeId': 2,
        'status': 'open',
        'cart': <Object>[],
      });
      expect(first['id'], -1);
      expect(second['id'], -2);

      expect(
        (await db.listHeldTickets(storeId: 1)).map((e) => e['id']).toList(),
        <Object>[-1],
      );
      expect(
        (await db.listHeldTickets(storeId: 2)).map((e) => e['id']).toList(),
        <Object>[-2],
      );

      final released = await db.releaseLocalInProgressTicket('-1');
      expect(released?['status'], 'open');

      await db.deleteHeldTicket('-1');
      final list = await db.listHeldTickets();
      expect(list.map((e) => e['id']).toList(), <Object>[-2]);
    },
  );

  test('reopening database recovers IN_FLIGHT outbox rows back to PENDING', () async {
    final tempDir = Directory.systemTemp.createTempSync('offline_db_crash_');
    addTearDown(() => tempDir.deleteSync(recursive: true));
    final dbFile = p.join(tempDir.path, 'crash.db');

    final firstOpen = OfflineDatabase.forTesting(dbFile);
    await firstOpen.open();
    await firstOpen.recordOfflineSale(
      clientRef: 'crash-ref-1',
      terminalShortCode: 'T1',
      storeId: 1,
      shiftId: 1,
      grandTotal: 5.0,
      paidAmount: 5.0,
      syncPayload: const <String, dynamic>{},
      stockDeductions: const <({int productId, double qty})>[],
    );
    final claimed = await firstOpen.claimNextDuePendingOutboxItem();
    expect(claimed?.status, SyncOutboxStatus.inFlight);
    await firstOpen.close();

    final reopened = OfflineDatabase.forTesting(dbFile);
    await reopened.open();
    final recovered = await reopened.claimNextDuePendingOutboxItem();
    expect(recovered?.clientRef, 'crash-ref-1');
    expect(recovered?.status, SyncOutboxStatus.inFlight);
    await reopened.close();
  });

  test(
    'pruneSyncedHistory removes old SYNCED rows while preserving PENDING, IN_FLIGHT, and CONFLICT rows',
    () async {
      final rawDb = await db.open();
      final oldIso = DateTime.now()
          .toUtc()
          .subtract(const Duration(days: 45))
          .toIso8601String();
      final freshIso = DateTime.now().toUtc().toIso8601String();

      Future<void> insertPair(String clientRef, String status, String createdAt) async {
        await rawDb.insert('offline_sales', <String, Object?>{
          'client_ref': clientRef,
          'offline_receipt_ref': 'OFF-$clientRef',
          'store_id': 1,
          'shift_id': 1,
          'grand_total': 1.0,
          'paid_amount': 1.0,
          'status': 'PAID',
          'payload_json': '{}',
          'sync_status': status,
          'created_at': createdAt,
        });
        await rawDb.insert('sync_outbox', <String, Object?>{
          'entity_type': 'SALE',
          'client_ref': clientRef,
          'payload_json': '{}',
          'status': status,
          'retry_count': 0,
          'created_at': createdAt,
        });
      }

      await insertPair('old-synced', SyncOutboxStatus.synced, oldIso);
      await insertPair('fresh-synced', SyncOutboxStatus.synced, freshIso);
      await insertPair('old-pending', SyncOutboxStatus.pending, oldIso);
      await insertPair('old-inflight', SyncOutboxStatus.inFlight, oldIso);
      await insertPair('old-conflict', SyncOutboxStatus.conflict, oldIso);

      final deletedSales = await db.pruneSyncedHistory(
        retention: const Duration(days: 30),
      );
      expect(deletedSales, 1);

      final remainingSales = await db.listOfflineSales(limit: 20);
      expect(
        remainingSales.map((s) => s.clientRef).toSet(),
        <String>{
          'fresh-synced',
          'old-pending',
          'old-inflight',
          'old-conflict',
        },
      );
    },
  );
}
