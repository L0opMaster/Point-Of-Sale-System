import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/services/local_reference_cache.dart';
import 'package:frontend_flutter_pos/core/storage/web_kv_store_stub.dart';
import 'package:frontend_flutter_pos/core/storage/web_offline_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('WebOfflineCache', () {
    test('persists bootstrap snapshot and queries products/categories/customers/settings across reloads', () async {
      final WebOfflineCache cache = WebOfflineCache(store: PrefsWebKvStore());
      await cache.replaceBootstrapSnapshot(
        storeId: 2,
        settingsJson: <String, dynamic>{'businessName': 'Kaknnea Riverside', 'currency': 'USD'},
        categoriesJson: <Map<String, dynamic>>[
          <String, dynamic>{'id': 1, 'nameEn': 'Coffee', 'nameKm': 'កាហ្វេ', 'active': true},
          <String, dynamic>{'id': 2, 'nameEn': 'Archived', 'active': false},
        ],
        productsJson: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 10,
            'nameEn': 'Iced Latte',
            'nameKm': 'ឡាតេទឹកកក',
            'sku': 'LAT-01',
            'barcode': '88500010',
            'categoryId': 1,
            'price': 3.5,
          },
          <String, dynamic>{
            'id': 11,
            'nameEn': 'Espresso',
            'sku': 'ESP-01',
            'barcode': '88500011',
            'categoryId': 1,
            'price': 2.5,
          },
        ],
        paymentMethodsJson: <Map<String, dynamic>>[
          <String, dynamic>{'id': 1, 'code': 'CASH', 'name': 'Cash', 'cash': true, 'active': true},
          <String, dynamic>{'id': 2, 'code': 'ABA', 'name': 'ABA KHQR', 'cash': false, 'active': true},
        ],
        customersJson: <Map<String, dynamic>>[
          <String, dynamic>{'id': 5, 'displayName': 'Dara Sok', 'phone': '012345678', 'code': 'C-005'},
        ],
        generatedAt: '2026-12-21T10:00:00Z',
      );

      // Fresh WebOfflineCache instance reads back persisted SharedPreferences snapshot.
      final WebOfflineCache reloaded = WebOfflineCache(store: PrefsWebKvStore());
      final Map<String, dynamic>? settings = await reloaded.getCachedSettings(2);
      expect(settings?['businessName'], 'Kaknnea Riverside');

      final List<Map<String, dynamic>> categories = await reloaded.queryCachedCategories();
      expect(categories.map((c) => c['nameEn']), <String>['Coffee']);

      final List<Map<String, dynamic>> searchProducts =
          await reloaded.queryCachedProducts(storeId: 2, query: 'lat');
      expect(searchProducts, hasLength(1));
      expect(searchProducts.single['sku'], 'LAT-01');

      final Map<String, dynamic>? byBarcode =
          await reloaded.findCachedProductByBarcode(storeId: 2, barcode: '88500011');
      expect(byBarcode?['nameEn'], 'Espresso');

      final List<Map<String, dynamic>> methods = await reloaded.queryCachedPaymentMethods();
      expect(methods.map((m) => m['code']), <String>['CASH', 'ABA']);

      final List<Map<String, dynamic>> customers = await reloaded.queryCachedCustomers(query: '012345');
      expect(customers.single['displayName'], 'Dara Sok');

      expect(await reloaded.getMetadata('last_bootstrap_store_id'), '2');

      // Write-through updates & deletions reflect immediately without waiting for bootstrap sync.
      await reloaded.upsertCachedProduct(
        storeId: 2,
        productJson: <String, dynamic>{
          'id': 11,
          'nameEn': 'Double Espresso',
          'sku': 'ESP-01',
          'barcode': '88500011',
          'categoryId': 1,
          'price': 3.25,
        },
      );
      expect(
        (await reloaded.findCachedProductByBarcode(storeId: 2, barcode: '88500011'))?['nameEn'],
        'Double Espresso',
      );
      await reloaded.deleteCachedProduct(storeId: 2, productId: 10);
      expect(await reloaded.queryCachedProducts(storeId: 2, query: 'lat'), isEmpty);

      await reloaded.upsertCachedCustomer(<String, dynamic>{
        'id': 5,
        'displayName': 'Dara Sok Updated',
        'phone': '012345678',
        'code': 'C-005',
      });
      expect(
        (await reloaded.queryCachedCustomers(query: '012345')).single['displayName'],
        'Dara Sok Updated',
      );
      await reloaded.deleteCachedCustomer(5);
      expect(await reloaded.queryCachedCustomers(query: '012345'), isEmpty);

      await reloaded.clear();
      expect(await reloaded.getCachedSettings(2), isNull);
      expect(await reloaded.queryCachedProducts(storeId: 2), isEmpty);
    });
  });

  group('LocalReferenceCache', () {
    test('caches only safe reference GETs and invalidates on mutation', () {
      DateTime now = DateTime.utc(2026, 12, 21, 10, 0, 0);
      final LocalReferenceCache cache = LocalReferenceCache(now: () => now);

      final RequestOptions catGet = RequestOptions(path: '/api/categories', method: 'GET');
      final RequestOptions productGet = RequestOptions(path: '/api/products/pos-catalog', method: 'GET');
      final RequestOptions saleGet = RequestOptions(path: '/api/pos/sales', method: 'GET');

      expect(LocalReferenceCache.isCacheable(catGet), isTrue);
      expect(LocalReferenceCache.isCacheable(productGet), isFalse);
      expect(LocalReferenceCache.isCacheable(saleGet), isFalse);

      cache.write(catGet, <Map<String, Object>>[
        <String, Object>{'id': 1, 'nameEn': 'Coffee'},
      ]);
      expect(cache.read(catGet), isNotNull);

      cache.invalidateForMutation('/api/categories/1');
      expect(cache.read(catGet), isNull);

      cache.write(catGet, <Map<String, Object>>[
        <String, Object>{'id': 1, 'nameEn': 'Tea'},
      ]);
      now = now.add(const Duration(seconds: 61));
      expect(cache.read(catGet), isNull);
      expect(cache.read(catGet, allowStale: true), isNotNull);
    });
  });
}
