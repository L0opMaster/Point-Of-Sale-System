import '../config/app_config.dart';
import '../models/category.dart';
import '../models/order.dart';
import '../models/product.dart';
import '../models/table_info.dart';
import 'api_service.dart';

/// Typed client for the public `/api/public/qr/**` endpoints — see
/// `backend-spring-boot/.../controller/QrMenuController.java` for the
/// authoritative contract. No auth token is ever sent; these endpoints are
/// intentionally unauthenticated (permitAll) and re-validate everything
/// server-side.
class QrMenuApi {
  QrMenuApi(this._api);

  final ApiService _api;

  static const String _base = AppConfig.qrApiBasePath;

  Future<TableInfo> getTable(String token) => _api.get<TableInfo>(
    '$_base/tables/${Uri.encodeComponent(token)}',
    fromJson: (data) => TableInfo.fromJson(data as Map<String, dynamic>),
  );

  /// With [tableToken] the request names the table (and so the branch) the
  /// menu is for, the same way [getProducts] does; without it the server
  /// answers for no particular table.
  Future<List<Category>> getCategories({String? tableToken}) =>
      _api.get<List<Category>>(
    '$_base/categories',
    queryParameters: <String, dynamic>{
      if (tableToken != null && tableToken.isNotEmpty) 'tableToken': tableToken,
    },
    fromJson: (data) => (data as List<dynamic>)
        .map((dynamic e) => Category.fromJson(e as Map<String, dynamic>))
        .toList(),
  );

  /// The menu, one page at a time when [page]/[size] are given (the whole
  /// menu when both are omitted), optionally narrowed by [query] (English/
  /// Khmer name or description) and/or [categoryId]; sorted by name. A page
  /// shorter than [size] is the last one — the endpoint answers with a
  /// plain list, no total.
  Future<List<Product>> getProducts({
    int? page,
    int? size,
    String? query,
    int? categoryId,
    String? tableToken,
  }) => _api.get<List<Product>>(
    '$_base/products',
    queryParameters: <String, dynamic>{
      'page': ?page,
      'size': ?size,
      if (query != null && query.isNotEmpty) 'q': query,
      'categoryId': ?categoryId,
      // With the table's token the server answers with the availability of the TABLE'S store, not of every store together.
      if (tableToken != null && tableToken.isNotEmpty) 'tableToken': tableToken,
    },
    fromJson: (data) => (data as List<dynamic>)
        .map((dynamic e) => Product.fromJson(e as Map<String, dynamic>))
        .toList(),
  );

  Future<OrderConfirmation> submitOrder({
    required String tableToken,
    required String roundId,
    required List<Map<String, dynamic>> items,
  }) => _api.post<OrderConfirmation>(
    '$_base/orders',
    data: <String, dynamic>{
      'tableToken': tableToken,
      'roundId': roundId,
      'items': items,
    },
    fromJson: (data) =>
        OrderConfirmation.fromJson(data as Map<String, dynamic>),
  );

  Future<OrderStatusInfo> getOrderStatus({
    required int saleId,
    required String token,
  }) => _api.get<OrderStatusInfo>(
    '$_base/orders/$saleId',
    queryParameters: <String, dynamic>{'token': token},
    fromJson: (data) => OrderStatusInfo.fromJson(data as Map<String, dynamic>),
  );
}
