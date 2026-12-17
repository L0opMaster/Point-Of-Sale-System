// Store-scoped reads carry the store the app is working in - and only those reads, only when a store is known, never over a
// store the caller already chose.
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';

RequestOptions _req(String method, String path, [Map<String, dynamic>? query]) =>
    RequestOptions(path: path, method: method, queryParameters: query ?? <String, dynamic>{});

void main() {
  tearDown(StoreScopedReads.reset);

  test('lists, store-scoped reports and the finance reports get the store; other reads and writes do not', () {
    StoreScopedReads.deviceStoreId = 4;
    for (final path in [
      '/api/pos/sales', '/api/pos/sales/active-shift', '/api/products/pos-catalog', '/api/products', '/api/tables', '/api/tables/active', '/api/tables/stats', '/api/pos/reservations', '/api/pos/dining-sessions/open', '/api/pos/open-tickets', '/api/pos/held-tickets', '/api/pos/predefined-tickets', '/api/pos/predefined-tickets/occupancy', '/api/shifts', '/api/shifts/active', '/api/shifts/current', '/api/shifts/history', '/api/shifts/pending-approval', '/api/shifts/x-report/current', '/api/purchase-orders',
      '/api/purchase-returns', '/api/goods-receipts', '/api/purchases', '/api/purchase-rfqs', '/api/supplier-invoices',
      '/api/reports/daily', '/api/reports/sales', '/api/reports/monthly', '/api/reports/stock-movements',
      // the finance reports are store-scoped on the server (V180)
      '/api/reports/profit-loss', '/api/reports/income', '/api/reports/purchase-cost',
    ]) {
      final o = _req('GET', path);
      StoreScopedReads.addTo(o);
      expect(o.queryParameters['storeId'], 4, reason: path);
    }
    for (final path in ['/api/reports/expense', '/api/pos/sales/5/receipt', '/api/products/7']) {
      final o = _req('GET', path);
      StoreScopedReads.addTo(o);
      expect(o.queryParameters.containsKey('storeId'), isFalse, reason: path);
    }
    final post = _req('POST', '/api/purchase-orders');
    StoreScopedReads.addTo(post);
    expect(post.queryParameters.containsKey('storeId'), isFalse);
  });

  test('the register catalog follows the owner\'s switcher, not the device\'s store; "All stores" does not widen it', () {
    StoreScopedReads.deviceStoreId = 1;
    StoreScopedReads.switcherStoreId = 2;
    final o = _req('GET', '/api/products/pos-catalog', {'page': 0, 'size': 24});
    StoreScopedReads.addTo(o);
    expect(o.queryParameters['storeId'], 2);

    StoreScopedReads.allStoresView = true; // selling is bound to one store: the catalog is never combined
    final again = _req('GET', '/api/products/pos-catalog');
    StoreScopedReads.addTo(again);
    expect(again.queryParameters['storeId'], 2);
  });

  test('the register search, category filter and barcode lookup follow the switcher like the catalog does', () {
    StoreScopedReads.deviceStoreId = 1;
    StoreScopedReads.switcherStoreId = 2;
    final o = _req('GET', '/api/products', {'q': '8851234', 'page': 0, 'size': 50});
    StoreScopedReads.addTo(o);
    expect(o.queryParameters['storeId'], 2);
    // only a read: creating a product is not store-scoped
    final post = _req('POST', '/api/products');
    StoreScopedReads.addTo(post);
    expect(post.queryParameters.containsKey('storeId'), isFalse);
  });

  test('"All stores" leaves the store off the finance reports too (a combined P&L)', () {
    StoreScopedReads.deviceStoreId = 4;
    StoreScopedReads.allStoresView = true;
    for (final path in ['/api/reports/profit-loss', '/api/reports/income', '/api/reports/purchase-cost', '/api/reports/sales']) {
      final o = _req('GET', path);
      StoreScopedReads.addTo(o);
      expect(o.queryParameters.containsKey('storeId'), isFalse, reason: path);
    }
    // ... but a list that cannot be combined keeps its store
    final list = _req('GET', '/api/shifts');
    StoreScopedReads.addTo(list);
    expect(list.queryParameters['storeId'], 4);
  });

  test('nothing is added while no store is known, and a store the caller chose is kept', () {
    final none = _req('GET', '/api/reports/sales');
    StoreScopedReads.addTo(none);
    expect(none.queryParameters.containsKey('storeId'), isFalse);
    StoreScopedReads.chosenStoreId = 9;
    final chosen = _req('GET', '/api/reports/sales', {'storeId': 2});
    StoreScopedReads.addTo(chosen);
    expect(chosen.queryParameters['storeId'], 2);
  });

  test('the device store wins over a picked store', () {
    StoreScopedReads.chosenStoreId = 9;
    expect(StoreScopedReads.currentStoreId, 9);
    StoreScopedReads.deviceStoreId = 4;
    expect(StoreScopedReads.currentStoreId, 4);
  });
}
