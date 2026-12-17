import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/approval_coordinator.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/dining_session_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/held_ticket_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/table_selection_provider.dart';
import 'package:frontend_flutter_pos/features/pos/screens/open_ticket_page.dart';
import 'package:frontend_flutter_pos/features/pos/screens/receipts_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/dining_session_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/held_ticket_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/sale_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/waiting_number_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/role_permissions.dart';
import 'test_l10n_helper.dart';

final _l10n = AppLocalizationsEn();

User _user(String role, [List<String>? permissions]) => User(
      id: 2,
      email: '${role.toLowerCase()}@k',
      fullName: role,
      roles: [role],
      permissions: permissions ?? kRolePermissions[role],
    );

class _NoopCart extends CartService {
  @override
  Future<void> clearCart() async {}
  @override
  Future<List<CartItem>> getCartItems() async => <CartItem>[];
  @override
  Future<void> removeCartItem(String id) async {}
  @override
  Future<void> saveCartItems(List<CartItem> items) async {}
}

class _NoDining extends DiningSessionService {
  _NoDining() : super(ApiService());
  @override
  Future<List<DiningSession>> listOpen() async => <DiningSession>[];
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

/// Two held tickets: #300 was sent to the kitchen (the server says deleting it needs approval), #301 was never sent.
class _Tickets extends HeldTicketService {
  _Tickets() : super(ApiService(), _NoopCart());

  final List<({String id, String? reason, String? token})> voids = [];
  Object? failFirstWith;

  @override
  Future<List<Map<String, dynamic>>> fetchHeldTickets() async => [
        {'id': 300, 'status': 'HOLD', 'cart': <dynamic>[], 'total': 20.0, 'voidNeedsApproval': true},
        {'id': 301, 'status': 'HOLD', 'cart': <dynamic>[], 'total': 5.0, 'voidNeedsApproval': false},
      ];
  @override
  Future<Map<String, dynamic>?> holdTicket({required Map<String, dynamic> ticketData}) async => null;
  @override
  Future<bool> releaseTicket({required String ticketId}) async => true;
  @override
  Future<Map<String, dynamic>?> releaseInProgressTicket({required String ticketId, String? reason}) async => null;
  @override
  Future<bool> voidTicket({required String ticketId, String? reason, String? approvalToken}) async {
    if (failFirstWith != null) {
      final e = failFirstWith!;
      failFirstWith = null;
      throw e;
    }
    voids.add((id: ticketId, reason: reason, token: approvalToken));
    return true;
  }
}

Future<void> _pumpTickets(WidgetTester tester, _Tickets service, User user) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1400, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      heldTicketServiceProvider.overrideWithValue(service),
      diningSessionServiceProvider.overrideWithValue(_NoDining()),
      currentUserProvider.overrideWithValue(user),
    ],
    child: const MaterialApp(
      locale: Locale('en'),
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: OpenTicketPage(),
    ),
  ));
  await tester.pumpAndSettle();
}

/// The delete button of the ticket card showing [number] (#300 / #301).
Finder _deleteFor(String number) {
  final card = find.ancestor(of: find.textContaining(number), matching: find.byType(Card)).first;
  return find.descendant(of: card, matching: find.byTooltip('Delete'));
}

void main() {
  tearDown(() => ApprovalCoordinator.prompt = null);

  group('deleting a held ticket', () {
    testWidgets('a ticket never sent to the kitchen is deleted at once: no reason, no approval', (tester) async {
      var asked = 0;
      ApprovalCoordinator.prompt = (r) async {
        asked++;
        return 't';
      };
      final service = _Tickets();
      await _pumpTickets(tester, service, _user('CASHIER'));
      await tester.tap(_deleteFor('301'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('void-reason-dialog')), findsNothing);
      expect(asked, 0);
      expect(service.voids.single.id, '301');
      expect(service.voids.single.reason, isNull);
      expect(service.voids.single.token, isNull);
    });

    testWidgets('a ticket sent to the kitchen asks why, then a manager - and sends both', (tester) async {
      final asked = <ApprovalRequest>[];
      ApprovalCoordinator.prompt = (r) async {
        asked.add(r);
        return 'tok-1';
      };
      final service = _Tickets();
      await _pumpTickets(tester, service, _user('CASHIER'));
      await tester.tap(_deleteFor('300'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('void-reason-dialog')), findsOneWidget);
      expect(find.text(_l10n.voidTicketReasonTitle), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('void-reason-field')), 'customer left');
      await tester.tap(find.byKey(const ValueKey('void-reason-confirm')));
      await tester.pumpAndSettle();
      expect(asked.single.actionType, 'VOID_SALE');
      expect(asked.single.targetId, 300);
      expect(asked.single.amount, 20.0);
      expect(service.voids.single, (id: '300', reason: 'customer left', token: 'tok-1'));
    });

    testWidgets('the reason cannot be left empty', (tester) async {
      final service = _Tickets();
      await _pumpTickets(tester, service, _user('CASHIER'));
      await tester.tap(_deleteFor('300'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('void-reason-confirm')));
      await tester.pumpAndSettle();
      expect(find.text(_l10n.voidReasonRequired), findsOneWidget);
      expect(service.voids, isEmpty);
    });

    testWidgets('cancelling the reason dialog deletes nothing', (tester) async {
      final service = _Tickets();
      await _pumpTickets(tester, service, _user('CASHIER'));
      await tester.tap(_deleteFor('300'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('void-reason-cancel')));
      await tester.pumpAndSettle();
      expect(service.voids, isEmpty);
    });

    testWidgets('cancelling the manager approval deletes nothing', (tester) async {
      ApprovalCoordinator.prompt = (r) async => null;
      final service = _Tickets();
      await _pumpTickets(tester, service, _user('CASHIER'));
      await tester.tap(_deleteFor('300'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('void-reason-field')), 'x');
      await tester.tap(find.byKey(const ValueKey('void-reason-confirm')));
      await tester.pumpAndSettle();
      expect(service.voids, isEmpty);
      expect(find.text(_l10n.approvalCancelled), findsOneWidget);
    });

    testWidgets('a holder of VOID_SALE gives a reason but is not asked for an approval', (tester) async {
      var asked = 0;
      ApprovalCoordinator.prompt = (r) async {
        asked++;
        return 't';
      };
      final service = _Tickets();
      await _pumpTickets(tester, service, _user('MANAGER'));
      await tester.tap(_deleteFor('300'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('void-reason-field')), 'duplicate order');
      await tester.tap(find.byKey(const ValueKey('void-reason-confirm')));
      await tester.pumpAndSettle();
      expect(asked, 0);
      expect(service.voids.single, (id: '300', reason: 'duplicate order', token: null));
    });

    testWidgets('if the server still asks (403 APPROVAL_REQUIRED), the dialog opens for exactly what it names and the call is repeated', (tester) async {
      final asked = <ApprovalRequest>[];
      ApprovalCoordinator.prompt = (r) async {
        asked.add(r);
        return 'tok-r';
      };
      final service = _Tickets()
        ..failFirstWith = ApiException('needs approval', statusCode: 403, code: 'APPROVAL_REQUIRED', actionType: 'VOID_SALE', targetId: 301, amount: 5);
      await _pumpTickets(tester, service, _user('CASHIER'));
      await tester.tap(_deleteFor('301'));
      await tester.pumpAndSettle();
      expect(asked.single.targetId, 301);
      expect(service.voids.single.token, 'tok-r');
    });
  });

  group('holding a ticket with a discount', () {
    ProviderContainer container(_Capturing service, User user, {StorePolicy policy = const StorePolicy(discountLimitPercent: 10)}) {
      final c = ProviderContainer(overrides: [
        cartProvider.overrideWith((ref) => CartNotifier(_NoopCart(), WaitingNumberService(), ref)),
        heldTicketServiceProvider.overrideWithValue(service),
        tableSelectionProvider.overrideWith((ref) => TableSelectionNotifier.withValue(null)),
        currentUserProvider.overrideWithValue(user),
        storePolicyProvider.overrideWith((ref) => policy),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    CartItem item() => CartItem(
          id: 'i1',
          product: Product.sample().copyWith(price: 100),
          qty: 1,
          addedAt: DateTime.now().millisecondsSinceEpoch,
        );

    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('a discount over the store limit asks a manager first and sends the token with the hold', () async {
      final asked = <ApprovalRequest>[];
      ApprovalCoordinator.prompt = (r) async {
        asked.add(r);
        return 'tok-hold';
      };
      final service = _Capturing();
      final c = container(service, _user('CASHIER'));
      await c.read(cartProvider.notifier).addItem(item());
      c.read(cartProvider.notifier).applyDiscount(50);
      final id = await c.read(heldTicketProvider.notifier).holdCurrentCart(c.read(cartProvider).items);
      expect(id, isNotNull);
      expect(asked.single.actionType, 'DISCOUNT_OVER_LIMIT');
      expect(asked.single.amount, 50.0);
      expect(service.holds.single['approvalTokens'], ['tok-hold']);
    });

    test('a discount within the limit is held without asking anyone', () async {
      var asked = 0;
      ApprovalCoordinator.prompt = (r) async {
        asked++;
        return 't';
      };
      final service = _Capturing();
      final c = container(service, _user('CASHIER'));
      await c.read(cartProvider.notifier).addItem(item());
      c.read(cartProvider.notifier).applyDiscount(10);
      await c.read(heldTicketProvider.notifier).holdCurrentCart(c.read(cartProvider).items);
      expect(asked, 0);
      expect(service.holds.single.containsKey('approvalTokens'), isFalse);
    });

    test('a manager (DISCOUNT_OVER_LIMIT) holds any discount without being asked', () async {
      var asked = 0;
      ApprovalCoordinator.prompt = (r) async {
        asked++;
        return 't';
      };
      final service = _Capturing();
      final c = container(service, _user('MANAGER'));
      await c.read(cartProvider.notifier).addItem(item());
      c.read(cartProvider.notifier).applyDiscount(60);
      await c.read(heldTicketProvider.notifier).holdCurrentCart(c.read(cartProvider).items);
      expect(asked, 0);
    });

    test('cancelling the approval holds nothing and keeps the cart', () async {
      ApprovalCoordinator.prompt = (r) async => null;
      final service = _Capturing();
      final c = container(service, _user('CASHIER'));
      await c.read(cartProvider.notifier).addItem(item());
      c.read(cartProvider.notifier).applyDiscount(50);
      final id = await c.read(heldTicketProvider.notifier).holdCurrentCart(c.read(cartProvider).items);
      expect(id, isNull);
      expect(service.holds, isEmpty);
      expect(c.read(cartProvider).items, hasLength(1));
    });

    test('the server may still ask (403 naming the discount): the dialog opens and the hold is repeated with the token', () async {
      final asked = <ApprovalRequest>[];
      ApprovalCoordinator.prompt = (r) async {
        asked.add(r);
        return 'tok-2';
      };
      final service = _Capturing()
        ..failFirstWith = ApiException('over limit', statusCode: 403, code: 'APPROVAL_REQUIRED', actionType: 'DISCOUNT_OVER_LIMIT', amount: 8);
      final c = container(service, _user('CASHIER'));
      await c.read(cartProvider.notifier).addItem(item());
      c.read(cartProvider.notifier).applyDiscount(5);
      await c.read(heldTicketProvider.notifier).holdCurrentCart(c.read(cartProvider).items);
      expect(asked.single.amount, 8.0);
      expect(service.holds.single['approvalTokens'], ['tok-2']);
    });
  });

  group('void on the receipt of a completed sale', () {
    Future<_Sales> pumpReceipts(WidgetTester tester, User user) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1600, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final sales = _Sales();
      await tester.pumpWidget(ProviderScope(
        overrides: [saleServiceProvider.overrideWithValue(sales), currentUserProvider.overrideWithValue(user)],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: ReceiptsScreen(),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SR-1'));
      await tester.pumpAndSettle();
      return sales;
    }

    testWidgets('a paid receipt offers Void; a cashier gives a reason, a manager approves, the sale is voided', (tester) async {
      final asked = <ApprovalRequest>[];
      ApprovalCoordinator.prompt = (r) async {
        asked.add(r);
        return 'tok-void';
      };
      final sales = await pumpReceipts(tester, _user('CASHIER'));
      expect(find.byKey(const ValueKey('receipt-void')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('receipt-void')));
      await tester.pumpAndSettle();
      expect(find.text(_l10n.receiptsScreenVoidTitle), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('void-reason-field')), 'wrong customer');
      await tester.tap(find.byKey(const ValueKey('void-reason-confirm')));
      await tester.pumpAndSettle();
      expect(asked.single.actionType, 'VOID_SALE');
      expect(asked.single.targetId, 1);
      expect(asked.single.amount, 30.0);
      expect(sales.voided.single, (id: 1, reason: 'wrong customer', token: 'tok-void'));
    });

    testWidgets('a holder of VOID_SALE is not asked for an approval, but still gives a reason', (tester) async {
      var asked = 0;
      ApprovalCoordinator.prompt = (r) async {
        asked++;
        return 't';
      };
      final sales = await pumpReceipts(tester, _user('MANAGER'));
      await tester.tap(find.byKey(const ValueKey('receipt-void')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('void-reason-confirm')));
      await tester.pumpAndSettle();
      expect(find.text(_l10n.voidReasonRequired), findsOneWidget, reason: 'the reason is required');
      await tester.enterText(find.byKey(const ValueKey('void-reason-field')), 'manager void');
      await tester.tap(find.byKey(const ValueKey('void-reason-confirm')));
      await tester.pumpAndSettle();
      expect(asked, 0);
      expect(sales.voided.single, (id: 1, reason: 'manager void', token: null));
    });

    testWidgets('cancelling the approval voids nothing', (tester) async {
      ApprovalCoordinator.prompt = (r) async => null;
      final sales = await pumpReceipts(tester, _user('CASHIER'));
      await tester.tap(find.byKey(const ValueKey('receipt-void')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('void-reason-field')), 'x');
      await tester.tap(find.byKey(const ValueKey('void-reason-confirm')));
      await tester.pumpAndSettle();
      expect(sales.voided, isEmpty);
    });
  });
}

class _Capturing extends HeldTicketService {
  _Capturing() : super(ApiService(), _NoopCart());
  final List<Map<String, dynamic>> holds = [];
  Object? failFirstWith;
  @override
  Future<List<Map<String, dynamic>>> fetchHeldTickets() async => [];
  @override
  Future<bool> releaseTicket({required String ticketId}) async => true;
  @override
  Future<Map<String, dynamic>?> releaseInProgressTicket({required String ticketId, String? reason}) async => null;
  @override
  Future<Map<String, dynamic>?> holdTicket({required Map<String, dynamic> ticketData}) async {
    if (failFirstWith != null) {
      final e = failFirstWith!;
      failFirstWith = null;
      throw e;
    }
    holds.add(Map<String, dynamic>.from(ticketData));
    return {'id': 900 + holds.length};
  }
}

class _Sales extends SaleService {
  _Sales() : super(ApiService());
  final List<({int id, String? reason, String? token})> voided = [];

  @override
  Future<List<SaleResponse>> getActiveShiftSales({String status = 'PAID', int? page, int? size}) async => [
        SaleResponse(id: 1, invoiceNumber: 'SR-1', status: 'PAID', grandTotal: 30, paidAmount: 30),
      ];
  @override
  Future<List<SaleResponse>> listSales({String? query, String? status, DateTime? dateFrom, DateTime? dateTo}) async => [
        SaleResponse(id: 1, invoiceNumber: 'SR-1', status: 'PAID', grandTotal: 30, paidAmount: 30),
      ];
  @override
  Future<Map<String, dynamic>> getReceipt(int saleId) async => {
        'saleId': saleId,
        'saleNumber': 'SR-1',
        'status': voided.isEmpty ? 'PAID' : 'REFUNDED',
        'total': 30.0,
        'paidAmount': 30.0,
        'lines': <dynamic>[],
        'payments': <dynamic>[],
      };
  @override
  Future<SaleResponse> voidSale(int saleId, {String? reason, String? approvalToken}) async {
    voided.add((id: saleId, reason: reason, token: approvalToken));
    return SaleResponse(id: saleId, status: 'REFUNDED', grandTotal: 30, paidAmount: 0);
  }
}
