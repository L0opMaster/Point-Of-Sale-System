import 'dart:convert';
import 'dart:typed_data';

import 'package:admin_panel_flutter_web/core/auth/auth_service.dart';
import 'package:admin_panel_flutter_web/core/auth/session_store.dart';
import 'package:dio/dio.dart';

/// Records every request as it would leave the browser and answers from [routes] (status 200 with the body, or a [FakeReply]): a
/// `'POST /api/users'` key answers that method only, a bare `'/api/users'` key every method. An unknown path answers 404.
class FakeBackend implements HttpClientAdapter {
  FakeBackend(this.routes);

  final Map<String, Object> routes;
  final List<RequestOptions> requests = [];

  /// The requests made to [path], in order.
  List<RequestOptions> to(final String path) => requests.where((r) => r.path == path).toList();

  @override
  Future<ResponseBody> fetch(final RequestOptions options, final Stream<Uint8List>? requestStream, final Future<void>? cancelFuture) async {
    requests.add(options);
    final Object? route = routes['${options.method} ${options.path}'] ?? routes[options.path];
    final FakeReply reply = route is FakeReply ? route : (route == null ? const FakeReply(404, {'message': 'not found'}) : FakeReply(200, route));
    return ResponseBody.fromString(jsonEncode(reply.body), reply.status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({final bool force = false}) {}
}

class FakeReply {
  const FakeReply(this.status, this.body);

  final int status;
  final Object body;
}

/// A token whose `exp` is far in the future, and one that expired in 1970 (pos_core_commons isJwtExpired).
const String validToken = 'x.eyJleHAiOjk5OTk5OTk5OTk5fQ.y';
const String expiredToken = 'x.eyJleHAiOjF9.y';

const List<String> ownerPermissions = [
  'REPORTS_SALES_VIEW', 'SHIFTS_HISTORY_VIEW', 'SHIFTS_VARIANCE_APPROVE', 'DINING_TICKETS_VIEW', 'REPORTS_INVENTORY_VIEW', //
  'FINANCE_EXPENSES_VIEW', 'FINANCE_INCOME_VIEW', 'INV_SUMMARY_VIEW', 'USERS_VIEW', 'SETTINGS_STORE_VIEW',
];

Map<String, dynamic> userJson({List<String> permissions = ownerPermissions, bool allStoresAccess = true, List<String> roles = const ['OWNER']}) => {
      'id': 1,
      'email': 'owner@k',
      'fullName': 'Owner',
      'roles': roles,
      'permissions': permissions,
      'allStoresAccess': allStoresAccess,
    };

/// The answers of a working backend for the Dashboard's reads.
Map<String, Object> backendRoutes({List<String> permissions = ownerPermissions, bool allStoresAccess = true, List<String> roles = const ['OWNER']}) => {
      '/api/auth/login': {'token': validToken, 'user': userJson(permissions: permissions, roles: roles)..remove('allStoresAccess')},
      '/api/auth/me': userJson(permissions: permissions, allStoresAccess: allStoresAccess, roles: roles),
      '/api/users/me/stores': [
        {'id': 1, 'name': 'Central'},
        {'id': 2, 'name': 'Riverside'},
      ],
      '/api/settings/general': {'currency': 'USD'},
      '/api/reports/sales-summary': {
        'totals': {'totalSales': 1234.5, 'orders': 7},
      },
      '/api/shifts': [
        {'status': 'OPEN'},
        {'status': 'CLOSED'},
        {'status': 'open'},
      ],
      '/api/shifts/pending-approval': [{}],
      '/api/pos/held-tickets': [{}, {}, {}],
      '/api/reports/purchase-summary': {
        'totals': {'receivedValue': 500, 'purchaseOrders': 3},
      },
      '/api/expenses': [
        {'amount': 100, 'status': 'APPROVED'},
        {'amount': 50, 'status': 'DRAFT'},
      ],
      '/api/other-incomes': [
        {'amount': 20},
      ],
    };

AuthService authWith(final FakeBackend backend, [final SessionStore? store]) =>
    AuthService(dio: Dio(BaseOptions(baseUrl: 'http://api.test'))..httpClientAdapter = backend, store: store ?? MemorySessionStore());
