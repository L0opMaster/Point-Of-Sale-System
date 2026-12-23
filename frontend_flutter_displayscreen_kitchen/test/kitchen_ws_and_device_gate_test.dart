import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_displayscreen_kitchen/features/device/screens/device_gate_screens.dart';
import 'package:frontend_flutter_displayscreen_kitchen/features/kitchen/models/kitchen_ticket_event.dart';
import 'package:frontend_flutter_displayscreen_kitchen/l10n/generated/app_localizations.dart';

void main() {
  group('Kitchen Display WebSocket Event Contract', () {
    test('parses KITCHEN_TICKET_CREATED, KITCHEN_STATUS_CHANGED, and unknown wire types safely', () {
      final created = KitchenTicketEvent.fromJson(const {
        'type': 'KITCHEN_TICKET_CREATED',
        'saleId': 15,
        'kitchenTicketId': 88,
        'status': 'WAITING',
      });
      expect(created.type, KitchenTicketEventType.created);
      expect(created.kitchenTicketId, 88);
      expect(created.status, 'WAITING');

      final cancelled = KitchenTicketEvent.fromJson(const {
        'type': 'KITCHEN_STATUS_CHANGED',
        'saleId': 15,
        'kitchenTicketId': 88,
        'status': 'CANCELLED',
      });
      expect(cancelled.type, KitchenTicketEventType.statusChanged);
      expect(cancelled.status, 'CANCELLED');

      final unknown = KitchenTicketEvent.fromJson(const {'type': 'NEW_QR_ORDER', 'saleId': 15});
      expect(unknown.type, KitchenTicketEventType.unknown);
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
          home: AwaitingAssignmentScreen(terminalId: 'KITCHEN-xyz-789'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('KITCHEN-xyz-789'), findsOneWidget);
    expect(find.text('Copy Device ID'), findsOneWidget);
  });
}
