// Store-scoped reads carry the store the app is working in - and only those reads, only when a store is known, never over a
// store the caller already chose.
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/services/store_scoped_reads.dart';

RequestOptions _req(String method, String path, [Map<String, dynamic>? query]) =>
    RequestOptions(path: path, method: method, queryParameters: query ?? <String, dynamic>{});

void main() {
  tearDown(StoreScopedReads.reset);

  test('lists, store-scoped reports and finance reports get the store; other reads and writes do not', () {
    StoreScopedReads.deviceStoreId = 4;
    for (final path in [
      '/api/products', '/api/pos/sales', '/api/pos/sales/active-shift', '/api/tables', '/api/tables/active', '/api/tables/stats', '/api/pos/reservations', '/api/pos/dining-sessions/open', '/api/pos/open-tickets', '/api/pos/held-tickets', '/api/pos/predefined-tickets', '/api/pos/predefined-tickets/occupancy', '/api/shifts', '/api/shifts/active', '/api/shifts/current', '/api/shifts/history', '/api/shifts/pending-approval', '/api/shifts/x-report/current', '/api/expenses', '/api/other-incomes', '/api/purchase-orders',
      '/api/purchase-returns', '/api/goods-receipts', '/api/purchases', '/api/purchase-rfqs', '/api/supplier-invoices',
      '/api/reports/daily', '/api/reports/sales', '/api/reports/monthly', '/api/reports/stock-movements',
      '/api/reports/profit-loss', '/api/reports/income', '/api/reports/purchase-cost', '/api/reports/inventory-valuation',
    ]) {
      final o = _req('GET', path);
      StoreScopedReads.addTo(o);
      expect(o.queryParameters['storeId'], 4, reason: path);
    }
    for (final path in ['/api/reports/expense', '/api/pos/sales/5/receipt']) {
      final o = _req('GET', path);
      StoreScopedReads.addTo(o);
      expect(o.queryParameters.containsKey('storeId'), isFalse, reason: path);
    }
    final post = _req('POST', '/api/purchase-orders');
    StoreScopedReads.addTo(post);
    expect(post.queryParameters.containsKey('storeId'), isFalse);
  });

  test('"All stores" leaves the store off the finance reports and expenses lists too', () {
    StoreScopedReads.deviceStoreId = 4;
    StoreScopedReads.allStoresView = true;
    for (final path in ['/api/reports/profit-loss', '/api/reports/income', '/api/reports/purchase-cost', '/api/expenses', '/api/other-incomes']) {
      final o = _req('GET', path);
      StoreScopedReads.addTo(o);
      expect(o.queryParameters.containsKey('storeId'), isFalse, reason: path);
    }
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
