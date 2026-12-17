import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/providers/currency_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/dining_session_models.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/settings_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/widgets/session_card.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';

DiningSession _session() => DiningSession.fromJson({
  'id': 7,
  'tableId': 3,
  'tableNumber': 'B1',
  'status': 'OPEN',
  'orders': [
    {
      'saleId': 4,
      'saleNumber': 'TKT-4',
      'status': 'HOLD',
      'sentToKitchen': false,
    },
    {
      'saleId': 6,
      'saleNumber': 'TKT-6',
      'status': 'HOLD',
      'sentToKitchen': true,
    },
  ],
});

Widget _app(bool kitchenOn) => ProviderScope(
  overrides: [
    kitchenSendEnabledProvider.overrideWith((ref) async => kitchenOn),
    currencyCodeProvider.overrideWith((ref) async => 'KHR'),
  ],
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: SingleChildScrollView(
        child: SessionCard(session: _session(), tickets: const []),
      ),
    ),
  ),
);

void main() {
  testWidgets('kitchen switch off: no Send to Kitchen button, no NEW badge', (
    tester,
  ) async {
    await tester.pumpWidget(_app(false));
    await tester.pumpAndSettle();
    expect(find.text('Table B1'), findsOneWidget);
    expect(find.text('Move Table'), findsOneWidget);
    expect(find.textContaining('Send to Kitchen'), findsNothing);
    expect(find.text('NEW'), findsNothing);
  });

  testWidgets(
    'kitchen switch on: button shows the unsent count and NEW badge',
    (tester) async {
      await tester.pumpWidget(_app(true));
      await tester.pumpAndSettle();
      expect(find.text('Send to Kitchen (1)'), findsOneWidget);
      expect(find.text('NEW'), findsOneWidget);
    },
  );
}
