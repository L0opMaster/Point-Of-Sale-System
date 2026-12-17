import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/bill_preview_screen.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/receipt_paper_view.dart';
import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/company_provider.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/customer_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/dining_session_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/table_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/pos_ui_prefs_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/table_selection_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_pos/features/pos/screens/payment_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/customer_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/dining_session_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/settings_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/table_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/waiting_number_service.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/dining_session_ticket_card.dart';

import 'fixtures/role_permissions.dart';
import 'test_l10n_helper.dart';

/// Simple in-memory cart backend — same pattern cart_panel_test.dart uses,
/// duplicated here rather than shared since this test suite keeps each
/// file's fakes local.
class _FakeCartService extends CartService {
  List<CartItem> _items = [];

  @override
  Future<void> clearCart() async => _items = [];

  @override
  Future<List<CartItem>> getCartItems() async => List.unmodifiable(_items);

  @override
  Future<void> removeCartItem(String id) async =>
      _items.removeWhere((e) => e.id == id);

  @override
  Future<void> saveCartItems(List<CartItem> items) async =>
      _items = List.of(items);
}

/// Serves one fixed table for [DiningSessionTicketCard]'s "+ New Order"
/// lookup — every other method is unused by that code path.
class _FakeTableService extends TableService {
  _FakeTableService(this.table) : super(_UnusedApiService());

  final RestaurantTable table;
  final List<String?> searchCalls = [];

  @override
  Future<TablePage> searchTables({
    String? search,
    String? status,
    String? section,
    bool? isActive,
    int page = 0,
    int size = 20,
    String? sortBy,
  }) async {
    searchCalls.add(search);
    return TablePage(
        content: [table], number: 0, size: 20, totalElements: 1, totalPages: 1);
  }

  @override
  Future<TableStats> getStats() => throw UnimplementedError();
  @override
  Future<RestaurantTable> createTable(TableCreateRequest request) =>
      throw UnimplementedError();
  @override
  Future<RestaurantTable> updateTable(int id, TableUpdateRequest request) =>
      throw UnimplementedError();
  @override
  Future<void> deleteTable(int id) => throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> getOrCreateQrToken(int id) =>
      throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> regenerateQrToken(int id) =>
      throw UnimplementedError();
}

/// Serves a fixed list of tables to the Move Table picker.
class _ManyTablesService extends TableService {
  _ManyTablesService(this.tables) : super(_UnusedApiService());

  final List<RestaurantTable> tables;

  @override
  Future<TablePage> searchTables({
    String? search,
    String? status,
    String? section,
    bool? isActive,
    int page = 0,
    int size = 20,
    String? sortBy,
  }) async =>
      TablePage(
          content: tables,
          number: 0,
          size: size,
          totalElements: tables.length,
          totalPages: 1);

  @override
  Future<TableStats> getStats() => throw UnimplementedError();
  @override
  Future<RestaurantTable> createTable(TableCreateRequest request) =>
      throw UnimplementedError();
  @override
  Future<RestaurantTable> updateTable(int id, TableUpdateRequest request) =>
      throw UnimplementedError();
  @override
  Future<void> deleteTable(int id) => throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> getOrCreateQrToken(int id) =>
      throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> regenerateQrToken(int id) =>
      throw UnimplementedError();
}

RestaurantTable _table({required int id, required String tableNumber}) =>
    RestaurantTable(
      id: id,
      tableNumber: tableNumber,
      displayName: tableNumber,
      status: 'OCCUPIED',
      capacity: 4,
      isActive: true,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

/// Never actually called by [_FakeDiningSessionService] — it overrides
/// every abstract method — but `DiningSessionService`'s constructor still
/// needs a non-null `ApiService` instance to hold.
class _UnusedApiService extends ApiService {}

/// Minimal fake so the "Send to Kitchen" button's onPressed handler
/// (`sendToKitchen` + the post-send `loadOpenSessions()` refresh) can run
/// without a real backend — mirrors dining_session_service_test.dart's
/// FakeApiService, but at the DiningSessionService level since this widget
/// depends on that abstraction directly.
class _FakeDiningSessionService extends DiningSessionService {
  _FakeDiningSessionService() : super(_UnusedApiService());

  final List<int> sendToKitchenCalls = [];
  int sendToKitchenResult = 1;
  final List<(int sessionId, int tableId)> moveTableCalls = [];
  String? moveTableError;

  @override
  Future<DiningSession> moveTable(int sessionId, int targetTableId) async {
    moveTableCalls.add((sessionId, targetTableId));
    if (moveTableError != null) throw Exception(moveTableError);
    return _sessionWithThreeOrders();
  }

  @override
  Future<int> sendToKitchen(int sessionId) async {
    sendToKitchenCalls.add(sessionId);
    return sendToKitchenResult;
  }

  @override
  Future<List<DiningSession>> listOpen() async => [];

  @override
  Future<DiningSession> getById(int id) => throw UnimplementedError();

  @override
  Future<DiningSession?> getActive(int tableId) => throw UnimplementedError();

  @override
  Future<SessionBillReceipt> payOpenBill(
          int sessionId, List<Map<String, dynamic>> payments,
          {int? customerId, int? redeemedRewardId}) =>
      throw UnimplementedError();

  @override
  Future<SessionCreditReceipt> creditOpenBill(int sessionId,
          {required int customerId,
          String? dueDate,
          String? expiresAt,
          String? notes}) =>
      throw UnimplementedError();

  @override
  Future<CombinedBillReceipt> payCombined(
          List<int> sessionIds, List<Map<String, dynamic>> payments,
          {int? customerId, int? redeemedRewardId}) =>
      throw UnimplementedError();

  @override
  Future<CombinedBillCreditReceipt> creditCombined(List<int> sessionIds,
          {required int customerId,
          String? dueDate,
          String? expiresAt,
          String? notes}) =>
      throw UnimplementedError();
}

DiningSession _sessionWithThreeOrders() => const DiningSession(
      id: 50,
      tableId: 1,
      tableNumber: 'T1',
      status: 'OPEN',
      orders: [
        DiningSessionOrderSummary(
          saleId: 101,
          saleNumber: 'TKT-101',
          status: 'HOLD',
          orderSource: 'WAITER',
          grandTotal: 5.00,
        ),
        DiningSessionOrderSummary(
          saleId: 102,
          saleNumber: 'TKT-102',
          status: 'HOLD',
          orderSource: 'WAITER',
          grandTotal: 4.00,
        ),
        DiningSessionOrderSummary(
          saleId: 103,
          saleNumber: 'TKT-103',
          status: 'HOLD',
          orderSource: 'CUSTOMER',
          grandTotal: 2.50,
        ),
      ],
      openBill: DiningSessionOpenBill(
        items: [],
        tickets: [],
        subtotal: 11.50,
        taxAmount: 0,
        grandTotal: 11.50,
        paidAmount: 0,
        balanceDue: 11.50,
        currency: 'USD',
      ),
    );

DiningSession _sessionWithMixedSentStatus() => const DiningSession(
      id: 50,
      tableId: 1,
      tableNumber: 'T1',
      status: 'OPEN',
      orders: [
        DiningSessionOrderSummary(
          saleId: 101,
          saleNumber: 'TKT-101',
          status: 'HOLD',
          orderSource: 'WAITER',
          grandTotal: 5.00,
          sentToKitchen: true,
        ),
        DiningSessionOrderSummary(
          saleId: 102,
          saleNumber: 'TKT-102',
          status: 'HOLD',
          orderSource: 'POS',
          grandTotal: 4.00,
          sentToKitchen: false,
        ),
      ],
      openBill: DiningSessionOpenBill(
        items: [],
        tickets: [],
        subtotal: 9.00,
        taxAmount: 0,
        grandTotal: 9.00,
        paidAmount: 0,
        balanceDue: 9.00,
        currency: 'USD',
      ),
    );

/// Serves one customer to the customer picker the "Credit" button opens.
class _FakeCustomerService extends CustomerService {
  static const _customer = Customer(
    id: 7,
    creditLimit: 0,
    creditBalance: 0,
    type: 'RETAIL',
    status: 'ACTIVE',
    nameEn: 'Picked For Credit',
    displayName: 'Picked For Credit',
  );

  @override
  Future<List<Customer>> listCustomers({String query = ''}) async =>
      [_customer];

  @override
  Future<Customer?> getCustomer(int id) async => _customer;

  @override
  Future<Customer> createCustomer(CreateCustomerRequest request) =>
      throw UnimplementedError();

  @override
  Future<Customer> updateCustomer(int id, CreateCustomerRequest request) =>
      throw UnimplementedError();

  @override
  Future<void> deleteCustomer(int id) => throw UnimplementedError();

  @override
  Future<CreditLedgerResponse> getCreditLedger(int customerId) =>
      throw UnimplementedError();
}

/// A table session whose open bill reports [billCustomerId] — the customer of
/// the FIRST billable ticket that has one (`DiningSessionService#buildOpenBill`
/// skips tickets without a customer), or null while none of them has.
DiningSession _sessionWithBillCustomer(int? billCustomerId) => DiningSession(
      id: 50,
      tableId: 1,
      tableNumber: 'T1',
      status: 'OPEN',
      orders: const [
        DiningSessionOrderSummary(
          saleId: 101,
          saleNumber: 'TKT-101',
          status: 'HOLD',
          orderSource: 'POS',
          grandTotal: 5.00,
        ),
        DiningSessionOrderSummary(
          saleId: 102,
          saleNumber: 'TKT-102',
          status: 'HOLD',
          orderSource: 'POS',
          grandTotal: 4.00,
        ),
      ],
      openBill: DiningSessionOpenBill(
        items: const [],
        tickets: const [],
        subtotal: 9.00,
        taxAmount: 0,
        grandTotal: 9.00,
        paidAmount: 0,
        balanceDue: 9.00,
        currency: 'USD',
        customerId: billCustomerId,
      ),
    );

/// Forces the Held Tickets "+ New Order" button on regardless of the
/// device-local default (see [showTableSessionNewOrderProvider]'s doc
/// comment, off by default) — every test that actually taps the button needs
/// this; the default-hidden behavior itself is covered separately below.
final _newOrderButtonShown = showTableSessionNewOrderProvider
    .overrideWith((ref) => ShowTableSessionNewOrderNotifier()..state = true);

/// Returns the [ProviderContainer] backing the pumped widget so a test can
/// inspect provider state afterward (e.g. `cartProvider`'s tableId) — plain
/// `ProviderScope(overrides: ...)` doesn't expose one.
Future<ProviderContainer> _pumpCard(
  WidgetTester tester, {
  required DiningSession session,
  required List<HeldOrder> tickets,
  required void Function(HeldOrder) onOrderTap,
  DiningSessionService? diningSessionService,
  TableService? tableService,
  VoidCallback? onMoved,
  List<Override> extraOverrides = const [],
}) async {
  final container = ProviderContainer(
    // Deterministic currency formatting — without this override the real
    // provider hits the network (which flutter_test always fails with a
    // 400) and falls back to KHR's zero-decimal formatting, making a
    // "$11.50" assertion flaky/wrong for reasons unrelated to this widget.
    overrides: [
      currencyCodeProvider.overrideWith((ref) async => 'USD'),
      // A manager: the buttons without a manager-approval path (Credit = Pay Later, Move Table, Send to Kitchen) need their permission.
      // dining_session_ticket_card_permissions_test.dart covers who does NOT see them.
      currentUserProvider.overrideWithValue(kManagerUser),
      // The kitchen switch now defaults to OFF; these tests are about the
      // switched-on behaviour. A test can still override it via extraOverrides.
      kitchenSendEnabledProvider.overrideWith((ref) async => true),
      if (diningSessionService != null)
        diningSessionServiceProvider.overrideWithValue(diningSessionService),
      if (tableService != null)
        tableServiceProvider.overrideWithValue(tableService),
      cartProvider.overrideWith((ref) =>
          CartNotifier(_FakeCartService(), WaitingNumberService(), ref)),
      // Avoids the real notifier's async SharedPreferences load racing
      // against test assertions — same pattern held_ticket_provider_test.dart
      // already uses for this provider.
      tableSelectionProvider
          .overrideWith((ref) => TableSelectionNotifier.withValue(null)),
      ...extraOverrides,
    ],
  );
  addTearDown(container.dispose);
  // CartNotifier's constructor kicks off its own restoreCart() fire-and-
  // forget (reading SharedPreferences via a real async platform-channel
  // round trip). Nothing in DiningSessionTicketCard's tree ever watches
  // cartProvider, so that in-flight restore never schedules a frame —
  // pumpAndSettle() below has no signal to wait for it, and it can resolve
  // *after* a test's own cartProvider mutations, silently reverting them
  // back to CartState.initial(). Awaiting it explicitly here first empties
  // that race out before any test gets to interact with the widget.
  await container.read(cartProvider.notifier).restoreCart();

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: DiningSessionTicketCard(
              session: session,
              tickets: tickets,
              onOrderTap: onOrderTap,
              onMoved: onMoved,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => PosTheme.applyMainColor(const Color(0xFF009688)));

  testWidgets(
    'hovering the card highlights its border in the configured main color, '
    'not a fixed one',
    (tester) async {
      const orange = Color(0xFFFF9800);
      PosTheme.applyMainColor(orange);

      await _pumpCard(
        tester,
        session: _sessionWithThreeOrders(),
        tickets: [HeldOrder(id: 101, status: 'open')],
        onOrderTap: (_) {},
      );

      Color borderColor() => ((tester.widget<Card>(find.byType(Card)).shape!
              as RoundedRectangleBorder)
          .side
          .color);
      expect(borderColor(), isNot(orange));

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.byType(Card)));
      await tester.pumpAndSettle();

      expect(borderColor(), orange);
    },
  );

  testWidgets(
    'a table session with 3 Sales renders as one card, with every order number visible',
    (tester) async {
      await _pumpCard(
        tester,
        session: _sessionWithThreeOrders(),
        tickets: [
          HeldOrder(id: 101, status: 'open'),
          HeldOrder(id: 102, status: 'open'),
          HeldOrder(id: 103, status: 'open'),
        ],
        onOrderTap: (_) {},
      );

      // Exactly one combined card — not three.
      expect(find.byType(DiningSessionTicketCard), findsOneWidget);

      // Each underlying order's own number is visible on the card, so the
      // cashier can see where the combined bill came from.
      expect(find.textContaining('#TKT-101'), findsOneWidget);
      expect(find.textContaining('#TKT-102'), findsOneWidget);
      expect(find.textContaining('#TKT-103'), findsOneWidget);

      // The combined total, not any single order's total.
      expect(find.textContaining('11.50'), findsOneWidget);
    },
  );

  testWidgets(
    'an order chip sets no hover/splash color of its own, so it inherits '
    "the app's main-color-tinted theme default (pos_theme.dart) instead of "
    "Material's plain gray — same reasoning as the drawer's nav rows",
    (tester) async {
      await _pumpCard(
        tester,
        session: _sessionWithThreeOrders(),
        tickets: [
          HeldOrder(id: 101, status: 'open'),
          HeldOrder(id: 102, status: 'open'),
          HeldOrder(id: 103, status: 'open'),
        ],
        onOrderTap: (_) {},
      );

      final chip = tester.widget<InkWell>(
        find.ancestor(
          of: find.textContaining('#TKT-101'),
          matching: find.byType(InkWell),
        ),
      );
      expect(chip.hoverColor, isNull);
      expect(chip.splashColor, isNull);
    },
  );

  testWidgets('tapping a still-open order chip resumes that single Sale',
      (tester) async {
    HeldOrder? tapped;
    await _pumpCard(
      tester,
      session: _sessionWithThreeOrders(),
      tickets: [
        HeldOrder(id: 101, status: 'open'),
        HeldOrder(id: 102, status: 'open'),
        HeldOrder(id: 103, status: 'open'),
      ],
      onOrderTap: (order) => tapped = order,
    );

    await tester.tap(find.textContaining('#TKT-102'));
    await tester.pumpAndSettle();

    expect(tapped, isNotNull);
    expect(tapped!.id, 102);
  });

  testWidgets(
    'an order with no matching open ticket (already settled) is not tappable',
    (tester) async {
      var tapCount = 0;
      await _pumpCard(
        tester,
        session: _sessionWithThreeOrders(),
        // order 102 has no matching HeldOrder — e.g. it was already paid
        // individually while the other two are still open.
        tickets: [
          HeldOrder(id: 101, status: 'open'),
          HeldOrder(id: 103, status: 'open'),
        ],
        onOrderTap: (_) => tapCount++,
      );

      await tester.tap(find.textContaining('#TKT-102'), warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(tapCount, 0);
    },
  );

  testWidgets(
    'shows Send to Kitchen with the unsent count, and a NEW badge only on the unsent order',
    (tester) async {
      await _pumpCard(
        tester,
        session: _sessionWithMixedSentStatus(),
        tickets: [
          HeldOrder(id: 101, status: 'open'),
          HeldOrder(id: 102, status: 'open'),
        ],
        onOrderTap: (_) {},
        diningSessionService: _FakeDiningSessionService(),
      );

      // Only order #102 is unsent, so the button counts exactly one.
      expect(find.textContaining('Send to Kitchen (1)'), findsOneWidget);
      expect(find.text('NEW'), findsOneWidget);
    },
  );

  testWidgets(
    'no Send to Kitchen button once every order already has a kitchen ticket',
    (tester) async {
      final allSent = DiningSession(
        id: 50,
        tableId: 1,
        tableNumber: 'T1',
        status: 'OPEN',
        orders: _sessionWithMixedSentStatus()
            .orders
            .map((o) => DiningSessionOrderSummary(
                  saleId: o.saleId,
                  saleNumber: o.saleNumber,
                  status: o.status,
                  orderSource: o.orderSource,
                  grandTotal: o.grandTotal,
                  sentToKitchen: true,
                ))
            .toList(),
        openBill: _sessionWithMixedSentStatus().openBill,
      );

      await _pumpCard(
        tester,
        session: allSent,
        tickets: [
          HeldOrder(id: 101, status: 'open'),
          HeldOrder(id: 102, status: 'open'),
        ],
        onOrderTap: (_) {},
        diningSessionService: _FakeDiningSessionService(),
      );

      expect(find.textContaining('Send to Kitchen'), findsNothing);
      expect(find.text('NEW'), findsNothing);
    },
  );

  testWidgets(
    'pressing Send to Kitchen calls the service with this session\'s id',
    (tester) async {
      final fakeService = _FakeDiningSessionService();
      await _pumpCard(
        tester,
        session: _sessionWithMixedSentStatus(),
        tickets: [
          HeldOrder(id: 101, status: 'open'),
          HeldOrder(id: 102, status: 'open'),
        ],
        onOrderTap: (_) {},
        diningSessionService: fakeService,
      );

      await tester.tap(find.textContaining('Send to Kitchen'));
      await tester.pumpAndSettle();

      expect(fakeService.sendToKitchenCalls, [50]);
      // Confirmation feedback, not silence.
      expect(find.textContaining('Sent'), findsOneWidget);
    },
  );

  group('Pay Bill and Credit open the payment screen', () {
    /// The payment screen's own customer button is only for Pay Bill — see
    /// payment_screen_session_customer_test.dart for what it does once open.
    testWidgets(
        'Pay Bill opens it with the customer button allowed (the first '
        'ticket\'s customer can be replaced)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1600, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _pumpCard(
        tester,
        session: _sessionWithBillCustomer(7),
        tickets: const [],
        onOrderTap: (_) {},
        extraOverrides: [
          customerServiceProvider.overrideWithValue(_FakeCustomerService()),
        ],
      );

      await tester.tap(find.text('Pay Bill'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final screen = tester.widget<PaymentScreen>(find.byType(PaymentScreen));
      expect(screen.sessionId, 50);
      expect(screen.customerId, 7);
      expect(screen.customerLocked, isFalse);
    });

    testWidgets(
        'Credit picks the customer first and opens it with that customer '
        'locked — no customer button on the payment screen', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1600, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _pumpCard(
        tester,
        session: _sessionWithBillCustomer(null),
        tickets: const [],
        onOrderTap: (_) {},
        extraOverrides: [
          customerServiceProvider.overrideWithValue(_FakeCustomerService()),
        ],
      );

      await tester.tap(find.text('Credit'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Picked For Credit'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final screen = tester.widget<PaymentScreen>(find.byType(PaymentScreen));
      expect(screen.sessionId, 50);
      expect(screen.customerId, 7);
      expect(screen.customerLocked, isTrue);
      expect(find.byKey(const ValueKey('payment-session-customer-button')),
          findsNothing);
    });
  });

  group('+ New Order button visibility (Settings → POS Settings)', () {
    testWidgets(
        'hidden by default — showTableSessionNewOrderProvider starts off',
        (tester) async {
      await _pumpCard(
        tester,
        session: _sessionWithThreeOrders(),
        tickets: const [],
        onOrderTap: (_) {},
      );

      expect(find.byIcon(Icons.add_circle_outline), findsNothing);
    });

    testWidgets('shown once the device-local preference is switched on',
        (tester) async {
      await _pumpCard(
        tester,
        session: _sessionWithThreeOrders(),
        tickets: const [],
        onOrderTap: (_) {},
        extraOverrides: [_newOrderButtonShown],
      );

      expect(find.byIcon(Icons.add_circle_outline), findsOneWidget);
    });
  });

  group('+ New Order carries the table\'s customer', () {
    testWidgets(
        'a new ticket starts with the customer the table\'s tickets already '
        'have', (tester) async {
      final container = await _pumpCard(
        tester,
        session: _sessionWithBillCustomer(7),
        tickets: const [],
        onOrderTap: (_) {},
        tableService: _FakeTableService(_table(id: 1, tableNumber: 'T1')),
        extraOverrides: [_newOrderButtonShown],
      );

      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pumpAndSettle();

      expect(container.read(cartProvider).tableId, 1);
      expect(container.read(cartProvider).customerId, 7,
          reason: 'the new ticket defaults to the customer already on the '
              'table, so the cashier does not have to pick them again');
    });

    testWidgets(
        'while no ticket on the table has a customer, the new ticket starts '
        'as a walk-in', (tester) async {
      final container = await _pumpCard(
        tester,
        session: _sessionWithBillCustomer(null),
        tickets: const [],
        onOrderTap: (_) {},
        tableService: _FakeTableService(_table(id: 1, tableNumber: 'T1')),
        extraOverrides: [_newOrderButtonShown],
      );

      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pumpAndSettle();

      expect(container.read(cartProvider).tableId, 1);
      expect(container.read(cartProvider).customerId, isNull);
    });
  });

  group('+ New Order', () {
    testWidgets(
        'with an empty cart, attaches this table to the cart immediately '
        '(no confirmation needed)', (tester) async {
      final fakeTableService =
          _FakeTableService(_table(id: 1, tableNumber: 'T3'));
      final container = await _pumpCard(
        tester,
        session: _sessionWithThreeOrders(),
        tickets: [
          HeldOrder(id: 101, status: 'open'),
          HeldOrder(id: 102, status: 'open'),
          HeldOrder(id: 103, status: 'open'),
        ],
        onOrderTap: (_) {},
        tableService: fakeTableService,
        extraOverrides: [_newOrderButtonShown],
      );

      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing,
          reason: 'an empty cart has nothing to confirm discarding');
      expect(fakeTableService.searchCalls, ['T1']);
      expect(container.read(cartProvider).tableId, 1);
      expect(container.read(tableSelectionProvider)?.id, 1);
    });

    testWidgets(
        'with items already in the cart, asks for confirmation naming this '
        'table before touching anything', (tester) async {
      final fakeTableService =
          _FakeTableService(_table(id: 1, tableNumber: 'T1'));
      final container = await _pumpCard(
        tester,
        session: _sessionWithThreeOrders(),
        tickets: const [],
        onOrderTap: (_) {},
        tableService: fakeTableService,
        extraOverrides: [_newOrderButtonShown],
      );
      container.read(cartProvider.notifier).addItem(CartItem(
            id: 'walkin-item',
            product: Product.sample(),
            qty: 1,
            addedAt: DateTime.now().millisecondsSinceEpoch,
          ));
      await tester.pump();

      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pumpAndSettle();

      expect(find.text('Start a new order?'), findsOneWidget);
      expect(find.textContaining('T1'), findsWidgets);
      // Nothing touched yet — the cashier hasn't confirmed.
      expect(container.read(cartProvider).items, isNotEmpty);
      expect(container.read(cartProvider).tableId, isNull);
      expect(fakeTableService.searchCalls, isEmpty);
    });

    testWidgets('Cancel on the confirmation leaves the cart untouched',
        (tester) async {
      final fakeTableService =
          _FakeTableService(_table(id: 1, tableNumber: 'T1'));
      final container = await _pumpCard(
        tester,
        session: _sessionWithThreeOrders(),
        tickets: const [],
        onOrderTap: (_) {},
        tableService: fakeTableService,
        extraOverrides: [_newOrderButtonShown],
      );
      container.read(cartProvider.notifier).addItem(CartItem(
            id: 'walkin-item',
            product: Product.sample(),
            qty: 1,
            addedAt: DateTime.now().millisecondsSinceEpoch,
          ));
      await tester.pump();

      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(container.read(cartProvider).items, isNotEmpty);
      expect(container.read(cartProvider).tableId, isNull);
      expect(fakeTableService.searchCalls, isEmpty);
    });

    testWidgets(
        'Confirm on the confirmation clears the cart and attaches this table',
        (tester) async {
      final fakeTableService =
          _FakeTableService(_table(id: 1, tableNumber: 'T1'));
      final container = await _pumpCard(
        tester,
        session: _sessionWithThreeOrders(),
        tickets: const [],
        onOrderTap: (_) {},
        tableService: fakeTableService,
        extraOverrides: [_newOrderButtonShown],
      );
      container.read(cartProvider.notifier).addItem(CartItem(
            id: 'walkin-item',
            product: Product.sample(),
            qty: 1,
            addedAt: DateTime.now().millisecondsSinceEpoch,
          ));
      await tester.pump();

      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      expect(container.read(cartProvider).items, isEmpty);
      expect(container.read(cartProvider).tableId, 1);
      expect(container.read(tableSelectionProvider)?.id, 1);
    });
  });

  group('Print Bill exchange rate (no longer printed)', () {
    testWidgets(
        'a USD table bill preview no longer prints the exchange rate or the '
        'riel total (receipt_paper_view.dart: "EXCHANGE RATE - REMOVED")',
        (tester) async {
      await _pumpCard(
        tester,
        session: _sessionWithThreeOrders(), // $11.50 combined total
        tickets: [
          HeldOrder(id: 101, status: 'open'),
          HeldOrder(id: 102, status: 'open'),
          HeldOrder(id: 103, status: 'open'),
        ],
        onOrderTap: (_) {},
        extraOverrides: [
          companyProfileProvider
              .overrideWith((ref) async => <String, dynamic>{}),
          tenderCurrenciesProvider.overrideWith((ref) async => {
                'USD': const TenderCurrency(
                    code: 'USD', symbol: r'$', ratePerUsd: 1),
                'KHR': const TenderCurrency(
                    code: 'KHR', symbol: '៛', ratePerUsd: 4100),
              }),
        ],
      );

      await tester.tap(find.text('Print Bill'));
      await tester.pumpAndSettle();

      // The preview opened with the bill ...
      expect(find.text('Bill Preview'), findsOneWidget);
      expect(find.byType(ReceiptPaperView), findsOneWidget);
      // ... and the live rate still reaches its view model ($11.50 * 4,100 = 47,150 riel) - the values stay available - but the paper no
      // longer prints the rate block (a bare rate answers nothing; see "EXCHANGE RATE - REMOVED" in receipt_paper_view.dart).
      final receipt = tester.widget<BillPreviewScreen>(find.byType(BillPreviewScreen)).receipt;
      expect(receipt.isBill, isTrue);
      expect(receipt.showExchangeRate, isTrue);
      expect(receipt.exchangeRateKhr, 4100);
      expect(receipt.khrTotal, closeTo(47150, 0.01));
      expect(find.text('Exchange rate', findRichText: true), findsNothing);
    });
  });

  group('Move Table', () {
    RestaurantTable tableWith(int id, String number, String status,
            {bool active = true}) =>
        RestaurantTable(
          id: id,
          tableNumber: number,
          displayName: number,
          status: status,
          capacity: 4,
          isActive: active,
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        );

    final tables = [
      tableWith(1, 'T1', 'OCCUPIED'), // this session's own table
      tableWith(2, 'A2', 'AVAILABLE'),
      tableWith(3, 'A3', 'OCCUPIED'),
      tableWith(4, 'A4', 'RESERVED'),
      tableWith(5, 'A5', 'AVAILABLE', active: false),
      tableWith(6, 'A6', 'AVAILABLE'),
    ];

    Future<_FakeDiningSessionService> pump(WidgetTester tester,
        {VoidCallback? onMoved}) async {
      final service = _FakeDiningSessionService();
      await _pumpCard(
        tester,
        session: _sessionWithThreeOrders(),
        tickets: const [],
        onOrderTap: (_) {},
        diningSessionService: service,
        tableService: _ManyTablesService(tables),
        onMoved: onMoved,
      );
      return service;
    }

    testWidgets('the card has a Move Table button', (tester) async {
      await pump(tester);

      expect(find.text('Move Table'), findsOneWidget);
    });

    testWidgets('offers only free, active tables — never the current one',
        (tester) async {
      await pump(tester);

      await tester.tap(find.text('Move Table'));
      await tester.pumpAndSettle();

      expect(find.text('A2'), findsOneWidget);
      expect(find.text('A6'), findsOneWidget);
      expect(find.text('T1'), findsNothing, reason: 'its own table');
      expect(find.text('A3'), findsNothing, reason: 'occupied');
      expect(find.text('A4'), findsNothing, reason: 'reserved');
      expect(find.text('A5'), findsNothing, reason: 'inactive');
    });

    testWidgets('a table button turns green when the mouse hovers over it',
        (tester) async {
      await pump(tester);
      await tester.tap(find.text('Move Table'));
      await tester.pumpAndSettle();

      final button = find.ancestor(
          of: find.text('A2'), matching: find.byType(OutlinedButton));
      Color? textColor() =>
          tester.widget<Text>(find.text('A2')).style?.color ??
          DefaultTextStyle.of(tester.element(find.text('A2'))).style.color;

      final before = textColor();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(button));
      await tester.pumpAndSettle();

      // The button resolves its colours from its hover state.
      final style = tester.widget<OutlinedButton>(button).style!;
      expect(
        style.foregroundColor!.resolve({WidgetState.hovered}),
        PosTheme.primaryGreen,
      );
      expect(style.foregroundColor!.resolve(<WidgetState>{}), isNull);
      expect(
        style.side!.resolve({WidgetState.hovered})!.color,
        PosTheme.primaryGreen,
      );
      expect(before, isNot(PosTheme.primaryGreen));
    });

    testWidgets('picking a table moves the session and reports it',
        (tester) async {
      var moved = false;
      final service = await pump(tester, onMoved: () => moved = true);

      await tester.tap(find.text('Move Table'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('A2'));
      await tester.pumpAndSettle();

      expect(service.moveTableCalls, [(50, 2)]);
      expect(moved, isTrue);
      expect(find.text('Moved T1 to A2'), findsOneWidget);
    });

    testWidgets('cancelling moves nothing', (tester) async {
      var moved = false;
      final service = await pump(tester, onMoved: () => moved = true);

      await tester.tap(find.text('Move Table'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(service.moveTableCalls, isEmpty);
      expect(moved, isFalse);
    });

    testWidgets('a refusal from the server is shown and nothing is reported',
        (tester) async {
      var moved = false;
      final service = await pump(tester, onMoved: () => moved = true);
      service.moveTableError = 'Table A2 is already in use';

      await tester.tap(find.text('Move Table'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('A2'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Table A2 is already in use'), findsOneWidget);
      expect(moved, isFalse);
    });

    testWidgets('says so when no table is free', (tester) async {
      final service = _FakeDiningSessionService();
      await _pumpCard(
        tester,
        session: _sessionWithThreeOrders(),
        tickets: const [],
        onOrderTap: (_) {},
        diningSessionService: service,
        tableService: _ManyTablesService([tableWith(1, 'T1', 'OCCUPIED')]),
      );

      await tester.tap(find.text('Move Table'));
      await tester.pumpAndSettle();

      expect(find.text('No free tables available'), findsOneWidget);
    });
  });

  // The buttons of a table bill that have NO manager-approval path are hidden without their permission (the server refuses them too):
  // Credit = Pay Later (POS_REGISTER_PAY_LATER), Move Table (DINING_TICKETS_MOVE) and Send to Kitchen (DINING_KITCHEN_SEND).
  group('permission gating of the bill buttons', () {
    User holding(List<String> p) => User(id: 9, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: p);

    Future<void> pump(WidgetTester tester, User? user) => _pumpCard(
          tester,
          session: _sessionWithMixedSentStatus(),
          tickets: const [],
          onOrderTap: (_) {},
          extraOverrides: [currentUserProvider.overrideWithValue(user)],
        );

    final credit = find.byKey(const ValueKey('session-credit-button'));
    final move = find.byKey(const ValueKey('session-move-table-button'));
    final send = find.textContaining('Send to Kitchen');
    final pay = find.text('Pay Bill');

    testWidgets('Pay Later: a user who may pay but not pay later gets no Credit button, and Pay Bill takes the whole row', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1600, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await pump(tester, holding(['POS_REGISTER_VIEW', 'POS_REGISTER_SELL', 'POS_REGISTER_PAY', 'DINING_TICKETS_VIEW']));
      expect(credit, findsNothing);
      expect(find.text('Credit'), findsNothing);
      expect(pay, findsOneWidget);
      final payWidth = tester.getSize(find.ancestor(of: pay, matching: find.byType(FilledButton)).first).width;
      final cardWidth = tester.getSize(find.byType(Card).first).width;
      expect(payWidth, greaterThan(cardWidth * 0.6), reason: 'no empty hole where Credit was');
    });

    testWidgets('Pay Later: POS_REGISTER_PAY_LATER shows it; the purged POS_SALE does not', (tester) async {
      await pump(tester, holding(['POS_REGISTER_PAY_LATER']));
      expect(credit, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await pump(tester, holding(['PERM_POS_SALE']));
      expect(credit, findsNothing);
    });

    testWidgets('Pay Later: nobody signed in -> hidden', (tester) async {
      await pump(tester, null);
      expect(credit, findsNothing);
    });

    testWidgets('Move Table needs DINING_TICKETS_MOVE (the purged DINING_SESSION_MANAGE no longer)', (tester) async {
      await pump(tester, holding(['DINING_TICKETS_VIEW', 'POS_REGISTER_PAY_LATER']));
      expect(move, findsNothing);
      await tester.pumpWidget(const SizedBox());
      await pump(tester, holding(['DINING_TICKETS_MOVE']));
      expect(move, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await pump(tester, holding(['DINING_SESSION_MANAGE']));
      expect(move, findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Send to Kitchen needs DINING_KITCHEN_SEND (KITCHEN_OPERATE and POS_SALE no longer; the kitchen switch is on)', (tester) async {
      await pump(tester, holding(['DINING_TICKETS_VIEW', 'DINING_TICKETS_MOVE', 'POS_REGISTER_PAY_LATER']));
      expect(send, findsNothing);
      await tester.pumpWidget(const SizedBox());
      await pump(tester, holding(['DINING_KITCHEN_SEND']));
      expect(send, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      for (final p in ['KITCHEN_OPERATE', 'POS_SALE']) {
        await pump(tester, holding([p]));
        expect(send, findsNothing, reason: p);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('Pay Bill and Print Bill stay for a user with none of those (they are not what this gates)', (tester) async {
      await pump(tester, holding(['DINING_TICKETS_VIEW']));
      expect(pay, findsOneWidget);
      expect(find.byIcon(Icons.print_outlined), findsWidgets);
    });
  });
}
