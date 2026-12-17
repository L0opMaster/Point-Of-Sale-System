// "Needs a store" (mobile): lists the open tickets, tables and reservations nobody has placed in a store, highlights a ticket older than
// the alert time, and assigns a store to each.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/needs_store_screen.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/store_context_support.dart';

void main() {
  testWidgets('the list shows what has no store, highlights the old ticket, and assigns a store', (tester) async {
    SharedPreferences.setMockInitialValues({});
    var assigned = false;
    final backend = ScriptedBackend((call) {
      if (call.method == 'POST') {
        assigned = true;
        return (200, <String, Object?>{});
      }
      return (200, {
        'alertHours': 4,
        'stores': [
          {'id': 1, 'name': 'Branch A'},
          {'id': 2, 'name': 'Branch B'},
        ],
        'tickets': assigned
            ? <Object>[]
            : [
                {'id': 11, 'status': 'HOLD', 'displayName': 'Fresh', 'ageHours': 0, 'overdue': false},
                {'id': 12, 'status': 'HOLD', 'displayName': 'Old', 'ageHours': 6, 'overdue': true},
              ],
        'tables': [
          {'id': 5, 'tableNumber': 'T5', 'displayName': 'Table 5'},
        ],
        'reservations': <Object>[],
      });
    });
    backend.install();
    await tester.pumpWidget(ProviderScope(
      overrides: [signedInAs(testUser)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: const NeedsStoreScreen(),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('needs-store-ticket-11')), findsOneWidget);
    expect(find.byKey(const ValueKey('needs-store-ticket-12')), findsOneWidget);
    expect(find.byKey(const ValueKey('needs-store-table-5')), findsOneWidget);
    expect(find.text('6 h without a store'), findsOneWidget);
    expect(find.text('0 h without a store'), findsNothing);

    await tester.tap(find.descendant(of: find.byKey(const ValueKey('needs-store-ticket-12')), matching: find.byType(TextButton)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('needs-store-pick-2')));
    await tester.pumpAndSettle();

    final post = backend.calls.firstWhere((c) => c.method == 'POST');
    expect(post.path, '/api/pos/needs-store/tickets/12/store');
    expect((post.body as Map)['storeId'], 2);
    expect(find.byKey(const ValueKey('needs-store-ticket-12')), findsNothing);
  });
}
