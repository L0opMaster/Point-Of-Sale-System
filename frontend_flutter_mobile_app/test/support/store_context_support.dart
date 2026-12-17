import '../fixtures/role_permissions.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend_flutter_mobile_app/core/models/auth_models.dart';
import 'package:frontend_flutter_mobile_app/core/models/permitted_store.dart';
import 'package:frontend_flutter_mobile_app/core/providers/auth_provider.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:frontend_flutter_mobile_app/core/services/store_context_service.dart';

const User testUser = User(
  id: 7,
  email: 'mobile@kaknnea.test',
  fullName: 'Mobile User',
  roles: <String>['ROLE_CASHIER'],
  permissions: kCashierPermissions,
);

const User otherUser = User(
  id: 8,
  email: 'other@kaknnea.test',
  fullName: 'Other User',
  roles: <String>['ROLE_CASHIER'],
);

const PermittedStore storeA = PermittedStore(
  id: 5,
  name: 'Store A',
  address: 'Street A',
);
const PermittedStore storeB = PermittedStore(id: 9, name: 'Store B');

/// Signs [user] in for a test that builds screens/providers without the real auth flow.
Override signedInAs(User? user) => currentUserProvider.overrideWithValue(user);

/// Answers GET /api/users/me/stores from memory and counts how often it was asked.
class FakeStoreContextService implements StoreContextService {
  FakeStoreContextService(this.stores);

  List<PermittedStore> stores;

  /// Thrown instead of answering, when set.
  Object? error;

  /// Held until completed, when set (to test the loading state and concurrent callers).
  Completer<void>? gate;
  int calls = 0;

  @override
  Future<List<PermittedStore>> fetchMyStores() async {
    calls++;
    if (gate != null) await gate!.future;
    final e = error;
    if (e != null) throw e;
    return List.of(stores);
  }
}

Override storesAre(FakeStoreContextService service) =>
    storeContextServiceProvider.overrideWithValue(service);

/// One recorded HTTP call.
class Call {
  Call(this.method, this.path, this.query, this.body);

  final String method;
  final String path;
  final Map<String, dynamic> query;
  final Object? body;

  @override
  String toString() => '$method $path $query ${body ?? ''}';
}

/// An HTTP adapter that records every call (method, path, query, JSON body) and answers through [respond]:
/// return `(status, json)`. Unlike FakeBackend it can answer 400/403/401, which the store tests need.
class ScriptedBackend implements HttpClientAdapter {
  ScriptedBackend(this.respond);

  final (int, Object?) Function(Call call) respond;
  final List<Call> calls = [];

  void install() => apiService.useHttpAdapter(this);

  Iterable<Call> where(String method, String path) =>
      calls.where((c) => c.method == method && c.path == path);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final call = Call(
      options.method,
      options.path,
      Map.of(options.queryParameters),
      options.data,
    );
    calls.add(call);
    final (status, body) = respond(call);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
