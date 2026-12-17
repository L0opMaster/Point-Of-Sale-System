// The "customer" button on the payment screen of a single table's Pay Bill.
//
// A table's bill can be made of several tickets that each carry their own
// customer. Pay Bill starts from the FIRST ticket's customer
// (`DiningSessionOpenBill.customerId`); the button lets the cashier pick
// someone else, and that customer then overrides the customer of every
// ticket on the bill. Picking is optional. It is offered only on a single
// table's Pay Bill — a combined multi-table payment decides who is paying
// before this screen opens, and a walk-in sale has the cart's customer chip.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/customer_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/dining_session_models.dart';
import 'package:frontend_flutter_pos/features/pos/screens/payment_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/customer_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/dining_session_service.dart';

import 'test_l10n_helper.dart';

Customer _customer(int id, String name) => Customer(
      id: id,
      creditLimit: 0,
      creditBalance: 0,
      type: 'RETAIL',
      status: 'ACTIVE',
      nameEn: name,
      displayName: name,
    );

final _customers = {
  1: _customer(1, 'Alice First Ticket'),
  2: _customer(2, 'Bob Picked'),
  3: _customer(3, 'Carol Other'),
};

class _FakeCustomerService extends CustomerService {
  @override
  Future<List<Customer>> listCustomers({String query = ''}) async =>
      _customers.values.toList();

  @override
  Future<Customer?> getCustomer(int id) async => _customers[id];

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

class _UnusedApiService extends ApiService {}

/// Records what the payment screen sends for the session bill.
class _RecordingDiningSessionService extends DiningSessionService {
  _RecordingDiningSessionService() : super(_UnusedApiService());

  final List<({int sessionId, int? customerId})> payOpenBillCalls = [];
  final List<({int sessionId, int customerId})> creditOpenBillCalls = [];

  @override
  Future<SessionBillReceipt> payOpenBill(
    int sessionId,
    List<Map<String, dynamic>> payments, {
    int? customerId,
    int? redeemedRewardId,
  }) async {
    payOpenBillCalls.add((sessionId: sessionId, customerId: customerId));
    return SessionBillReceipt(
      billNumber: 'BILL-1',
      sessionId: sessionId,
      saleIds: const [101, 102],
      items: const [],
      tickets: const [],
      subtotal: 9,
      taxAmount: 0,
      grandTotal: 9,
      amountPaid: 9,
      changeAmount: 0,
      customerId: customerId,
    );
  }

  @override
  Future<List<DiningSession>> listOpen() async => [];

  @override
  Future<DiningSession> getById(int id) => throw UnimplementedError();

  @override
  Future<DiningSession?> getActive(int tableId) => throw UnimplementedError();

  @override
  Future<SessionCreditReceipt> creditOpenBill(int sessionId,
      {required int customerId,
      String? dueDate,
      String? expiresAt,
      String? notes}) async {
    creditOpenBillCalls.add((sessionId: sessionId, customerId: customerId));
    return SessionCreditReceipt(
      billNumber: 'BILL-C1',
      sessionId: sessionId,
      saleIds: const [101, 102],
      items: const [],
      tickets: const [],
      subtotal: 9,
      taxAmount: 0,
      grandTotal: 9,
      customerId: customerId,
      creditAmount: 9,
    );
  }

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

  @override
  Future<int> sendToKitchen(int sessionId) => throw UnimplementedError();
}

final _buttonFinder =
    find.byKey(const ValueKey('payment-session-customer-button'));

Future<_RecordingDiningSessionService> _pumpPaymentScreen(
  WidgetTester tester, {
  int? sessionId,
  List<int>? sessionIds,
  int? customerId,
  bool customerLocked = false,
}) async {
  // Two-column layout overflows the default small test surface.
  tester.view.physicalSize = const Size(1600, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final sessions = _RecordingDiningSessionService();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currencyCodeProvider.overrideWith((ref) async => 'USD'),
        // "Pay Later" is only offered to a user who may sell on credit
        currentUserProvider.overrideWithValue(const User(
            id: 1, email: 'c@k', fullName: 'C', roles: ['CASHIER'], permissions: ['POS_REGISTER_PAY_LATER'])),
        customerServiceProvider.overrideWithValue(_FakeCustomerService()),
        diningSessionServiceProvider.overrideWithValue(sessions),
      ],
      child: MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: PaymentScreen(
          total: 9,
          sessionId: sessionId,
          sessionIds: sessionIds,
          customerId: customerId,
          customerLocked: customerLocked,
          waitingNumber: 0,
          sessionItems: const [],
          sessionSubtotal: 9,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return sessions;
}

Future<void> _openPickerAndPick(WidgetTester tester, String name) async {
  await tester.tap(_buttonFinder);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(find.text(name));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('where the button is offered', () {
    testWidgets('a single table\'s Pay Bill shows the first ticket\'s customer',
        (tester) async {
      await _pumpPaymentScreen(tester, sessionId: 50, customerId: 1);

      expect(_buttonFinder, findsOneWidget);
      expect(
          find.descendant(
              of: _buttonFinder, matching: find.text('Alice First Ticket')),
          findsOneWidget);
    });

    testWidgets('with no customer on any ticket it invites you to select one',
        (tester) async {
      await _pumpPaymentScreen(tester, sessionId: 50);

      expect(_buttonFinder, findsOneWidget);
      expect(
          find.descendant(
              of: _buttonFinder, matching: find.text('Select customer')),
          findsOneWidget);
    });

    testWidgets('a combined multi-table payment does not offer it',
        (tester) async {
      await _pumpPaymentScreen(tester, sessionIds: [50, 51], customerId: 1);

      expect(_buttonFinder, findsNothing);
    });

    testWidgets(
        'a table\'s Credit (customer already chosen up front) does not offer it',
        (tester) async {
      await _pumpPaymentScreen(tester,
          sessionId: 50, customerId: 1, customerLocked: true);

      expect(_buttonFinder, findsNothing);
    });

    testWidgets('a walk-in sale (not a table bill) does not offer it',
        (tester) async {
      await _pumpPaymentScreen(tester, customerId: 1);

      expect(_buttonFinder, findsNothing);
    });
  });

  group('picking a customer', () {
    testWidgets('replaces the customer shown, and offers no walk-in option',
        (tester) async {
      await _pumpPaymentScreen(tester, sessionId: 50, customerId: 1);

      await tester.tap(_buttonFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // The picker is open — a customer already on a ticket can be replaced,
      // not removed, so "Walk-in (no customer)" isn't offered.
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Walk-in (no customer)'), findsNothing);
      expect(find.text('Bob Picked'), findsOneWidget);

      await tester.tap(find.text('Bob Picked'));
      await tester.pump();
      // Let the dialog's closing animation finish.
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(AlertDialog), findsNothing);
      expect(
          find.descendant(of: _buttonFinder, matching: find.text('Bob Picked')),
          findsOneWidget);
      expect(
          find.descendant(
              of: _buttonFinder, matching: find.text('Alice First Ticket')),
          findsNothing);
    });

    testWidgets('cancelling the picker leaves the customer as it was',
        (tester) async {
      await _pumpPaymentScreen(tester, sessionId: 50, customerId: 1);

      await tester.tap(_buttonFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
          find.descendant(
              of: _buttonFinder, matching: find.text('Alice First Ticket')),
          findsOneWidget);
    });

    testWidgets('the picker can choose a customer when no ticket had one',
        (tester) async {
      await _pumpPaymentScreen(tester, sessionId: 50);

      await _openPickerAndPick(tester, 'Carol Other');

      expect(
          find.descendant(
              of: _buttonFinder, matching: find.text('Carol Other')),
          findsOneWidget);
    });
  });

  group('what the payment sends', () {
    testWidgets(
        'paying without picking anyone sends the first ticket\'s customer, as '
        'before', (tester) async {
      final sessions =
          await _pumpPaymentScreen(tester, sessionId: 50, customerId: 1);

      await tester.tap(find.text('Pay Full Amount'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(sessions.payOpenBillCalls, hasLength(1));
      expect(sessions.payOpenBillCalls.single.sessionId, 50);
      expect(sessions.payOpenBillCalls.single.customerId, 1);
    });

    testWidgets('paying after picking sends the PICKED customer instead',
        (tester) async {
      final sessions =
          await _pumpPaymentScreen(tester, sessionId: 50, customerId: 1);

      await _openPickerAndPick(tester, 'Bob Picked');
      await tester.tap(find.text('Pay Full Amount'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(sessions.payOpenBillCalls, hasLength(1));
      expect(sessions.payOpenBillCalls.single.customerId, 2,
          reason: 'the picked customer overrides the first ticket\'s');
    });

    testWidgets('picking twice keeps only the last pick', (tester) async {
      final sessions =
          await _pumpPaymentScreen(tester, sessionId: 50, customerId: 1);

      await _openPickerAndPick(tester, 'Bob Picked');
      await _openPickerAndPick(tester, 'Carol Other');
      await tester.tap(find.text('Pay Full Amount'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(sessions.payOpenBillCalls.single.customerId, 3);
    });

    testWidgets(
        'Pay Later charges the PICKED customer, not the first ticket\'s',
        (tester) async {
      final sessions =
          await _pumpPaymentScreen(tester, sessionId: 50, customerId: 1);

      await _openPickerAndPick(tester, 'Bob Picked');
      await tester.tap(find.text('Pay Later / Credit'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Create Credit Sale'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(sessions.payOpenBillCalls, isEmpty);
      expect(sessions.creditOpenBillCalls, hasLength(1));
      expect(sessions.creditOpenBillCalls.single.customerId, 2);
    });

    testWidgets(
        'Pay Later after picking works even when no ticket had a customer',
        (tester) async {
      final sessions = await _pumpPaymentScreen(tester, sessionId: 50);

      await _openPickerAndPick(tester, 'Carol Other');
      await tester.tap(find.text('Pay Later / Credit'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Create Credit Sale'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(sessions.creditOpenBillCalls.single.customerId, 3);
    });

    testWidgets('a table\'s Credit entry keeps the customer chosen up front',
        (tester) async {
      final sessions = await _pumpPaymentScreen(tester,
          sessionId: 50, customerId: 3, customerLocked: true);

      await tester.tap(find.text('Pay Later / Credit'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Create Credit Sale'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(sessions.creditOpenBillCalls.single.customerId, 3);
    });

    testWidgets('a pick made when no ticket had a customer is what gets sent',
        (tester) async {
      final sessions = await _pumpPaymentScreen(tester, sessionId: 50);

      await _openPickerAndPick(tester, 'Bob Picked');
      await tester.tap(find.text('Pay Full Amount'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(sessions.payOpenBillCalls.single.customerId, 2);
    });
  });
}
