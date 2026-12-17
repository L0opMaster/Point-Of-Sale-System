import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:frontend_flutter_pos/features/pos/widgets/held_tickets_dialog.dart';
import 'package:frontend_flutter_pos/main.dart' as app;

/// End-to-end test against a REAL running backend (backend-spring-boot on
/// http://localhost:8081) — no mocks. Drives the actual POS app: logs in,
/// opens Held Tickets. Meanwhile, exactly like a real flow, calls the
/// backend directly to: submit a QR customer order, accept it as POS,
/// then move the resulting kitchen ticket WAITING -> COOKING -> FINISHED
/// (the same status API calls the Kitchen Display app makes — already
/// covered end-to-end by its own integration test; the new thing this test
/// covers is that the POS app's own Held Tickets UI reflects each status
/// live, sourced from the backend's kitchen-ticket status, with no
/// POS-only status of its own).
///
/// Requires the backend to be running locally with the seeded dev data
/// (see backend-spring-boot's V2__seed.sql) before this test is run.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'POS shows WAITING -> COOKING -> FINISHED for a QR order it accepted',
    (final tester) async {
      app.main();
      await _pumpUntilFound(tester, find.byType(TextFormField));

      final textFields = find.byType(TextFormField);
      await tester.enterText(textFields.at(0), 'cashier@kaknnea.local');
      await tester.enterText(textFields.at(1), 'Password123!');
      await tester.tap(find.text('LOGIN'));
      await _pumpUntilFound(tester, find.text('Open Held Tickets'));

      // Open Held Tickets — the cart is empty right after login, so this
      // button (see cart_items_list.dart) is visible.
      await tester.tap(find.text('Open Held Tickets'));
      await _pumpUntilFound(tester, find.byType(HeldTicketsDialog));

      // Everything below is against the live backend directly, independent
      // of this app's own session/token — a real QR customer order, then a
      // real POS acceptance of it.
      final api = Dio(BaseOptions(baseUrl: 'http://localhost:8081'));
      final login = await api.post<Map<String, dynamic>>(
        '/api/auth/login',
        data: {'email': 'cashier@kaknnea.local', 'password': 'Password123!'},
      );
      final token = login.data!['token'] as String;

      final tablesResponse = await api.get<Map<String, dynamic>>(
        '/api/tables',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final availableTable = (tablesResponse.data!['content'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .firstWhere((final t) =>
              t['status'] == 'AVAILABLE' && t['qrToken'] != null);
      final tableToken = availableTable['qrToken'] as String;

      final roundId =
          'pos-visibility-test-${DateTime.now().millisecondsSinceEpoch}';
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

      // --- POS accept (SaleService.acceptOrder calls this exact endpoint) ---
      await api.post<void>(
        '/api/pos/sales/$saleId/accept',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );

      // Narrow the Held Tickets list to just this new ticket — the dev DB
      // can already contain other held tickets (including ones with their
      // own kitchen-status chip, left over from earlier kitchen-status
      // integration tests) — so asserting on a specific status text
      // unscoped could match the wrong card.
      final dialogSearchField = find.descendant(
        of: find.byType(HeldTicketsDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(dialogSearchField, saleId.toString());
      await tester.pump();

      final chipInDialog = find.descendant(
        of: find.byType(HeldTicketsDialog),
        matching: find.text('WAITING'),
      );

      // The backend creates the kitchen ticket as part of accept() and
      // broadcasts KITCHEN_TICKET_CREATED over /ws/qr-orders, which this
      // POS session is already connected to (qr_order_events_provider.dart
      // connects once authenticated) — kitchen_ticket_status_provider.dart
      // picks it up and Held Tickets re-renders with a WAITING chip, with
      // no manual refresh from this test.
      await _pumpUntilFound(tester, chipInDialog);

      final kitchenTicketId = (await api.get<Map<String, dynamic>>(
        '/api/pos/sales/$saleId/kitchen-ticket',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      ))
          .data!['id'] as int;

      // --- Kitchen: WAITING -> COOKING ---
      await api.post<void>(
        '/api/pos/kitchen-tickets/$kitchenTicketId/start-cooking',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      await _pumpUntilFound(
        tester,
        find.descendant(
          of: find.byType(HeldTicketsDialog),
          matching: find.text('COOKING'),
        ),
      );

      // --- Kitchen: COOKING -> FINISHED ---
      await api.post<void>(
        '/api/pos/kitchen-tickets/$kitchenTicketId/finish',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      await _pumpUntilFound(
        tester,
        find.descendant(
          of: find.byType(HeldTicketsDialog),
          matching: find.text('FINISHED'),
        ),
      );
    },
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
