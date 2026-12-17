import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/kitchen_ticket_status_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/qr_order_events_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/qr_order_events_client.dart';

/// INTEGRATION TEST (lives in integration_test/, so a plain `flutter test` does not run it; it needs the backend running).
///
/// End-to-end test against a REAL running backend (backend-spring-boot,
/// see API_BASE_URL below) — no mocks, no widget tree/device needed. Uses
/// Riverpod's `ProviderContainer` to drive the actual production provider
/// chain this feature added: `authProvider` (real login) ->
/// `qrOrderEventsProvider` (real `/ws/qr-orders` connection, same one the
/// app opens at startup) -> `kitchenTicketStatusProvider` (the new
/// per-sale status map this task adds).
///
/// The order/kitchen lifecycle itself (QR order -> POS accept ->
/// WAITING -> COOKING -> FINISHED) is already covered end-to-end by
/// `frontend_flutter_displayscreen_kitchen`'s own integration tests; what
/// this test proves is that POS's copy of that same status, sourced from
/// the same backend events, ends up correct in `kitchenTicketStatusProvider`
/// for a real customer order the app really accepted.
///
/// Run with the backend's actual address, e.g.:
///   flutter test integration_test/kitchen_ticket_status_live_test.dart \
///     --dart-define=API_BASE_URL=http://localhost:8081
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'kitchenTicketStatusProvider reflects WAITING -> COOKING -> FINISHED '
    'for a real accepted order',
    () async {
      SharedPreferences.setMockInitialValues({});

      // TestWidgetsFlutterBinding otherwise fakes every HTTP response as
      // 400 (a safety net against tests accidentally hitting the network)
      // — this test's whole point is a real network round-trip against a
      // real running backend, so that override is removed here.
      HttpOverrides.global = null;

      // qrOrderEventsProvider's notifier also plays a notification chime
      // on every event (unrelated to kitchen status — see
      // qr_order_events_provider.dart's _playChime) via the audioplayers
      // plugin, which has no platform implementation in this VM test
      // environment. Stub both channels it touches so that unrelated
      // feature doesn't fail this test with a MissingPluginException.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('xyz.luan/audioplayers.global'),
        (call) async => null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('xyz.luan/audioplayers'),
        (call) async => null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => '/tmp',
      );

      const baseUrl = String.fromEnvironment(
        'API_BASE_URL',
        defaultValue: 'http://localhost:8081',
      );
      final api = Dio(BaseOptions(baseUrl: baseUrl));

      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Real login through the real production path — stores the token
      // via AuthService exactly like the login screen does, which is what
      // qrOrderEventsProvider reads to open its WebSocket connection.
      await container
          .read(authProvider.notifier)
          .login('cashier@kaknnea.local', 'Password123!');
      expect(container.read(isAuthenticatedProvider), isTrue);

      // Reading qrOrderEventsProvider for the first time runs its
      // `ref.listen(isAuthenticatedProvider, ..., fireImmediately: true)`
      // setup, which — since isAuthenticatedProvider is already true —
      // calls `notifier.connect()` right away (see
      // qr_order_events_provider.dart).
      container.read(qrOrderEventsProvider);
      await _waitUntil(
        () =>
            container.read(qrOrderEventsProvider) ==
            QrOrderEventsConnectionState.connected,
        reason: 'qrOrderEventsProvider should connect to /ws/qr-orders',
      );

      // Instantiates KitchenTicketStatusNotifier, which subscribes to that
      // same connection's event stream.
      container.read(kitchenTicketStatusProvider);

      // Submit a real QR customer order, then accept it as POS — both
      // against the live backend, independent of the container's own
      // token (a second, throwaway login for these two calls only).
      final login = await api.post<Map<String, dynamic>>(
        '/api/auth/login',
        data: {'email': 'cashier@kaknnea.local', 'password': 'Password123!'},
      );
      final token = login.data!['token'] as String;

      final tablesResponse = await api.get<Map<String, dynamic>>(
        '/api/tables',
        queryParameters: {'size': 100},
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final tables =
          (tablesResponse.data!['content'] as List<dynamic>).cast<Map<String, dynamic>>();
      final availableTables =
          tables.where((final t) => t['status'] == 'AVAILABLE').toList();
      var withToken =
          availableTables.where((final t) => t['qrToken'] != null).toList();
      if (withToken.isEmpty) {
        // Repeated runs of this test (and the Kitchen Display's own
        // integration tests, against the same dev DB) eventually occupy
        // every table that already had a QR token — mint one on an
        // AVAILABLE table rather than failing. Requires PERM_DINING_TABLES_QR,
        // which CASHIER doesn't have, hence a separate owner login here.
        final ownerLogin = await api.post<Map<String, dynamic>>(
          '/api/auth/login',
          data: {'email': 'owner@kaknnea.local', 'password': 'Password123!'},
        );
        final ownerToken = ownerLogin.data!['token'] as String;
        final target = availableTables.first;
        final qrTokenResponse = await api.post<Map<String, dynamic>>(
          '/api/tables/${target['id']}/qr-token',
          options: Options(headers: {'Authorization': 'Bearer $ownerToken'}),
        );
        target['qrToken'] = qrTokenResponse.data!['qrToken'];
        withToken = [target];
      }
      final tableToken = withToken.first['qrToken'] as String;

      final roundId =
          'pos-provider-test-${DateTime.now().millisecondsSinceEpoch}';
      final submitted = await api.post<Map<String, dynamic>>(
        '/api/public/qr/orders',
        data: {
          'tableToken': tableToken,
          'roundId': roundId,
          'items': [
            {'productId': 1, 'quantity': 1},
          ],
        },
      );
      final saleId = submitted.data!['saleId'] as int;

      await api.post<void>(
        '/api/pos/sales/$saleId/accept',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );

      await _waitUntil(
        () => container.read(kitchenTicketStatusProvider)[saleId] ==
            'WAITING',
        reason: 'kitchenTicketStatusProvider should show WAITING after '
            'POS accepts the order',
      );

      final kitchenTicketId = (await api.get<Map<String, dynamic>>(
        '/api/pos/sales/$saleId/kitchen-ticket',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      ))
          .data!['id'] as int;

      await api.post<void>(
        '/api/pos/kitchen-tickets/$kitchenTicketId/start-cooking',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      await _waitUntil(
        () => container.read(kitchenTicketStatusProvider)[saleId] ==
            'COOKING',
        reason: 'kitchenTicketStatusProvider should show COOKING after the '
            'Kitchen Display starts cooking',
      );

      await api.post<void>(
        '/api/pos/kitchen-tickets/$kitchenTicketId/finish',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      await _waitUntil(
        () => container.read(kitchenTicketStatusProvider)[saleId] ==
            'FINISHED',
        reason: 'kitchenTicketStatusProvider should show FINISHED after '
            'the Kitchen Display finishes the ticket',
      );
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );
}

Future<void> _waitUntil(
  final bool Function() condition, {
  required final String reason,
  final Duration timeout = const Duration(seconds: 15),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting: $reason');
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
}
