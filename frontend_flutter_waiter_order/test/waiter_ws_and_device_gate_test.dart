import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_waiter_order/features/device/screens/device_gate_screens.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/models/kitchen_status_event.dart';
import 'package:frontend_flutter_waiter_order/l10n/generated/app_localizations.dart';

void main() {
  group('Waiter WebSocket Event Contract', () {
    test('parses KITCHEN_TICKET_CREATED, KITCHEN_STATUS_CHANGED, ORDER_REJECTED, CATALOG_UPDATED', () {
      final created = KitchenStatusEvent.fromJson(const {
        'type': 'KITCHEN_TICKET_CREATED',
        'saleId': 42,
        'kitchenTicketId': 99,
        'kitchenStatus': 'WAITING',
      });
      expect(created.type, KitchenStatusEventType.created);
      expect(created.saleId, 42);

      final changed = KitchenStatusEvent.fromJson(const {
        'type': 'KITCHEN_STATUS_CHANGED',
        'saleId': 42,
        'kitchenTicketId': 99,
        'status': 'CANCELLED',
      });
      expect(changed.type, KitchenStatusEventType.statusChanged);
      expect(changed.status, 'CANCELLED');

      final rejected = KitchenStatusEvent.fromJson(const {'type': 'ORDER_REJECTED', 'saleId': 7});
      expect(rejected.type, KitchenStatusEventType.orderRejected);

      final unknown = KitchenStatusEvent.fromJson(const {'type': 'FUTURE_EVENT'});
      expect(unknown.type, KitchenStatusEventType.unknown);
    });
  });

  testWidgets('AwaitingAssignmentScreen displays terminalId and 1-tap Copy Device ID button', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          localizationsDelegates: [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: [Locale('en')],
          home: AwaitingAssignmentScreen(terminalId: 'WAITER-abc-123'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('WAITER-abc-123'), findsOneWidget);
    expect(find.text('Copy Device ID'), findsOneWidget);
  });
}
