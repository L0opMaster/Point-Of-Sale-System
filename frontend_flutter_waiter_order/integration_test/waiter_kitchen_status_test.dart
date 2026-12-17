import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:frontend_flutter_waiter_order/features/waiter/screens/order_status_screen.dart';
import 'package:frontend_flutter_waiter_order/main.dart';

/// End-to-end test against a REAL running backend (backend-spring-boot on
/// http://localhost:8081) and its REAL `/ws/qr-orders` WebSocket feed — no
/// mocks. Drives the real app through submission (same as
/// `waiter_order_flow_test.dart`), landing on `OrderStatusScreen`, then
/// drives the rest of the order's real lifecycle directly against the
/// backend — exactly like a real POS accepting it and a real Kitchen
/// Display app moving it along — and asserts this screen updates itself
/// live at each step, with no action from the waiter and no
/// waiter-app-specific status of its own (it only ever displays the
/// backend's own KitchenTicket status string, localized for display —
/// see `order_ticket_list_screen.dart`'s `_statusLabel`/this screen's own
/// copy).
///
/// Also covers the final waiter-side delivery step this task adds:
/// Kitchen FINISHED -> waiter sees "Ready" and a "Customer Received"
/// button -> pressing it calls `POST /api/pos/kitchen-tickets/{id}/
/// customer-received` -> the screen updates to "Delivered" via the same
/// live broadcast, never a locally-invented status -> POS (any
/// PERM_POS_SALE caller) can read the same CUSTOMER_RECEIVED status back
/// -> a second attempt is rejected (already CUSTOMER_RECEIVED, not
/// FINISHED).
///
/// Requires the backend to be running locally with the seeded dev data
/// (see backend-spring-boot's V2__seed.sql) before this test is run.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Waiter sees WAITING -> COOKING -> FINISHED -> CUSTOMER_RECEIVED live',
    (final tester) async {
      final api = Dio(BaseOptions(baseUrl: 'http://localhost:8081'));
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
      final targetTable =
          (tablesResponse.data!['content'] as List<dynamic>).first
              as Map<String, dynamic>;
      final tableNumber = targetTable['tableNumber'] as String;
      final displayName = targetTable['displayName'] as String?;
      final tableLabel =
          (displayName != null && displayName.isNotEmpty) ? displayName : tableNumber;

      await tester.pumpWidget(
        const ProviderScope(child: WaiterOrderApp()),
      );
      await _pumpUntilFound(
        tester,
        find.byWidgetPredicate(
          (final w) =>
              w is TextFormField || (w is Text && w.data == 'Create New Order'),
        ),
      );
      if (find.text('Create New Order').evaluate().isNotEmpty) {
        await tester.tap(find.byIcon(Icons.logout));
        await _pumpUntilFound(tester, find.byType(TextFormField));
      }

      await tester.enterText(
        find.byType(TextFormField).at(0),
        'cashier@kaknnea.local',
      );
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'Password123!',
      );
      await tester.tap(find.text('LOG IN'));
      await _pumpUntilFound(tester, find.text('Create New Order'));

      await tester.tap(find.text('Create New Order'));
      await _pumpUntilFound(tester, find.text(tableLabel));
      await tester.tap(find.text(tableLabel));
      await _pumpUntilFound(tester, find.text('Iced Coffee'));

      // No modifier interaction this time — just add directly and confirm
      // the cart, to keep the focus on the status flow.
      await tester.tap(find.text('Iced Coffee'));
      await _pumpUntilFound(tester, find.text('Add to Cart'));
      await tester.tap(find.text('Add to Cart'));
      await _pumpUntilFound(tester, find.textContaining('View Cart (1)'));

      await tester.tap(find.textContaining('View Cart (1)'));
      await _pumpUntilFound(tester, find.text('Submit Order'));
      await tester.tap(find.text('Submit Order'));
      await _pumpUntilFound(tester, find.text('Order Submitted'));
      await tester.tap(find.text('OK'));

      await _pumpUntilFound(
        tester,
        find.textContaining('waiting for staff to accept'),
      );

      final orderStatusScreen =
          tester.widget<OrderStatusScreen>(find.byType(OrderStatusScreen));
      final saleId = orderStatusScreen.result.saleId;
      final saleNumber = orderStatusScreen.result.saleNumber;
      expect(find.textContaining(saleNumber), findsOneWidget);

      // --- POS accepts: kitchen ticket created, status WAITING ---
      await api.post<void>(
        '/api/pos/sales/$saleId/accept',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      await _pumpUntilFound(
        tester,
        find.descendant(
          of: find.byType(OrderStatusScreen),
          matching: find.text('Waiting'),
        ),
      );

      final kitchenTicketId = (await api.get<Map<String, dynamic>>(
        '/api/pos/sales/$saleId/kitchen-ticket',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      ))
          .data!['id'] as int;

      // --- Kitchen starts cooking ---
      await api.post<void>(
        '/api/pos/kitchen-tickets/$kitchenTicketId/start-cooking',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      await _pumpUntilFound(
        tester,
        find.descendant(
          of: find.byType(OrderStatusScreen),
          matching: find.text('Cooking'),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(OrderStatusScreen),
          matching: find.text('Waiting'),
        ),
        findsNothing,
      );

      // --- Kitchen finishes: waiter now sees it as ready to deliver ---
      await api.post<void>(
        '/api/pos/kitchen-tickets/$kitchenTicketId/finish',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      await _pumpUntilFound(
        tester,
        find.descendant(
          of: find.byType(OrderStatusScreen),
          matching: find.text('Ready'),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(OrderStatusScreen),
          matching: find.text('Cooking'),
        ),
        findsNothing,
      );

      // --- Waiter delivers the food: presses "Customer Received" ---
      await _pumpUntilFound(tester, find.text('Customer Received'));
      await tester.tap(find.text('Customer Received'));
      await _pumpUntilFound(
        tester,
        find.descendant(
          of: find.byType(OrderStatusScreen),
          matching: find.text('Delivered'),
        ),
      );

      // Backend record: the kitchen ticket itself now reflects
      // CUSTOMER_RECEIVED, and POS (any PERM_POS_SALE caller) can see it —
      // no separate "waiter view" of this status exists.
      final finalTicket = (await api.get<Map<String, dynamic>>(
        '/api/pos/kitchen-tickets/$kitchenTicketId',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      ))
          .data!;
      expect(finalTicket['status'], 'CUSTOMER_RECEIVED');
      expect(finalTicket['customerReceivedAt'], isNotNull);

      // --- Guard: marking it received again must be rejected (already CUSTOMER_RECEIVED, not FINISHED) ---
      try {
        await api.post<void>(
          '/api/pos/kitchen-tickets/$kitchenTicketId/customer-received',
          options: Options(headers: {'Authorization': 'Bearer $token'}),
        );
        fail('Marking an already-CUSTOMER_RECEIVED ticket again must be rejected');
      } on DioException catch (e) {
        expect(e.response?.statusCode, 400);
      }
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
