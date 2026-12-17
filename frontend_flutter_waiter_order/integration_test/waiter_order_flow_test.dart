import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:frontend_flutter_waiter_order/features/waiter/screens/cart_screen.dart';
import 'package:frontend_flutter_waiter_order/main.dart';

/// End-to-end test against a REAL running backend (backend-spring-boot on
/// http://localhost:8081) and its REAL `/ws/qr-orders` WebSocket feed — no
/// mocks. Drives the actual app through the full flow this task adds:
/// login -> table selection -> product selection (including a modifier) ->
/// cart -> submit.
///
/// Alongside, a second, independent WebSocket connection to
/// `/ws/qr-orders` — standing in for a connected POS terminal, the exact
/// feed `order_notifications_provider.dart` in the POS app already
/// listens to — asserts it receives the resulting `NEW_ORDER` broadcast
/// with `orderSource: "WAITER"`. Finally, a direct backend check confirms
/// the order is `acceptanceStatus: "SUBMITTED"` (never auto-accepted —
/// this app has no accept/reject code path at all).
///
/// Requires the backend to be running locally with the seeded dev data
/// (see backend-spring-boot's V2__seed.sql) before this test is run.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Waiter submits an order and POS receives it via NEW_ORDER',
    (final tester) async {
      final api = Dio(BaseOptions(baseUrl: 'http://localhost:8081'));
      final login = await api.post<Map<String, dynamic>>(
        '/api/auth/login',
        data: {'email': 'cashier@kaknnea.local', 'password': 'Password123!'},
      );
      final token = login.data!['token'] as String;

      // A second, independent connection standing in for a connected POS
      // terminal on the same feed — opened before the app submits
      // anything, so it's guaranteed to observe the broadcast.
      final posSocket = await WebSocket.connect(
        'ws://localhost:8081/ws/qr-orders?token=$token',
      );
      final posMessages = <Map<String, dynamic>>[];
      final posSubscription = posSocket.listen((final raw) {
        posMessages.add(jsonDecode(raw as String) as Map<String, dynamic>);
      });

      // Pick a real table up front so the test can assert on a known
      // label/number rather than guessing which grid tile to tap.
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
      // Either the login form or (if a session survived from an earlier
      // run of this same test — this runs against the real, unmocked
      // SharedPreferences on a real Linux desktop app data directory) the
      // home screen.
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

      // Iced Coffee has an (optional) "Ice Level" modifier group, so
      // tapping it opens the modifier sheet rather than adding directly —
      // exercises the modifier-selection path, not just the bare-product
      // one.
      await tester.tap(find.text('Iced Coffee'));
      await _pumpUntilFound(tester, find.text('Add to Cart'));
      await tester.tap(find.text('No Ice'));
      await tester.pump();
      await tester.tap(find.text('Add to Cart'));
      await _pumpUntilFound(tester, find.textContaining('View Cart (1)'));

      await tester.tap(find.textContaining('View Cart (1)'));
      await _pumpUntilFound(tester, find.text('Submit Order'));
      // Navigator keeps the previous route (Product Selection) mounted
      // underneath, so its "Iced Coffee" ListTile is still in the tree —
      // scope these assertions to the Cart screen specifically.
      final cartScreen = find.byType(CartScreen);
      expect(
        find.descendant(of: cartScreen, matching: find.text('Iced Coffee')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: cartScreen,
          matching: find.text('Ice Level: No Ice'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Submit Order'));
      await _pumpUntilFound(tester, find.text('Order Submitted'));
      final confirmationText = tester
          .widget<Text>(find.textContaining('sent to the kitchen for review'))
          .data!;
      final saleNumberMatch =
          RegExp(r'Order (\S+) sent').firstMatch(confirmationText);
      expect(saleNumberMatch, isNotNull);
      final saleNumber = saleNumberMatch!.group(1)!;

      await tester.tap(find.text('OK'));
      // Hands off to OrderStatusScreen (see cart_screen.dart) rather than
      // going back to Table Selection — that screen's own test,
      // waiter_kitchen_status_test.dart, covers what's shown there.
      await _pumpUntilFound(
        tester,
        find.textContaining('waiting for staff to accept'),
      );

      // The independent "POS" connection received NEW_ORDER for this
      // exact order, correctly labeled orderSource WAITER.
      bool matches(final Map<String, dynamic> m) =>
          m['type'] == 'NEW_ORDER' &&
          m['saleNumber'] == saleNumber &&
          m['orderSource'] == 'WAITER' &&
          m['tableNumber'] == tableNumber;
      final deadline = DateTime.now().add(const Duration(seconds: 10));
      while (!posMessages.any(matches) && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      expect(
        posMessages.any(matches),
        isTrue,
        reason: 'A connected POS terminal must receive NEW_ORDER for this '
            'waiter-submitted order',
      );
      await posSubscription.cancel();
      await posSocket.close();

      // Backend record: SUBMITTED, never auto-accepted — this app has no
      // accept/reject code at all, so this also confirms nothing else
      // accepted it out from under the test.
      final sales = await api.get<List<dynamic>>(
        '/api/pos/sales',
        queryParameters: {'query': saleNumber},
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final sale = sales.data!.cast<Map<String, dynamic>>().firstWhere(
            (final s) => s['invoiceNumber'] == saleNumber,
          );
      expect(sale['orderSource'], 'WAITER');
      expect(sale['acceptanceStatus'], 'SUBMITTED');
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
