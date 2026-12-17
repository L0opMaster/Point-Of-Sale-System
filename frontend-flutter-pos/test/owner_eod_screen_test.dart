import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_pos/features/finance/screens/owner_eod_screen.dart';
import 'package:frontend_flutter_pos/features/finance/services/owner_eod_service.dart';
import 'package:frontend_flutter_pos/features/pos/screens/drawer_permissions.dart';

import 'fixtures/role_permissions.dart';
import 'test_l10n_helper.dart';

class _FakeApi extends ApiService {
  final List<String> calls = [];
  Object? failRun;

  @override
  Future<T> get<T>(String path,
      {Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async {
    calls.add('GET $path $queryParameters');
    return {
      'summary': {
        'eodDate': '2026-10-20',
        'status': 'LIVE',
        'snapshotBacked': false,
        'storeName': 'Store 2',
        'companyWide': false,
        'netSalesToday': 125.5,
        'cashCollectedToday': 100,
        'newCreditToday': 25.5,
        'totalArBalance': 300,
        'overdueGt30Days': 40,
        'totalSalesCount': 12,
        'totalPaymentsCount': 9,
      },
      'collectionSummary': [
        {'paymentMethod': 'Cash', 'totalAmount': 100, 'transactionCount': 7},
      ],
      'agingSummary': [
        {'agingBucket': '0-30', 'totalBalance': 260, 'invoiceCount': 4},
      ],
      'customerCredits': [
        {'customerName': 'Dara', 'creditLimit': 500, 'currentBalance': 120, 'status': 'OK'},
      ],
      'invoices': [
        {'invoiceNo': 'INV-7', 'customerName': 'Dara', 'totalSale': 50, 'paidAmount': 0, 'balance': 50, 'daysOutstanding': 3},
      ],
    } as T;
  }

  @override
  Future<T> post<T>(String path,
      {Object? data,
      Map<String, dynamic>? queryParameters,
      T Function(Object? data)? fromJson,
      Map<String, dynamic>? headers}) async {
    calls.add('POST $path $queryParameters');
    if (failRun != null) throw failRun!;
    return {'snapshotId': 5, 'status': 'DONE', 'message': 'End of day complete'} as T;
  }
}

void main() {
  tearDown(StoreScopedReads.reset);

  group('DrawerPermissions owner-eod', () {
    User user(String role) => User(id: 1, email: 'a@k', fullName: role, roles: [role], permissions: kRolePermissions[role]!);

    test('is mapped to the owner-report permission only', () {
      expect(DrawerPermissions.route['owner-eod'], ['OWNER_REPORT_VIEW']);
    });

    test('owner may open it; a cashier may not', () {
      expect(DrawerPermissions.canOpen(user('OWNER'), 'owner-eod'), isTrue);
      expect(DrawerPermissions.canOpen(user('CASHIER'), 'owner-eod'), isFalse);
      expect(DrawerPermissions.canOpen(null, 'owner-eod'), isFalse);
    });
  });

  Future<_FakeApi> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _FakeApi();
    await tester.pumpWidget(ProviderScope(
      overrides: [ownerEodServiceProvider.overrideWithValue(OwnerEodService(api))],
      child: const MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: OwnerEodScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    return api;
  }

  testWidgets('loads yesterday for the selected store and shows the figures', (tester) async {
    StoreScopedReads.switcherStoreId = 2;
    final api = await pump(tester);

    final get = api.calls.firstWhere((c) => c.startsWith('GET /api/owner/eod'));
    expect(get, contains('storeId: 2'));
    expect(get, contains('date:'));
    expect(find.text('Net sales'), findsOneWidget);
    expect(find.text('Collected by payment method'), findsOneWidget);
    expect(find.text('Receivables aging'), findsOneWidget);
    expect(find.text('Customer credit'), findsOneWidget);
    expect(find.textContaining('INV-7'), findsOneWidget);
    expect(find.textContaining('Store 2'), findsOneWidget);
  });

  testWidgets('"All stores" is never used: the end of day is one store\'s close, so it still asks for the selected store', (tester) async {
    StoreScopedReads.switcherStoreId = 2;
    StoreScopedReads.allStoresView = true; // left on from a report page
    final api = await pump(tester);
    expect(api.calls.firstWhere((c) => c.startsWith('GET /api/owner/eod')), contains('storeId: 2'));
  });

  testWidgets('Run end of day confirms, posts for the date and store, then reloads', (tester) async {
    StoreScopedReads.switcherStoreId = 3;
    final api = await pump(tester);

    await tester.tap(find.byKey(const ValueKey('eod-run')));
    await tester.pumpAndSettle();
    expect(api.calls.any((c) => c.startsWith('POST')), isFalse, reason: 'nothing is posted before the confirmation');
    await tester.tap(find.widgetWithText(FilledButton, 'Run end of day').last);
    await tester.pumpAndSettle();

    final post = api.calls.firstWhere((c) => c.startsWith('POST /api/owner/eod/run'));
    expect(post, contains('storeId: 3'));
    expect(find.text('End of day complete'), findsOneWidget);
    expect(api.calls.where((c) => c.startsWith('GET /api/owner/eod')).length, 2, reason: 'reloaded after the run');
  });

  testWidgets('a refused run shows the error and does not reload', (tester) async {
    final api = await pump(tester);
    api.failRun = ApiException('Not allowed', statusCode: 403);

    await tester.tap(find.byKey(const ValueKey('eod-run')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Run end of day').last);
    await tester.pumpAndSettle();

    expect(api.calls.where((c) => c.startsWith('GET /api/owner/eod')).length, 1);
    expect(find.byType(SnackBar), findsOneWidget);
  });
}
