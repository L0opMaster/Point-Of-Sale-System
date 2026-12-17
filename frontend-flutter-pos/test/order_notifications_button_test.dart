import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/pos/models/qr_order_event.dart';
import 'package:frontend_flutter_pos/features/pos/providers/order_notifications_provider.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/order_notifications_button.dart';

import 'test_l10n_helper.dart';

QrOrderEvent _event({
  int saleId = 2048,
  String saleNumber = 'TKT-2026-02048',
  String tableNumber = 'T07',
  String? orderSource = 'CUSTOMER',
  int itemCount = 3,
  double grandTotal = 18000,
  String currency = 'KHR',
}) => QrOrderEvent.fromJson({
      'type': 'NEW_ORDER',
      'saleId': saleId,
      'saleNumber': saleNumber,
      'tableId': 7,
      'tableNumber': tableNumber,
      'orderSource': orderSource,
      'itemCount': itemCount,
      'deltaItemCount': itemCount,
      'grandTotal': grandTotal,
      'currency': currency,
      'timestamp': DateTime.now().toUtc().toIso8601String(),
    });

/// Test double for [OrderNotificationsNotifier] — starts from whatever
/// [initial] state the test wants, with no real WebSocket subscription
/// (see [OrderNotificationsNotifier]'s `eventsOverride` seam).
class _SeededOrderNotificationsNotifier extends OrderNotificationsNotifier {
  _SeededOrderNotificationsNotifier(super.ref, OrderNotificationsState initial)
      : super(eventsOverride: const Stream.empty()) {
    state = initial;
  }
}

Future<void> _pump(WidgetTester tester, OrderNotificationsState initial) {
  return tester.pumpWidget(
    ProviderScope(
      overrides: [
        orderNotificationsProvider.overrideWith(
          (ref) => _SeededOrderNotificationsNotifier(ref, initial),
        ),
      ],
      child: MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: Scaffold(
          appBar: AppBar(actions: const [OrderNotificationsButton()]),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('no badge when there are no unread notifications',
      (tester) async {
    await _pump(tester, const OrderNotificationsState());
    expect(find.byType(Badge), findsNothing);
  });

  testWidgets('shows the unread count as a badge', (tester) async {
    await _pump(
      tester,
      OrderNotificationsState(notifications: [_event()], unreadCount: 3),
    );
    expect(find.byType(Badge), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('caps the badge label at 99+', (tester) async {
    await _pump(
      tester,
      OrderNotificationsState(notifications: [_event()], unreadCount: 150),
    );
    expect(find.text('99+'), findsOneWidget);
  });

  testWidgets('tapping the icon opens a list showing table/order/source/items/total',
      (tester) async {
    await _pump(
      tester,
      OrderNotificationsState(
        notifications: [
          _event(
            saleId: 2048,
            saleNumber: 'TKT-2026-02048',
            tableNumber: 'T07',
            orderSource: 'CUSTOMER',
            itemCount: 3,
            grandTotal: 18000,
            currency: 'KHR',
          ),
        ],
        unreadCount: 1,
      ),
    );

    await tester.tap(find.byKey(const Key('order_notifications_button')));
    await tester.pumpAndSettle();

    expect(find.textContaining('T07'), findsOneWidget);
    expect(find.textContaining('TKT-2026-02048'), findsOneWidget);
    expect(find.text('Customer'), findsOneWidget);
    expect(find.textContaining('3'), findsWidgets); // item count
    expect(find.textContaining('18,000'), findsOneWidget); // total
  });

  testWidgets('shows a WAITER-sourced order with its own label',
      (tester) async {
    await _pump(
      tester,
      OrderNotificationsState(
        notifications: [_event(orderSource: 'WAITER')],
        unreadCount: 1,
      ),
    );

    await tester.tap(find.byKey(const Key('order_notifications_button')));
    await tester.pumpAndSettle();

    expect(find.text('Waiter'), findsOneWidget);
  });

  testWidgets('opening the list clears the badge (marks all read)',
      (tester) async {
    await _pump(
      tester,
      OrderNotificationsState(notifications: [_event()], unreadCount: 2),
    );
    expect(find.byType(Badge), findsOneWidget);

    await tester.tap(find.byKey(const Key('order_notifications_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    expect(find.byType(Badge), findsNothing);
  });

  testWidgets('empty state message when there are no notifications yet',
      (tester) async {
    await _pump(tester, const OrderNotificationsState());

    await tester.tap(find.byKey(const Key('order_notifications_button')));
    await tester.pumpAndSettle();

    expect(find.text('No new orders yet'), findsOneWidget);
  });
}
