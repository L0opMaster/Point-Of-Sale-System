// Dining & Tickets permissions on the screens (RBAC refactor step 4.3): every button without a manager-approval path is hidden without its
// permission - Pay Later (Credit / Credit combined) on the table bills, the table administration (Add, Delete, QR, Regenerate QR, Assign store),
// the reservation actions - while the legacy permissions keep their buttons. The Void of a held ticket is never hidden.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/company_provider.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/dining_session_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/reservation_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/table_models.dart';
import 'package:frontend_flutter_pos/features/pos/screens/open_ticket_page.dart';
import 'package:frontend_flutter_pos/features/pos/screens/reservation_detail_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/reservation_list_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/table_management_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/table_qr_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/dining_session_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/held_ticket_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/reservation_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/table_service.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/held_tickets_dialog.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';

import 'fixtures/role_permissions.dart';
import 'test_l10n_helper.dart';

final _l10n = AppLocalizationsEn();

User _user(List<String> permissions) => User(id: 9, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: permissions);

// ───────────────────────── Held tickets: table bills ─────────────────────────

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

class _TwoTablesHeldTickets extends HeldTicketService {
  _TwoTablesHeldTickets() : super(ApiService(), _NoopCartService());

  @override
  Future<List<Map<String, dynamic>>> fetchHeldTickets() async => [
        {'id': 101, 'status': 'HOLD', 'cart': <dynamic>[]},
        {'id': 102, 'status': 'HOLD', 'cart': <dynamic>[]},
      ];
  @override
  Future<Map<String, dynamic>?> holdTicket({required Map<String, dynamic> ticketData}) async => null;
  @override
  Future<bool> releaseTicket({required String ticketId}) async => true;
  @override
  Future<Map<String, dynamic>?> releaseInProgressTicket({required String ticketId, String? reason}) async => null;
}

DiningSession _session(int id, String table, int saleId) => DiningSession(
      id: id,
      tableId: id,
      tableNumber: table,
      status: 'OPEN',
      orders: [DiningSessionOrderSummary(saleId: saleId, saleNumber: 'TKT-$saleId', status: 'HOLD', orderSource: 'WAITER', grandTotal: 5)],
      openBill: const DiningSessionOpenBill(
        items: [],
        tickets: [],
        subtotal: 5,
        taxAmount: 0,
        grandTotal: 5,
        paidAmount: 0,
        balanceDue: 5,
        currency: 'USD',
      ),
    );

class _TwoSessions extends DiningSessionService {
  _TwoSessions() : super(ApiService());

  @override
  Future<List<DiningSession>> listOpen() async => [_session(50, 'T1', 101), _session(51, 'T2', 102)];
  @override
  Future<Never> getById(int id) async => throw UnimplementedError();
  @override
  Future<DiningSession?> getActive(int tableId) async => null;
  @override
  Future<Never> payOpenBill(int sessionId, List<Map<String, dynamic>> payments, {int? customerId, int? redeemedRewardId}) async =>
      throw UnimplementedError();
  @override
  Future<Never> creditOpenBill(int sessionId, {required int customerId, String? dueDate, String? expiresAt, String? notes}) async =>
      throw UnimplementedError();
  @override
  Future<Never> payCombined(List<int> sessionIds, List<Map<String, dynamic>> payments, {int? customerId, int? redeemedRewardId}) async =>
      throw UnimplementedError();
  @override
  Future<Never> creditCombined(List<int> sessionIds, {required int customerId, String? dueDate, String? expiresAt, String? notes}) async =>
      throw UnimplementedError();
  @override
  Future<Never> sendToKitchen(int sessionId) async => throw UnimplementedError();
}

List<Override> _billOverrides(User? user) => [
      heldTicketServiceProvider.overrideWithValue(_TwoTablesHeldTickets()),
      diningSessionServiceProvider.overrideWithValue(_TwoSessions()),
      currentUserProvider.overrideWithValue(user),
      currencyCodeProvider.overrideWith((ref) async => 'USD'),
    ];

Widget _app(List<Override> overrides, Widget home) => ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: home,
      ),
    );

// ───────────────────────── Tables ─────────────────────────

RestaurantTable _table(int id) => RestaurantTable(
      id: id,
      tableNumber: 'T$id',
      displayName: 'Table $id',
      status: 'AVAILABLE',
      capacity: 4,
      isActive: true,
      createdAt: DateTime(2026, 9, 1),
      updatedAt: DateTime(2026, 9, 1),
    );

class _FakeTables extends TableService {
  _FakeTables(this.tables) : super(ApiService());
  final List<RestaurantTable> tables;

  @override
  Future<TablePage> searchTables({String? search, String? status, String? section, bool? isActive, int page = 0, int size = 20, String? sortBy}) async =>
      TablePage(content: tables, number: 0, size: tables.length, totalElements: tables.length, totalPages: 1);
  @override
  Future<TableStats> getStats() async => TableStats.sample();
  @override
  Future<Map<String, dynamic>> getOrCreateQrToken(int id) async => {'qrToken': 'abc123'};
  @override
  Future<Map<String, dynamic>> regenerateQrToken(int id) async => {'qrToken': 'def456'};
  @override
  Future<RestaurantTable> createTable(TableCreateRequest request) => throw UnimplementedError();
  @override
  Future<RestaurantTable> updateTable(int id, TableUpdateRequest request) => throw UnimplementedError();
  @override
  Future<void> deleteTable(int id) => throw UnimplementedError();
}

// ───────────────────────── Reservations ─────────────────────────

Reservation _reservation(ReservationStatus status, {bool late = false}) => Reservation(
      id: 7,
      tableId: 1,
      tableNumber: 'T1',
      customerName: 'Sok',
      customerPhone: '012',
      reservationDate: '2026-10-24',
      reservationTime: '19:00',
      guestCount: 2,
      status: status,
      late: late,
    );

class _FakeReservations extends ReservationService {
  _FakeReservations(this.reservation) : super(ApiService());
  final Reservation reservation;

  @override
  Future<List<Reservation>> list({String? status, String? scope, String? search}) async => [reservation];
  @override
  Future<Reservation> getById(int id) async => reservation;
  @override
  Future<Reservation> create(
          {required int tableId,
          required String customerName,
          required String customerPhone,
          required String reservationDate,
          required String reservationTime,
          required int guestCount,
          String? notes}) =>
      throw UnimplementedError();
  @override
  Future<Reservation> arrive(int id) async => reservation;
  @override
  Future<Reservation> seat(int id) async => reservation;
  @override
  Future<Reservation> complete(int id) async => reservation;
  @override
  Future<Reservation> cancel(int id) async => reservation;
  @override
  Future<Reservation> markNoShow(int id) async => reservation;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // ───────────── Pay Later on the table bills ─────────────

  group('Pay Later of a table bill (Open Tickets page)', () {
    final cardCredit = find.byKey(const ValueKey('session-credit-button'));
    final combinedCredit = find.byKey(const ValueKey('combined-credit-button'));

    Future<void> pump(WidgetTester tester, User? user) async {
      tester.view.physicalSize = const Size(1600, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(_billOverrides(user), const OpenTicketPage()));
      await tester.pumpAndSettle();
    }

    Future<void> combineMode(WidgetTester tester) async {
      await tester.tap(find.byTooltip(_l10n.openTicketPageCombineTables));
      await tester.pumpAndSettle();
    }

    testWidgets('POS_REGISTER_PAY_LATER: each table bill has Credit, and combining tables offers Credit combined', (tester) async {
      await pump(tester, _user(['DINING_TICKETS_VIEW', 'POS_REGISTER_PAY', 'POS_REGISTER_PAY_LATER']));
      expect(cardCredit, findsNWidgets(2));
      await combineMode(tester);
      expect(combinedCredit, findsOneWidget);
    });

    testWidgets('the purged POS_SALE no longer shows either', (tester) async {
      await pump(tester, _user(['DINING_TICKETS_VIEW', 'POS_SALE']));
      expect(cardCredit, findsNothing);
      await combineMode(tester);
      expect(combinedCredit, findsNothing);
    });

    testWidgets('a user who may pay but not pay later sees no Credit and no Credit combined, and can still pay combined', (tester) async {
      await pump(tester, _user(['DINING_TICKETS_VIEW', 'POS_REGISTER_VIEW', 'POS_REGISTER_SELL', 'POS_REGISTER_PAY']));
      expect(find.textContaining('T1'), findsWidgets, reason: 'the table bills are listed');
      expect(cardCredit, findsNothing);
      expect(find.text('Credit'), findsNothing);
      await combineMode(tester);
      expect(combinedCredit, findsNothing);
      expect(find.textContaining(_l10n.openTicketPagePayCombinedButton(0)), findsOneWidget, reason: 'paying combined stays');
    });

    testWidgets('nobody signed in: hidden', (tester) async {
      await pump(tester, null);
      expect(cardCredit, findsNothing);
    });
  });

  group('Pay Later of a table bill (Held Tickets dialog)', () {
    final combinedCredit = find.byKey(const ValueKey('combined-credit-button'));

    Future<void> pump(WidgetTester tester, User? user) async {
      tester.view.physicalSize = const Size(1600, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(_billOverrides(user), Scaffold(body: Builder(builder: (context) {
        return Center(child: TextButton(onPressed: () => showDialog<void>(context: context, builder: (_) => const HeldTicketsDialog()), child: const Text('open')));
      }))));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(_l10n.openTicketPageCombineTables));
      await tester.pumpAndSettle();
    }

    testWidgets('Credit combined needs POS_REGISTER_PAY_LATER', (tester) async {
      await pump(tester, _user(['DINING_TICKETS_VIEW', 'POS_REGISTER_PAY_LATER']));
      expect(combinedCredit, findsOneWidget);
    });

    testWidgets('the purged POS_SALE does not show it', (tester) async {
      await pump(tester, _user(['DINING_TICKETS_VIEW', 'POS_SALE']));
      expect(combinedCredit, findsNothing);
    });

    testWidgets('without it the button is gone, Pay combined stays', (tester) async {
      await pump(tester, _user(['DINING_TICKETS_VIEW', 'POS_REGISTER_PAY']));
      expect(combinedCredit, findsNothing);
      expect(find.textContaining(_l10n.openTicketPagePayCombinedButton(0)), findsOneWidget);
    });
  });

  // ───────────── Tables ─────────────

  group('Tables screen', () {
    final add = find.byKey(const ValueKey('add-table-button'));
    final delete = find.byKey(const ValueKey('delete-tables-button'));
    final qr = find.byKey(const ValueKey('table-qr-1'));
    final selectBoxes = find.byType(Checkbox);

    Future<void> pump(WidgetTester tester, User user) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app([
        tableServiceProvider.overrideWithValue(_FakeTables([_table(1), _table(2)])),
        currentUserProvider.overrideWithValue(user),
      ], const TableManagementScreen()));
      await tester.pumpAndSettle();
    }

    testWidgets('a manager sees Add, Delete, the selection boxes and every QR button', (tester) async {
      await pump(tester, kManagerUser);
      expect(add, findsOneWidget);
      expect(delete, findsOneWidget);
      expect(qr, findsOneWidget);
      expect(selectBoxes, findsNWidgets(3), reason: 'select-all + 2 rows');
    });

    testWidgets('DINING_TABLES_VIEW alone lists the tables and nothing else', (tester) async {
      await pump(tester, _user(['DINING_TABLES_VIEW']));
      expect(find.text('Table 1'), findsOneWidget);
      expect(find.text('Table 2'), findsOneWidget);
      expect(add, findsNothing);
      expect(delete, findsNothing);
      expect(qr, findsNothing);
      expect(selectBoxes, findsNothing);
      expect(find.byIcon(Icons.qr_code_2), findsNothing);
    });

    testWidgets('each action opens only its own button', (tester) async {
      await pump(tester, _user(['DINING_TABLES_VIEW', 'DINING_TABLES_EDIT']));
      expect([add.evaluate().length, delete.evaluate().length, qr.evaluate().length], [1, 0, 0]);
      await tester.pumpWidget(const SizedBox());
      await pump(tester, _user(['DINING_TABLES_VIEW', 'DINING_TABLES_DELETE']));
      expect([add.evaluate().length, delete.evaluate().length, qr.evaluate().length], [0, 1, 0]);
      expect(selectBoxes, findsNWidgets(3));
      await tester.pumpWidget(const SizedBox());
      await pump(tester, _user(['DINING_TABLES_VIEW', 'DINING_TABLES_QR']));
      expect([add.evaluate().length, delete.evaluate().length, qr.evaluate().length], [0, 0, 1]);
    });

    testWidgets('the purged TABLE_MANAGE and PRODUCT_MANAGE no longer show any table button', (tester) async {
      for (final p in ['TABLE_MANAGE', 'PRODUCT_MANAGE']) {
        await pump(tester, _user(['DINING_TABLES_VIEW', p]));
        expect([add.evaluate().length, delete.evaluate().length, qr.evaluate().length], [0, 0, 0], reason: p);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a user without the edit permission cannot open the table form by tapping a row', (tester) async {
      await pump(tester, _user(['DINING_TABLES_VIEW']));
      await tester.tap(find.text('Table 1'));
      await tester.pumpAndSettle();
      expect(find.byType(TableManagementScreen), findsOneWidget);
      expect(find.text(_l10n.createTableEditTitle), findsNothing);
    });

    testWidgets('the QR screen: Regenerate needs DINING_TABLES_QR_REGENERATE (the purged table permissions do not), generating does not', (tester) async {
      Future<void> pumpQr(User user) async {
        tester.view.physicalSize = const Size(1200, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(_app([
          tableServiceProvider.overrideWithValue(_FakeTables([_table(1)])),
          currentUserProvider.overrideWithValue(user),
          companyProfileProvider.overrideWith((ref) async => {'businessName': 'Shop', 'menuBaseUrl': 'https://menu.example.com'}),
        ], TableQrScreen(table: _table(1))));
        await tester.pumpAndSettle();
      }

      final regenerate = find.byKey(const ValueKey('table-qr-regenerate'));
      await pumpQr(_user(['DINING_TABLES_VIEW', 'DINING_TABLES_QR']));
      expect(find.text(_l10n.tableQrPrintButton.toUpperCase()), findsOneWidget, reason: 'the QR itself is shown');
      expect(regenerate, findsNothing);
      await tester.pumpWidget(const SizedBox());
      await pumpQr(_user(['DINING_TABLES_VIEW', 'DINING_TABLES_QR_REGENERATE']));
      expect(regenerate, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      for (final p in ['TABLE_MANAGE', 'PRODUCT_MANAGE']) {
        await pumpQr(_user(['DINING_TABLES_VIEW', 'DINING_TABLES_QR', p]));
        expect(regenerate, findsNothing, reason: p);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  // ───────────── Reservations ─────────────

  group('Reservations', () {
    final newButton = find.byKey(const ValueKey('reservation-new-button'));

    Future<void> pumpList(WidgetTester tester, User user) async {
      await tester.pumpWidget(_app([
        reservationServiceProvider.overrideWithValue(_FakeReservations(_reservation(ReservationStatus.confirmed))),
        currentUserProvider.overrideWithValue(user),
      ], const ReservationListScreen()));
      await tester.pumpAndSettle();
    }

    Future<void> pumpDetail(WidgetTester tester, User user, Reservation reservation) async {
      await tester.pumpWidget(_app([
        reservationServiceProvider.overrideWithValue(_FakeReservations(reservation)),
        currentUserProvider.overrideWithValue(user),
      ], const ReservationDetailScreen(reservationId: 7)));
      await tester.pumpAndSettle();
    }

    testWidgets('New reservation needs DINING_RESERVATIONS_CREATE (RESERVATION_MANAGE no longer); a view alone reads the list', (tester) async {
      await pumpList(tester, _user(['DINING_RESERVATIONS_VIEW']));
      expect(find.text('Sok'), findsOneWidget);
      expect(newButton, findsNothing);
      await tester.pumpWidget(const SizedBox());
      await pumpList(tester, _user(['DINING_RESERVATIONS_VIEW', 'DINING_RESERVATIONS_CREATE']));
      expect(newButton, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await pumpList(tester, _user(['DINING_RESERVATIONS_VIEW', 'RESERVATION_MANAGE']));
      expect(newButton, findsNothing, reason: 'RESERVATION_MANAGE was purged');
      await tester.pumpWidget(const SizedBox());
      await pumpList(tester, _user(['RESERVATION_VIEW']));
      expect(newButton, findsNothing, reason: 'the legacy view does not create');
    });

    testWidgets('a confirmed reservation: Arrive needs ARRIVE, Cancel needs CANCEL - each its own', (tester) async {
      final arrive = find.text(_l10n.reservationMarkArrived);
      final cancel = find.text(_l10n.reservationCancel);
      await pumpDetail(tester, _user(['DINING_RESERVATIONS_VIEW']), _reservation(ReservationStatus.confirmed));
      expect([arrive.evaluate().length, cancel.evaluate().length], [0, 0]);
      await tester.pumpWidget(const SizedBox());
      await pumpDetail(tester, _user(['DINING_RESERVATIONS_ARRIVE']), _reservation(ReservationStatus.confirmed));
      expect([arrive.evaluate().length, cancel.evaluate().length], [1, 0]);
      await tester.pumpWidget(const SizedBox());
      await pumpDetail(tester, _user(['DINING_RESERVATIONS_CANCEL']), _reservation(ReservationStatus.confirmed));
      expect([arrive.evaluate().length, cancel.evaluate().length], [0, 1]);
      await tester.pumpWidget(const SizedBox());
      await pumpDetail(tester, _user(['DINING_RESERVATIONS_ARRIVE', 'DINING_RESERVATIONS_CANCEL']), _reservation(ReservationStatus.confirmed));
      expect([arrive.evaluate().length, cancel.evaluate().length], [1, 1], reason: 'both rights together');
      await tester.pumpWidget(const SizedBox());
      await pumpDetail(tester, _user(['RESERVATION_MANAGE']), _reservation(ReservationStatus.confirmed));
      expect([arrive.evaluate().length, cancel.evaluate().length], [0, 0], reason: 'RESERVATION_MANAGE was purged');
    });

    testWidgets('a late reservation: No-show is a cancel right', (tester) async {
      final noShow = find.text(_l10n.reservationMarkNoShow);
      await pumpDetail(tester, _user(['DINING_RESERVATIONS_ARRIVE']), _reservation(ReservationStatus.confirmed, late: true));
      expect(noShow, findsNothing);
      await tester.pumpWidget(const SizedBox());
      await pumpDetail(tester, _user(['DINING_RESERVATIONS_CANCEL']), _reservation(ReservationStatus.confirmed, late: true));
      expect(noShow, findsOneWidget);
    });

    testWidgets('Seat and Complete are the guest\'s visit (ARRIVE)', (tester) async {
      final seat = find.text(_l10n.reservationSeatCustomer);
      final complete = find.text(_l10n.reservationComplete);
      await pumpDetail(tester, _user(['DINING_RESERVATIONS_CANCEL']), _reservation(ReservationStatus.arrived));
      expect(seat, findsNothing);
      await tester.pumpWidget(const SizedBox());
      await pumpDetail(tester, _user(['DINING_RESERVATIONS_ARRIVE']), _reservation(ReservationStatus.arrived));
      expect(seat, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await pumpDetail(tester, _user(['DINING_RESERVATIONS_CANCEL']), _reservation(ReservationStatus.seated));
      expect(complete, findsNothing);
      await tester.pumpWidget(const SizedBox());
      await pumpDetail(tester, _user(['DINING_RESERVATIONS_ARRIVE']), _reservation(ReservationStatus.seated));
      expect(complete, findsOneWidget);
    });
  });
}
