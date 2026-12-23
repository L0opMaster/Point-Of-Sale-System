import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:frontend_flutter_displayscreen_kitchen/main.dart';

/// End-to-end test against a REAL running backend (backend-spring-boot on
/// http://localhost:8081) and its REAL `/ws/qr-orders` WebSocket feed — no
/// mocks. This drives the actual app: logs in through the real
/// `LoginScreen`, then, exactly like a real POS accepting a real
/// customer-submitted order, calls the backend's public QR-order endpoint
/// and `POST /api/pos/sales/{id}/accept` directly, and asserts the
/// resulting `KITCHEN_TICKET_CREATED` broadcast shows up in the app's
/// WAITING column with the right table, order number, items, quantities,
/// and modifiers.
///
/// It then: (0) confirms the backend rejects finishing the ticket while
/// it's still WAITING (the "prevent finishing a non-COOKING ticket" guard);
/// (1) taps "Start Cooking" and asserts the ticket moves WAITING -> COOKING
/// in this app's own UI; (2) taps "Finish" and asserts it moves COOKING ->
/// FINISHED. Throughout, a second, independent `/ws/qr-orders` connection —
/// standing in for a connected POS terminal, since that's the exact same
/// multi-listener feed POS already uses — is asserted to receive both
/// resulting `KITCHEN_STATUS_CHANGED` broadcasts, and the backend's own
/// `GET /api/pos/sales/{id}/kitchen-ticket` (the endpoint any POS/Waiter
/// app can already call, see `SaleController`) is asserted to reflect each
/// new status.
///
/// Requires the backend to be running locally with the seeded dev data
/// (see backend-spring-boot's V2__seed.sql) before this test is run.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'a POS-accepted order appears in the WAITING column via /ws/qr-orders',
    (final tester) async {
      await tester.pumpWidget(const ProviderScope(child: KitchenDisplayApp()));
      await _pumpUntilFound(tester, find.text('Kitchen Display'));

      // This runs against the real (unmocked) SharedPreferences on a real
      // Linux desktop app data directory, so a session cached by an earlier
      // run of this same test survives to this run — log out first for a
      // deterministic starting point if that happened.
      if (find.byIcon(Icons.logout).evaluate().isNotEmpty) {
        await tester.tap(find.byIcon(Icons.logout));
        await _pumpUntilFound(tester, find.byType(TextFormField));
      }

      // Log in as the seeded CASHIER account (Password123! — see
      // backend-spring-boot's V2__seed.sql).
      final textFields = find.byType(TextFormField);
      await tester.enterText(textFields.at(0), 'cashier@kaknnea.local');
      await tester.enterText(textFields.at(1), 'Password123!');
      await tester.tap(find.text('LOG IN'));
      await _pumpUntilFound(tester, find.textContaining('Waiting'));

      // Confirm the WAITING column starts empty for this session (there is
      // no bulk "list current tickets" endpoint — this app only shows
      // tickets that arrive while connected, see kitchen_tickets_provider.dart).
      expect(find.text('No tickets'), findsWidgets);

      // Simulate a real POS accepting a real customer order: submit a QR
      // order (the same public endpoint a customer's phone calls), then
      // accept it (the same endpoint the POS app's "Accept" button calls) —
      // both against the live backend, independent of this app's own
      // session/token.
      final api = Dio(BaseOptions(baseUrl: 'http://localhost:8081'));
      final login = await api.post<Map<String, dynamic>>(
        '/api/auth/login',
        data: {'email': 'cashier@kaknnea.local', 'password': 'Password123!'},
      );
      final token = login.data!['token'] as String;

      // Pick a table that's actually free right now rather than a
      // hardcoded one — a re-run of this test (or the previous task's own
      // integration test) against the same dev database can leave earlier
      // tables with an already-ACCEPTED held sale, and submitting more
      // items to that same sale would not be re-SUBMITTED for review, so
      // the accept() call below would then correctly fail with 400.
      final tablesResponse = await api.get<Map<String, dynamic>>(
        '/api/tables',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final availableTable = (tablesResponse.data!['content'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .firstWhere((final t) =>
              t['status'] == 'AVAILABLE' && t['qrToken'] != null);
      final tableNumber = availableTable['tableNumber'] as String;
      final tableToken = availableTable['qrToken'] as String;

      final roundId = 'integration-test-${DateTime.now().millisecondsSinceEpoch}';
      final submitted = await api.post<Map<String, dynamic>>(
        '/api/public/qr/orders',
        data: {
          'tableToken': tableToken,
          'roundId': roundId,
          'items': [
            {
              'productId': 1,
              'quantity': 3,
              'note': 'Integration test order',
              'modifierSelections': [
                {'groupId': 3, 'optionId': 11}, // Ice Level: Less Ice
              ],
            },
          ],
        },
      );
      final saleId = submitted.data!['saleId'] as int;
      final saleNumber = submitted.data!['saleNumber'] as String;

      await api.post<void>(
        '/api/pos/sales/$saleId/accept',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );

      // The app should receive KITCHEN_TICKET_CREATED over its already-open
      // /ws/qr-orders connection, fetch the full ticket, and render it.
      await _pumpUntilFound(tester, find.text('Table $tableNumber'));
      expect(find.text('#$saleNumber'), findsOneWidget);
      expect(find.text('Iced Coffee'), findsOneWidget);
      expect(find.text('3x'), findsOneWidget);
      expect(find.text('Ice Level: Less Ice'), findsOneWidget);
      expect(find.text('Note: Integration test order'), findsOneWidget);
      expect(find.textContaining('Waiting (1)'), findsOneWidget);
      expect(find.textContaining('Cooking (0)'), findsOneWidget);
      expect(find.textContaining('Finished (0)'), findsOneWidget);

      final kitchenTicketId =
          (await _fetchKitchenTicket(api, token, saleId))['id'] as int;

      // Guard: the backend must reject finishing a ticket that is not
      // COOKING (it's still WAITING at this point) — see
      // `KitchenTicketService#finish`'s `requireStatus(ticket, "COOKING",
      // "finish")` on the backend. This app also never renders a "Finish"
      // button outside the COOKING column, so this hits the same REST
      // endpoint the app would call, directly, to confirm the backend-side
      // guard independent of the UI not offering the button.
      await expectLater(
        api.post<void>(
          '/api/pos/kitchen-tickets/$kitchenTicketId/finish',
          options: Options(headers: {'Authorization': 'Bearer $token'}),
        ),
        throwsA(isA<DioException>().having(
          (final e) => e.response?.statusCode,
          'statusCode',
          400,
        )),
      );
      expect((await _fetchKitchenTicket(api, token, saleId))['status'],
          'WAITING');

      // A second, independent connection to the same /ws/qr-orders feed —
      // standing in for a connected POS terminal — to prove every status
      // change below is actually broadcast, not just applied locally by
      // this app.
      final ticketResp = await api.post<Map<String, dynamic>>(
        '/api/ws/ticket',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final wsTicket = ticketResp.data!['ticket'] as String;
      final posSocket = await WebSocket.connect(
        'ws://localhost:8081/ws/qr-orders?ticket=$wsTicket',
      );
      final posMessages = <Map<String, dynamic>>[];
      final posSubscription = posSocket.listen((final raw) {
        posMessages.add(jsonDecode(raw as String) as Map<String, dynamic>);
      });

      // --- WAITING -> COOKING ---
      await tester.tap(find.text('Start Cooking'));
      await _pumpUntilFound(tester, find.textContaining('Waiting (0)'));
      await _pumpUntilFound(tester, find.textContaining('Cooking (1)'));

      // Moved columns in this app's own UI: card details still present,
      // now under COOKING, with a "Finish" button instead of "Start Cooking".
      expect(find.text('Table $tableNumber'), findsOneWidget);
      expect(find.text('Start Cooking'), findsNothing);
      expect(find.text('Finish'), findsOneWidget);

      await _expectPosReceivedStatus(posMessages, saleId, 'COOKING');
      expect((await _fetchKitchenTicket(api, token, saleId))['status'],
          'COOKING');

      // --- COOKING -> FINISHED ---
      await tester.tap(find.text('Finish'));
      await _pumpUntilFound(tester, find.textContaining('Cooking (0)'));
      await _pumpUntilFound(tester, find.textContaining('Finished (1)'));

      // Moved columns again: card details still present, now under
      // FINISHED, with no further action.
      expect(find.text('Table $tableNumber'), findsOneWidget);
      expect(find.text('Finish'), findsNothing);

      await _expectPosReceivedStatus(posMessages, saleId, 'FINISHED');
      expect((await _fetchKitchenTicket(api, token, saleId))['status'],
          'FINISHED');

      await posSubscription.cancel();
      await posSocket.close();
    },
  );
}

/// GET /api/pos/sales/{id}/kitchen-ticket — the endpoint any POS/Waiter app
/// can already call to see current kitchen status (see `SaleController`).
Future<Map<String, dynamic>> _fetchKitchenTicket(
  final Dio api,
  final String token,
  final int saleId,
) async {
  final response = await api.get<Map<String, dynamic>>(
    '/api/pos/sales/$saleId/kitchen-ticket',
    options: Options(headers: {'Authorization': 'Bearer $token'}),
  );
  return response.data!;
}

Future<void> _expectPosReceivedStatus(
  final List<Map<String, dynamic>> posMessages,
  final int saleId,
  final String status,
) async {
  bool matches(final Map<String, dynamic> m) =>
      m['type'] == 'KITCHEN_STATUS_CHANGED' &&
      m['saleId'] == saleId &&
      m['status'] == status;

  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (!posMessages.any(matches) && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  expect(
    posMessages.any(matches),
    isTrue,
    reason: 'A connected POS terminal must receive the $status status '
        'change over /ws/qr-orders',
  );
}

Future<void> _pumpUntilFound(
  final WidgetTester tester,
  final Finder finder, {
  final Duration timeout = const Duration(seconds: 20),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (finder.evaluate().isEmpty) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for $finder');
    }
    await tester.pump(const Duration(milliseconds: 200));
  }
}
