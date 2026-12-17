import 'package:admin_panel_flutter_web/core/auth/session_provider.dart';
import 'package:admin_panel_flutter_web/core/auth/session_store.dart';
import 'package:admin_panel_flutter_web/features/shell/nav_registry.dart';
import 'package:admin_panel_flutter_web/features/shell/nav_state.dart';
import 'package:admin_panel_flutter_web/features/shell/web_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_backend.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<FakeBackend> pumpRoute(
    WidgetTester tester, {
    required String route,
    required List<String> permissions,
    Map<String, Object> extraRoutes = const {},
  }) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final backend = FakeBackend({
      ...backendRoutes(permissions: permissions),
      ...extraRoutes,
    });
    final store = MemorySessionStore(SavedSession(validToken, userJson(permissions: permissions)));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authServiceProvider.overrideWithValue(authWith(backend, store)),
        currentRouteProvider.overrideWith((_) => route),
      ],
      child: const MaterialApp(home: WebShell()),
    ));
    await tester.pumpAndSettle();
    return backend;
  }

  test('NavRegistry has zero unported routes', () {
    expect(NavRegistry.unportedRoutes, isEmpty);
    for (final r in NavRegistry.routes) {
      expect(NavRegistry.isPorted(r), isTrue, reason: r);
    }
  });

  testWidgets('TablesScreen lists tables, creates a table, generates QR token, and deletes', (tester) async {
    final backend = await pumpRoute(
      tester,
      route: 'tables',
      permissions: const [
        'DINING_TABLES_VIEW',
        'DINING_TABLES_EDIT',
        'DINING_TABLES_DELETE',
        'DINING_TABLES_QR',
      ],
      extraRoutes: {
        'GET /api/tables': {
          'content': [
            {
              'id': 1,
              'tableNumber': 'T-01',
              'displayName': 'Window 1',
              'status': 'AVAILABLE',
              'capacity': 4,
              'section': 'Main',
              'isActive': true,
              'storeName': 'Central',
            },
          ],
          'page': 0,
          'size': 20,
          'totalElements': 1,
          'totalPages': 1,
        },
        'POST /api/tables': {'id': 2, 'tableNumber': 'T-02', 'capacity': 6},
        'POST /api/tables/1/qr-token': {'tableId': 1, 'qrToken': 'QR-TOKEN-123'},
        'DELETE /api/tables/1': <String, dynamic>{},
      },
    );

    expect(find.text('T-01'), findsOneWidget);
    expect(find.text('Window 1'), findsOneWidget);

    // Add Table
    await tester.tap(find.byKey(const ValueKey('table-add-button')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('table-number-field')), 'T-02');
    await tester.enterText(find.byKey(const ValueKey('table-capacity-field')), '6');
    await tester.tap(find.byKey(const ValueKey('table-save-button')));
    await tester.pumpAndSettle();
    expect(backend.requests.where((r) => r.method == 'POST' && r.path == '/api/tables'), hasLength(1));

    // Generate QR Token
    await tester.tap(find.byKey(const ValueKey('table-qr-gen-1')));
    await tester.pumpAndSettle();
    expect(find.text('QR-TOKEN-123'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    // Delete Table
    await tester.tap(find.byKey(const ValueKey('table-delete-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('table-delete-confirm')));
    await tester.pumpAndSettle();
    expect(backend.requests.where((r) => r.method == 'DELETE' && r.path == '/api/tables/1'), hasLength(1));
  });

  testWidgets('ReservationsScreen lists reservations, creates one, and triggers arrive/cancel actions', (tester) async {
    final backend = await pumpRoute(
      tester,
      route: 'reservations',
      permissions: const [
        'DINING_RESERVATIONS_VIEW',
        'DINING_RESERVATIONS_CREATE',
        'DINING_RESERVATIONS_ARRIVE',
        'DINING_RESERVATIONS_CANCEL',
      ],
      extraRoutes: {
        'GET /api/pos/reservations': [
          {
            'id': 11,
            'tableId': 1,
            'tableNumber': 'T-01',
            'customerName': 'Sokha',
            'customerPhone': '012345678',
            'reservationDate': '2026-12-05',
            'reservationTime': '19:00',
            'guestCount': 4,
            'status': 'CONFIRMED',
            'late': true,
          },
        ],
        'POST /api/pos/reservations': {'id': 12},
        'POST /api/pos/reservations/11/arrive': {'id': 11, 'status': 'ARRIVED'},
        'POST /api/pos/reservations/11/cancel': {'id': 11, 'status': 'CANCELLED'},
      },
    );

    expect(find.text('Sokha'), findsOneWidget);
    expect(find.text('LATE'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('res-arrive-11')));
    await tester.pumpAndSettle();
    expect(backend.requests.where((r) => r.method == 'POST' && r.path == '/api/pos/reservations/11/arrive'), hasLength(1));

    await tester.tap(find.byKey(const ValueKey('res-cancel-11')));
    await tester.pumpAndSettle();
    expect(backend.requests.where((r) => r.method == 'POST' && r.path == '/api/pos/reservations/11/cancel'), hasLength(1));

    await tester.tap(find.byKey(const ValueKey('res-add-button')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('res-table-id-field')), '1');
    await tester.enterText(find.byKey(const ValueKey('res-customer-name-field')), 'Dara');
    await tester.enterText(find.byKey(const ValueKey('res-customer-phone-field')), '099888777');
    await tester.tap(find.byKey(const ValueKey('res-save-button')));
    await tester.pumpAndSettle();
    expect(backend.requests.where((r) => r.method == 'POST' && r.path == '/api/pos/reservations'), hasLength(1));
  });

  testWidgets('OpenTicketsScreen views items and voids/releases a held ticket', (tester) async {
    final backend = await pumpRoute(
      tester,
      route: 'open-tickets',
      permissions: const ['DINING_TICKETS_VIEW', 'DINING_TICKETS_VOID', 'DINING_TICKETS_RELEASE'],
      extraRoutes: {
        'GET /api/pos/open-tickets': [
          {
            'id': 55,
            'code': 'HT-0055',
            'status': 'OPEN',
            'total': 18.5,
            'tableName': 'T-03',
            'orderMode': 'DINE_IN',
            'orderSource': 'QR',
            'items': [
              {
                'qty': 2,
                'unitPrice': 4.25,
                'discount': 0.5,
                'note': 'Less ice',
                'product': {'nameEn': 'Iced Latte', 'price': 4.25},
              },
            ],
          },
        ],
        'POST /api/pos/open-tickets/55/release': {'status': 'RELEASED'},
        'POST /api/pos/open-tickets/55/void': {'status': 'VOIDED'},
      },
    );

    expect(find.text('HT-0055'), findsOneWidget);

    // View items dialog
    await tester.tap(find.byKey(const ValueKey('ticket-view-55')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Iced Latte'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    // Release ticket
    await tester.tap(find.byKey(const ValueKey('ticket-release-55')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('ticket-action-reason')), 'Moved to counter');
    await tester.tap(find.byKey(const ValueKey('ticket-action-confirm')));
    await tester.pumpAndSettle();
    expect(backend.requests.where((r) => r.method == 'POST' && r.path == '/api/pos/open-tickets/55/release'), hasLength(1));

    // Void ticket
    await tester.tap(find.byKey(const ValueKey('ticket-void-55')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('ticket-action-reason')), 'Customer cancelled');
    await tester.tap(find.byKey(const ValueKey('ticket-action-confirm')));
    await tester.pumpAndSettle();
    expect(backend.requests.where((r) => r.method == 'POST' && r.path == '/api/pos/open-tickets/55/void'), hasLength(1));
  });
}
