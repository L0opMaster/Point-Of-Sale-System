// Covers the manager/admin "release a stuck IN_PROGRESS ticket" UI on the
// Open Tickets page: the action must only ever appear for an IN_PROGRESS
// ticket, only to a manager/admin (never an ordinary cashier — see
// open_ticket_page.dart's `_canReleaseStuckTickets`), must confirm before
// doing anything irreversible-feeling, and must refresh the list on
// success. Provider-level failure/cart-safety behavior is covered
// separately in held_ticket_provider_release_test.dart.

import 'fixtures/role_permissions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/dining_session_models.dart';
import 'package:frontend_flutter_pos/features/pos/screens/open_ticket_page.dart';
import 'package:frontend_flutter_pos/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/dining_session_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/held_ticket_service.dart';

import 'test_l10n_helper.dart';

class _NoopCartService extends CartService {
  @override
  Future<void> clearCart() async {}
  @override
  Future<List<CartItem>> getCartItems() async => <CartItem>[];
  @override
  Future<void> removeCartItem(String id) async {}
  @override
  Future<void> saveCartItems(List<CartItem> items) async {}
}

/// Never actually reached by these tests (the page's own dining-session
/// card only renders for table-linked tickets, none of which are used
/// here) — only exists so `OpenTicketPage`'s `initState` can call
/// `loadOpenSessions()` without making a real network request. Every method
/// besides `listOpen` is declared `Future<Never>` (a subtype of any
/// `Future<T>`) so it type-checks as an override without needing to
/// construct real receipt/session model instances this test never uses.
class _FakeDiningSessionService extends DiningSessionService {
  _FakeDiningSessionService() : super(ApiService());

  @override
  Future<List<DiningSession>> listOpen() async => <DiningSession>[];
  @override
  Future<Never> getById(int id) async => throw UnimplementedError();
  @override
  Future<DiningSession?> getActive(int tableId) async => null;
  @override
  Future<Never> payOpenBill(int sessionId, List<Map<String, dynamic>> payments,
          {int? customerId, int? redeemedRewardId}) async =>
      throw UnimplementedError();
  @override
  Future<Never> creditOpenBill(int sessionId,
          {required int customerId,
          String? dueDate,
          String? expiresAt,
          String? notes}) async =>
      throw UnimplementedError();
  @override
  Future<Never> payCombined(List<int> sessionIds, List<Map<String, dynamic>> payments,
          {int? customerId, int? redeemedRewardId}) async =>
      throw UnimplementedError();
  @override
  Future<Never> creditCombined(List<int> sessionIds,
          {required int customerId,
          String? dueDate,
          String? expiresAt,
          String? notes}) async =>
      throw UnimplementedError();
  @override
  Future<Never> sendToKitchen(int sessionId) async => throw UnimplementedError();
}

/// Serves a fixed pair of tickets — one HOLD, one IN_PROGRESS — and records
/// every release attempt. [shouldFail] simulates a backend/network error.
class _FixtureHeldTicketService extends HeldTicketService {
  _FixtureHeldTicketService({this.shouldFail = false})
      : super(ApiService(), _NoopCartService());

  final bool shouldFail;
  final List<String> releaseCalls = <String>[];
  bool released = false;

  @override
  Future<List<Map<String, dynamic>>> fetchHeldTickets() async => [
        {'id': 100, 'status': 'HOLD', 'cart': <dynamic>[]},
        {
          'id': 200,
          'status': released ? 'HOLD' : 'in_progress',
          'cart': <dynamic>[],
        },
      ];

  @override
  Future<Map<String, dynamic>?> holdTicket(
          {required Map<String, dynamic> ticketData}) async =>
      null;

  @override
  Future<bool> releaseTicket({required String ticketId}) async => true;

  @override
  Future<Map<String, dynamic>?> releaseInProgressTicket(
      {required String ticketId, String? reason}) async {
    releaseCalls.add(ticketId);
    if (shouldFail) {
      throw Exception('simulated release failure');
    }
    released = true;
    return {'id': int.parse(ticketId), 'status': 'HOLD'};
  }
}

const _manager = User(
  id: 1,
  email: 'manager@kaknnea.local',
  fullName: 'Manager User',
  roles: <String>['MANAGER'],
  permissions: kManagerPermissions,
);

const _cashier = User(
  id: 2,
  email: 'cashier@kaknnea.local',
  fullName: 'Cashier User',
  roles: <String>['CASHIER'],
  permissions: kCashierPermissions,
);

Future<void> _pump(
  WidgetTester tester, {
  required HeldTicketService heldTicketService,
  required User user,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        heldTicketServiceProvider.overrideWithValue(heldTicketService),
        diningSessionServiceProvider
            .overrideWithValue(_FakeDiningSessionService()),
        currentUserProvider.overrideWithValue(user),
      ],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: OpenTicketPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets(
      'the Release action appears only for the IN_PROGRESS ticket, to a manager',
      (tester) async {
    await _pump(
      tester,
      heldTicketService: _FixtureHeldTicketService(),
      user: _manager,
    );

    // Exactly one candidate ticket (#200, in_progress) gets a Release
    // action — the HOLD ticket (#100) never does.
    expect(find.text('Release'), findsOneWidget);
    expect(find.text('Stuck tickets (in progress)'), findsOneWidget);
  });

  testWidgets('a cashier never sees the stuck-tickets section at all',
      (tester) async {
    await _pump(
      tester,
      heldTicketService: _FixtureHeldTicketService(),
      user: _cashier,
    );

    expect(find.text('Release'), findsNothing);
    expect(find.text('Stuck tickets (in progress)'), findsNothing);
  });

  testWidgets('Cancel on the confirmation dialog releases nothing',
      (tester) async {
    final service = _FixtureHeldTicketService();
    await _pump(tester, heldTicketService: service, user: _manager);

    await tester.tap(find.text('Release'));
    await tester.pumpAndSettle();

    expect(find.text('Release Ticket?'), findsOneWidget);
    expect(
        find.text('This will make the ticket available again as an open ticket.'),
        findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(service.releaseCalls, isEmpty);
    // Ticket is still stuck — the section and its Release action remain.
    expect(find.text('Release'), findsOneWidget);
  });

  testWidgets(
      'confirming release calls the service and refreshes the list, '
      'removing the ticket from the stuck section', (tester) async {
    final service = _FixtureHeldTicketService();
    await _pump(tester, heldTicketService: service, user: _manager);

    await tester.tap(find.text('Release'));
    await tester.pumpAndSettle();

    // The dialog's own confirm button, not the tile's — both are labelled
    // "Release", so scope the tap to the dialog.
    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Release'),
    ));
    await tester.pumpAndSettle();

    expect(service.releaseCalls, <String>['200']);
    // loadHeldTickets() re-ran as part of the release: ticket #200 now
    // reports HOLD, so the stuck section (and its Release button) is gone.
    expect(find.text('Release'), findsNothing);
    expect(find.text('Stuck tickets (in progress)'), findsNothing);
    expect(find.text("Ticket released — it's available again"), findsOneWidget);
  });

  testWidgets(
      'a backend failure shows an error and leaves the stuck ticket exactly '
      'where it was', (tester) async {
    final service = _FixtureHeldTicketService(shouldFail: true);
    await _pump(tester, heldTicketService: service, user: _manager);

    await tester.tap(find.text('Release'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Release'),
    ));
    await tester.pumpAndSettle();

    expect(service.releaseCalls, <String>['200']);
    expect(find.textContaining('Failed to release ticket'), findsOneWidget);
    // Still stuck — a failed release must not silently remove it from view.
    expect(find.text('Release'), findsOneWidget);
    expect(find.text('Stuck tickets (in progress)'), findsOneWidget);
  });
}
