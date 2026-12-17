import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_waiter_order/core/services/api_service.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/models/waiter_product.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/providers/products_provider.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/services/product_service.dart';

/// The catalog request carries the table being ordered for, so the server shows the stock of THAT TABLE'S store (multi-store step 7).

class _RecordingApiService extends ApiService {
  final List<Map<String, dynamic>?> queries = [];

  @override
  Future<T> get<T>(
    final String path, {
    final Map<String, dynamic>? queryParameters,
    final T Function(Object? data)? fromJson,
  }) async {
    queries.add(queryParameters);
    return fromJson != null ? fromJson(<dynamic>[]) : (<dynamic>[] as T);
  }
}

class _RecordingProductService implements ProductService {
  final List<int?> tableIds = [];

  @override
  Future<List<WaiterProduct>> listProducts({
    final int page = 0,
    final int size = 24,
    final String? query,
    final int? categoryId,
    final int? tableId,
  }) async {
    tableIds.add(tableId);
    return const [];
  }
}

void main() {
  test('listProducts sends tableId as a query parameter', () async {
    final http = _RecordingApiService();
    await ProductService(http).listProducts(tableId: 42);
    expect(http.queries.single!['tableId'], 42);
  });

  test('listProducts without a table sends none', () async {
    final http = _RecordingApiService();
    await ProductService(http).listProducts();
    expect(http.queries.single!.containsKey('tableId'), isFalse);
  });

  test('the order screen\'s catalog loads for the selected table and reloads when the table changes', () async {
    final service = _RecordingProductService();
    final container = ProviderContainer(overrides: [productServiceProvider.overrideWithValue(service)]);
    addTearDown(container.dispose);
    container.read(selectedTableIdProvider.notifier).state = 7;
    container.read(productsProvider);
    await pumpEventQueue();
    expect(service.tableIds.last, 7);
    container.read(selectedTableIdProvider.notifier).state = 9;
    await pumpEventQueue();
    expect(service.tableIds.last, 9);
  });
}
