// "Needs a store" (POS): lists the open tickets, tables and reservations nobody has placed in a store, highlights a ticket older than the
// alert time, and assigns a store to each.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/screens/needs_store_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_l10n_helper.dart';

class _FakeApi extends ApiService {
  final List<String> posts = [];
  bool assigned = false;

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async {
    expect(path, '/api/pos/needs-store');
    return {
      'alertHours': 4,
      'stores': [
        {'id': 1, 'name': 'Branch A'},
        {'id': 2, 'name': 'Branch B'},
      ],
      'tickets': assigned
          ? <dynamic>[]
          : [
              {'id': 11, 'status': 'HOLD', 'displayName': 'Fresh', 'ageHours': 0, 'overdue': false},
              {'id': 12, 'status': 'HOLD', 'displayName': 'Old', 'ageHours': 6, 'overdue': true},
            ],
      'tables': [
        {'id': 5, 'tableNumber': 'T5', 'displayName': 'Table 5'},
      ],
      'reservations': <dynamic>[],
    } as T;
  }

  @override
  Future<T> post<T>(String path, {Object? data, Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson, Map<String, dynamic>? headers}) async {
    posts.add('$path $data');
    assigned = true;
    return <String, dynamic>{} as T;
  }
}

void main() {
  testWidgets('the list shows what has no store, highlights the old ticket, and assigns a store', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final api = _FakeApi();
    await tester.pumpWidget(ProviderScope(
      overrides: [apiServiceProvider.overrideWithValue(api)],
      child: const MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: NeedsStoreScreen(),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('needs-store-ticket-11')), findsOneWidget);
    expect(find.byKey(const ValueKey('needs-store-ticket-12')), findsOneWidget);
    expect(find.byKey(const ValueKey('needs-store-table-5')), findsOneWidget);
    expect(find.text('6 h without a store'), findsOneWidget, reason: 'only the old ticket is highlighted');
    expect(find.text('0 h without a store'), findsNothing);

    await tester.tap(find.descendant(of: find.byKey(const ValueKey('needs-store-ticket-12')), matching: find.byType(TextButton)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('needs-store-pick-2')));
    await tester.pumpAndSettle();

    expect(api.posts.single, startsWith('/api/pos/needs-store/tickets/12/store'));
    expect(api.posts.single, contains('storeId: 2'));
    expect(find.byKey(const ValueKey('needs-store-ticket-12')), findsNothing, reason: 'it left the list once placed');
  });
}
