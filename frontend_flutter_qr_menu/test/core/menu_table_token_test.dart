import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_qr_menu/core/models/product.dart';
import 'package:frontend_flutter_qr_menu/core/providers/catalog_provider.dart';
import 'package:frontend_flutter_qr_menu/core/providers/services_providers.dart';
import 'package:frontend_flutter_qr_menu/core/providers/table_session_provider.dart';
import 'package:frontend_flutter_qr_menu/core/services/api_service.dart';
import 'package:frontend_flutter_qr_menu/core/services/qr_menu_api.dart';

/// The menu request carries the table's token, so the server can answer with the availability of the TABLE'S store (multi-store step 7).

class _RecordingApiService extends ApiService {
  final List<Map<String, dynamic>?> queries = [];

  @override
  Future<T> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    T Function(Object? data)? fromJson,
  }) async {
    queries.add(queryParameters);
    return fromJson != null ? fromJson(<dynamic>[]) : (<dynamic>[] as T);
  }
}

class _FixedTableSessionNotifier extends TableSessionNotifier {
  _FixedTableSessionNotifier(TableSessionState initial)
    : super(QrMenuApi(ApiService())) {
    state = initial;
  }
}

class _RecordingQrMenuApi extends QrMenuApi {
  _RecordingQrMenuApi() : super(ApiService());

  final List<String?> tokens = [];

  @override
  Future<List<Product>> getProducts({
    int? page,
    int? size,
    String? query,
    int? categoryId,
    String? tableToken,
  }) async {
    tokens.add(tableToken);
    return const <Product>[];
  }
}

void main() {
  test('getProducts sends tableToken as a query parameter', () async {
    final http = _RecordingApiService();
    await QrMenuApi(http).getProducts(page: 0, size: 20, tableToken: 'tok-123');
    expect(http.queries.single!['tableToken'], 'tok-123');
  });

  test('getProducts without a token sends none (older behaviour)', () async {
    final http = _RecordingApiService();
    await QrMenuApi(http).getProducts(page: 0, size: 20);
    expect(http.queries.single!.containsKey('tableToken'), isFalse);
  });

  test('the menu loads with the token of the table session', () async {
    final api = _RecordingQrMenuApi();
    final container = ProviderContainer(
      overrides: [
        qrMenuApiProvider.overrideWithValue(api),
        tableSessionProvider.overrideWith(
          (ref) => _FixedTableSessionNotifier(
            const TableSessionState(
              status: TableSessionStatus.ready,
              token: 'table-token',
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(menuProductsProvider);
    await pumpEventQueue();
    expect(api.tokens, isNotEmpty);
    expect(api.tokens.every((t) => t == 'table-token'), isTrue);
  });
}
