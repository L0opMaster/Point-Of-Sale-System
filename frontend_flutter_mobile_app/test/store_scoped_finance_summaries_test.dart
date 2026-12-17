import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/services/store_scoped_reads.dart';

// Multi-store step 11: the finance summaries and month totals carry the store; writes and the finance reports (not yet) do not.
RequestOptions _req(String method, String path) => RequestOptions(path: path, method: method, queryParameters: <String, dynamic>{});

void main() {
  tearDown(StoreScopedReads.reset);

  test('the balance summaries and month totals carry the store', () {
    StoreScopedReads.deviceStoreId = 4;
    for (final path in [
      '/api/shifts/z-report/history', '/api/finance/ap-summary', '/api/finance/ar-summary', '/api/finance/ap-ledger', '/api/expenses/summary',
      '/api/other-incomes/summary', '/api/daily-purchases/summary',
    ]) {
      final o = _req('GET', path);
      StoreScopedReads.addTo(o);
      expect(o.queryParameters['storeId'], 4, reason: path);
    }
    final post = _req('POST', '/api/expenses/summary');
    StoreScopedReads.addTo(post);
    expect(post.queryParameters.containsKey('storeId'), isFalse);
  });

  test('a store the caller already chose is kept', () {
    StoreScopedReads.deviceStoreId = 4;
    final o = _req('GET', '/api/finance/ap-summary')..queryParameters['storeId'] = 9;
    StoreScopedReads.addTo(o);
    expect(o.queryParameters['storeId'], 9);
  });
}
