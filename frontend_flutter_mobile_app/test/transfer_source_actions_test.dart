// Mobile transfers (Phase 1): Complete / Cancel act on the SOURCE store's stock, so they are offered only for transfers
// whose source is one of the user's permitted stores. A user who belongs only to the receiving store sees the transfer
// but not the actions (the backend would refuse them anyway).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/transfer_orders_screen.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/store_context_support.dart';

Map<String, Object?> _transfer(int id, int from, int to) => {
  'id': id,
  'transferNumber': 'TRF-$id',
  'fromStoreId': from,
  'fromStoreName': 'Store $from',
  'toStoreId': to,
  'toStoreName': 'Store $to',
  'status': 'DRAFT',
  'lines': <Object>[],
};

void main() {
  testWidgets('actions are offered only where the user may use the SOURCE store', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    ScriptedBackend((call) {
      switch ('${call.method} ${call.path}') {
        case 'GET /api/users/me/stores':
          return (200, [
            {'id': 5, 'name': 'Store A', 'address': null},
          ]);
        case 'GET /api/inventory/transfers':
          return (200, [_transfer(1, 5, 9), _transfer(2, 9, 5)]);
        default:
          return (200, <Object>[]);
      }
    }).install();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [signedInAs(testUser)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: const TransferOrdersScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final buttons = tester.widgetList<PopupMenuButton<String>>(find.byType(PopupMenuButton<String>)).toList();
    final context = tester.element(find.byType(TransferOrdersScreen));
    final withComplete = buttons.where(
      (b) => b.itemBuilder(context).any((e) => e is PopupMenuItem<String> && e.value == 'complete'),
    );
    expect(withComplete, hasLength(1), reason: 'only the transfer sent from the user\'s own store');
  });
}
