// Multi-store step 3 (mobile): a store picker appears ONLY for a user who may use several stores; the single store (or the only store
// of a one-store shop) is used without one; the last used store is the default; and the reads the backend scopes by store carry the
// selected store.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:frontend_flutter_mobile_app/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_mobile_app/core/widgets/current_store_line.dart';
import 'package:frontend_flutter_mobile_app/core/widgets/store_picker_field.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/store_context_support.dart';

Map<String, Object?> _row(int id, String name) => {'id': id, 'name': name, 'address': null};

ScriptedBackend _backend(List<Map<String, Object?>> stores) => ScriptedBackend((call) {
      if (call.path == '/api/users/me/stores') return (200, stores);
      return (200, <Object>[]);
    });

Future<void> _pump(WidgetTester tester, ScriptedBackend backend, {Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues(prefs);
  tester.view.physicalSize = const Size(412, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(StoreScopedReads.reset);
  backend.install();
  await tester.pumpWidget(ProviderScope(
    overrides: [signedInAs(testUser)],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: const Scaffold(body: Column(children: [CurrentStoreLine(), StorePickerField()])),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('one store (a membership, or the only store of a one-store shop): no picker, the store is used', (tester) async {
    final backend = _backend([_row(5, 'Store A')]);
    await _pump(tester, backend);
    expect(find.byType(DropdownButtonFormField<int>), findsNothing);
    expect(find.text('Store: Store A'), findsOneWidget);
    await tester.runAsync(() => apiService.get<dynamic>('/api/reports/monthly'));
    expect(backend.calls.last.query['storeId'], 5);
  });

  testWidgets('several stores: the picker shows, nothing is used until one is chosen, then reads carry it', (tester) async {
    final backend = _backend([_row(5, 'Store A'), _row(9, 'Store B')]);
    await _pump(tester, backend);
    expect(find.byType(DropdownButtonFormField<int>), findsOneWidget);
    expect(find.byType(CurrentStoreLine), findsOneWidget);
    expect(find.text('Store: Store A'), findsNothing);
    await tester.runAsync(() => apiService.get<dynamic>('/api/reports/monthly'));
    expect(backend.calls.last.query.containsKey('storeId'), isFalse, reason: 'no store is guessed');

    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Store B').last);
    await tester.pumpAndSettle();
    expect(find.text('Store: Store B'), findsOneWidget);
    await tester.runAsync(() => apiService.get<dynamic>('/api/pos/sales'));
    expect(backend.calls.last.query['storeId'], 9);
    await tester.runAsync(() => apiService.get<dynamic>('/api/reports/expense'));
    expect(backend.calls.last.query.containsKey('storeId'), isFalse, reason: 'finance reports have no store yet');
  });

  testWidgets('the last used store is the default', (tester) async {
    final backend = _backend([_row(5, 'Store A'), _row(9, 'Store B')]);
    await _pump(tester, backend, prefs: {'last_used_store_id_${testUser.id}': 9});
    expect(find.text('Store: Store B'), findsOneWidget);
    await tester.runAsync(() => apiService.get<dynamic>('/api/shifts/history'));
    expect(backend.calls.last.query['storeId'], 9);
  });
}
