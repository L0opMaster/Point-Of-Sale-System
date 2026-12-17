// POS Register & Receipts permissions in the UI (RBAC refactor step 3.3):
//  - the cashier's payment methods come from the paged `/api/settings/payment-methods` answer (not the hard-coded fallback),
//  - the approval rules accept the new POS_REGISTER_* / POS_RECEIPTS_* permission OR the legacy one,
//  - what has NO manager-approval path is hidden without its permission: Pay Later, the store switcher of Receipts ("view all stores"),
//    reprinting an old receipt - while void / refund / discount stay visible (their approval dialog is the way in).
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/models/permitted_store.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/company_provider.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/providers/my_stores_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/approval_coordinator.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_pos/features/pos/screens/drawer_shell.dart';
import 'package:frontend_flutter_pos/features/pos/screens/payment_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/receipts_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/sale_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_l10n_helper.dart';

final _l10n = AppLocalizationsEn();

User _user(List<String> permissions, {List<String> roles = const ['X']}) =>
    User(id: 1, email: 'u@k', fullName: 'U', roles: roles, permissions: permissions);

/// Records the path and the query of each GET and answers with [response].
class _ApiStub extends ApiService {
  _ApiStub(this.response);
  final Object? response;
  final List<(String, Map<String, dynamic>?)> gets = [];

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async {
    gets.add((path, queryParameters));
    final r = response;
    if (r is Exception) throw r;
    return r as T;
  }
}

void main() {
  group('payment methods: the endpoint is paged, the cashier must get the real list', () {
    final page = {
      'content': [
        {'id': 11, 'code': 'CASH', 'name': 'Cash', 'cash': true, 'active': true},
        {'id': 12, 'code': 'ABA', 'name': 'ABA Pay QR', 'cash': false, 'active': true},
      ],
      'totalElements': 2,
    };

    test('reads `content` of the paged object, not a bare list', () async {
      final api = _ApiStub(page);
      final methods = await SaleService(api).getPaymentMethods();
      expect(methods.map((m) => m.code), ['CASH', 'ABA']);
      expect(methods.map((m) => m.name), ['Cash', 'ABA Pay QR']);
      expect(methods.first.isCash, isTrue);
      expect(methods.map((m) => m.id), [11, 12], reason: 'the server\'s ids, not the fallback\'s 1..n');
    });

    test('asks for the active methods only, with room for all of them', () async {
      final api = _ApiStub(page);
      await SaleService(api).getPaymentMethods();
      expect(api.gets.single.$1, '/api/settings/payment-methods');
      expect(api.gets.single.$2, {'active': true, 'size': 100});
    });

    test('still understands a bare list', () async {
      final methods = await SaleService(_ApiStub([
        {'id': 5, 'code': 'WING', 'name': 'Wing', 'active': true},
      ])).getPaymentMethods();
      expect(methods.single.code, 'WING');
    });

    test('an answer that is neither (or a failed request) falls back to the built-in methods', () async {
      for (final response in <Object?>[<String, dynamic>{'message': 'x'}, 'nonsense', Exception('403')]) {
        final methods = await SaleService(_ApiStub(response)).getPaymentMethods();
        expect(methods.map((m) => m.code), containsAll(['CASH', 'CARD', 'KHQR']), reason: '$response');
        expect(methods.first.id, 1, reason: 'the fallback list');
      }
    });
  });

  group('approval rules: new permission OR the legacy one', () {
    const policy = StorePolicy(discountLimitPercent: 10, refundApprovalLimit: 50);

    test('void needs approval only without POS_RECEIPTS_VOID / VOID_SALE', () {
      expect(ApprovalRules.voidNeedsApproval(_user(['POS_RECEIPTS_VOID'])), isFalse);
      expect(ApprovalRules.voidNeedsApproval(_user(['VOID_SALE'])), isFalse);
      expect(ApprovalRules.voidNeedsApproval(_user(['PERM_POS_RECEIPTS_VOID'])), isFalse);
      expect(ApprovalRules.voidNeedsApproval(_user(['POS_RECEIPTS_RESTORE', 'POS_RECEIPTS_REFUND'])), isTrue);
      expect(ApprovalRules.voidNeedsApproval(null), isTrue);
    });

    test('refund: holding POS_RECEIPTS_REFUND or POS_REFUND is the right; the limit still applies', () {
      for (final p in ['POS_RECEIPTS_REFUND', 'POS_REFUND']) {
        final u = _user([p]);
        expect(ApprovalRules.holdsRefundRight(u), isTrue, reason: p);
        expect(ApprovalRules.refundNeedsApproval(u, policy, 50), isFalse, reason: p);
        expect(ApprovalRules.refundNeedsApproval(u, policy, 50.5), isTrue, reason: p);
      }
      // approving ANOTHER user's refund is a different permission and does not give the right to refund
      final approverOnly = _user(['POS_RECEIPTS_REFUND_APPROVE']);
      expect(ApprovalRules.holdsRefundRight(approverOnly), isFalse);
      expect(ApprovalRules.refundNeedsApproval(approverOnly), isTrue);
    });

    test('discount: POS_REGISTER_DISCOUNT / DISCOUNT_APPLY within the limit; the over-limit permission (either name) skips approval', () {
      for (final p in ['POS_REGISTER_DISCOUNT', 'DISCOUNT_APPLY']) {
        final u = _user([p]);
        expect(ApprovalRules.discountNeedsApproval(u, policy, 10, 100), isFalse, reason: '$p within 10%');
        expect(ApprovalRules.discountNeedsApproval(u, policy, 11, 100), isTrue, reason: '$p above 10%');
      }
      for (final p in ['POS_REGISTER_DISCOUNT_OVER_LIMIT', 'DISCOUNT_OVER_LIMIT']) {
        expect(ApprovalRules.discountNeedsApproval(_user([p]), policy, 80, 100), isFalse, reason: p);
      }
      expect(ApprovalRules.discountNeedsApproval(_user(['POS_REGISTER_SELL']), policy, 1, 100), isTrue, reason: 'no discount right at all');
    });
  });

  group('Pay Later (Register): hidden without POS_REGISTER_PAY_LATER (the purged POS_SALE no longer shows it)', () {
    Future<void> pump(WidgetTester tester, User? user) async {
      tester.view.physicalSize = const Size(1600, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          currencyCodeProvider.overrideWith((ref) async => 'USD'),
          currentUserProvider.overrideWithValue(user),
        ],
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: const PaymentScreen(total: 7, waitingNumber: 1),
        ),
      ));
      await tester.pumpAndSettle();
    }

    final payLater = find.text(_l10n.paymentScreenPayLater);

    testWidgets('a user with POS_REGISTER_PAY_LATER sees it', (tester) async {
      await pump(tester, _user(['POS_REGISTER_VIEW', 'POS_REGISTER_PAY', 'POS_REGISTER_PAY_LATER']));
      expect(payLater, findsOneWidget);
    });

    testWidgets('a user with only the purged POS_SALE no longer sees it', (tester) async {
      await pump(tester, _user(['POS_SALE']));
      expect(payLater, findsNothing);
    });

    testWidgets('a user who may pay but not pay later does not see it, and the other payment actions stay', (tester) async {
      await pump(tester, _user(['POS_REGISTER_VIEW', 'POS_REGISTER_SELL', 'POS_REGISTER_PAY']));
      expect(payLater, findsNothing);
      expect(find.widgetWithText(ElevatedButton, 'Pay Full Amount'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Split Payment'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Charge Cash'), findsOneWidget);
    });

    testWidgets('nobody signed in: hidden', (tester) async {
      await pump(tester, null);
      expect(payLater, findsNothing);
    });
  });

  group('Receipts: reprinting an old receipt needs POS_RECEIPTS_REPRINT_ANY (REPORTS_VIEW no longer)', () {
    final yesterday = DateTime.now().subtract(const Duration(days: 2)).toIso8601String();
    final today = DateTime.now().toIso8601String();

    Widget screen(List<String> permissions) => ProviderScope(
          overrides: [
            saleServiceProvider.overrideWithValue(_FakeSales(today: today, old: yesterday)),
            currentUserProvider.overrideWithValue(_user(permissions)),
          ],
          child: MaterialApp(
            localizationsDelegates: testLocalizationsDelegates,
            supportedLocales: testSupportedLocales,
            home: const ReceiptsScreen(),
          ),
        );

    Finder printButtons() => find.byTooltip(_l10n.receiptsScreenPrintReceipt);

    Future<void> showAll(WidgetTester tester) async {
      await tester.tap(find.descendant(of: find.byType(SegmentedButton<bool>), matching: find.text(_l10n.commonAll)));
      await tester.pumpAndSettle();
    }

    testWidgets('the current shift list: every receipt can be printed, whatever its date', (tester) async {
      await tester.pumpWidget(screen(['POS_RECEIPTS_VIEW', 'POS_REGISTER_SELL']));
      await tester.pumpAndSettle();
      expect(find.text('SR-TODAY'), findsOneWidget);
      expect(find.text('SR-OLD'), findsOneWidget);
      expect(printButtons(), findsNWidgets(2));
    });

    testWidgets('"All": a cashier can print today\'s receipt but not the old one', (tester) async {
      await tester.pumpWidget(screen(['POS_RECEIPTS_VIEW', 'POS_REGISTER_SELL']));
      await tester.pumpAndSettle();
      await showAll(tester);
      expect(find.text('SR-TODAY'), findsOneWidget);
      expect(find.text('SR-OLD'), findsOneWidget, reason: 'the receipt is still listed and readable');
      expect(printButtons(), findsOneWidget);
      // the one print button belongs to today's row
      expect(find.descendant(of: find.ancestor(of: find.text('SR-TODAY'), matching: find.byType(Card)).first, matching: printButtons()), findsOneWidget);
      expect(find.descendant(of: find.ancestor(of: find.text('SR-OLD'), matching: find.byType(Card)).first, matching: printButtons()), findsNothing);
    });

    testWidgets('"All": POS_RECEIPTS_REPRINT_ANY prints any date; REPORTS_VIEW does not', (tester) async {
      await tester.pumpWidget(screen(['POS_RECEIPTS_VIEW', 'POS_RECEIPTS_REPRINT_ANY']));
      await tester.pumpAndSettle();
      await showAll(tester);
      expect(printButtons(), findsNWidgets(2));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(screen(['POS_RECEIPTS_VIEW', 'REPORTS_VIEW']));
      await tester.pumpAndSettle();
      await showAll(tester);
      expect(printButtons(), findsOneWidget, reason: 'REPORTS_VIEW was purged');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the receipt on screen: a cashier gets no print / PDF / e-mail menu for an old one, but does for today\'s', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(screen(['POS_RECEIPTS_VIEW', 'POS_REGISTER_SELL']));
      await tester.pumpAndSettle();
      await showAll(tester);

      await tester.tap(find.text('SR-OLD'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.more_horiz), findsNothing);

      await tester.tap(find.text('SR-TODAY'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.more_horiz), findsOneWidget);
    });

    testWidgets('Void and Refund stay visible to a user without those rights (the manager-approval dialog is their way in)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(screen(['POS_RECEIPTS_VIEW']));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SR-TODAY'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('receipt-void')), findsOneWidget);
      expect(find.text(_l10n.receiptsScreenRefund), findsOneWidget);
    });
  });

  group('Receipts: the store switcher ("view all stores") needs POS_RECEIPTS_VIEW_ALL', () {
    const stores = [PermittedStore(id: 1, name: 'Store 1'), PermittedStore(id: 2, name: 'Store 2')];

    Future<void> pump(WidgetTester tester, List<String> permissions, String route) async {
      SharedPreferences.setMockInitialValues({});
      StoreScopedReads.reset();
      addTearDown(StoreScopedReads.reset);
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(overrides: [
        companyProfileProvider.overrideWith((ref) async => {}),
        myStoresProvider.overrideWith((ref) async => stores),
        // top management by role (the store switcher is theirs); the permissions decide whether Receipts may use it
        storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
        currentUserProvider.overrideWithValue(_user(permissions, roles: const ['OWNER'])),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate],
          supportedLocales: const [Locale('en')],
          home: DrawerShell(initialRoute: route, routes: {route: (c) => const Scaffold(body: Center(child: Text('PAGE')))}),
        ),
      ));
      await tester.pumpAndSettle();
    }

    final bar = find.byKey(const ValueKey('shell-store-bar'));

    test('only the Receipts route is affected', () {
      final cashier = _user(['POS_RECEIPTS_VIEW', 'POS_REGISTER_SELL']);
      expect(DrawerShell.storeSwitcherAllowed('/receipts', cashier), isFalse);
      expect(DrawerShell.storeSwitcherAllowed('/pos', cashier), isTrue);
      expect(DrawerShell.storeSwitcherAllowed('/report-sales-summary', cashier), isTrue);
      for (final p in ['POS_RECEIPTS_VIEW_ALL', 'PERM_POS_RECEIPTS_VIEW_ALL']) {
        expect(DrawerShell.storeSwitcherAllowed('/receipts', _user([p])), isTrue, reason: p);
      }
      expect(DrawerShell.storeSwitcherAllowed('/receipts', _user(['REPORTS_VIEW'])), isFalse, reason: 'REPORTS_VIEW was purged');
      expect(DrawerShell.storeSwitcherAllowed('/receipts', _user(['POS_RECEIPTS_REPRINT_ANY'])), isFalse, reason: 'reprint-any is not view-all');
      expect(DrawerShell.storeSwitcherAllowed('/receipts', null), isFalse);
    });

    testWidgets('with POS_RECEIPTS_VIEW_ALL the Receipts page has the store bar', (tester) async {
      await pump(tester, ['POS_RECEIPTS_VIEW', 'POS_RECEIPTS_VIEW_ALL'], '/receipts');
      expect(bar, findsOneWidget);
    });

    testWidgets('with the purged REPORTS_VIEW (an old accountant) the Receipts page has no store bar', (tester) async {
      await pump(tester, ['REPORTS_VIEW'], '/receipts');
      expect(bar, findsNothing);
    });

    testWidgets('without either, the Receipts page has no store bar', (tester) async {
      await pump(tester, ['POS_RECEIPTS_VIEW', 'POS_REGISTER_SELL'], '/receipts');
      expect(bar, findsNothing);
    });

    testWidgets('... while the Register keeps its own store bar for the same user', (tester) async {
      await pump(tester, ['POS_RECEIPTS_VIEW', 'POS_REGISTER_SELL'], '/pos');
      expect(bar, findsOneWidget);
    });
  });
}

class _FakeSales extends SaleService {
  _FakeSales({required this.today, required this.old}) : super(ApiService());
  final String today;
  final String old;

  late final List<SaleResponse> sales = [
    SaleResponse(id: 1, invoiceNumber: 'SR-TODAY', status: 'PAID', grandTotal: 10, paidAmount: 10, createdAt: today),
    SaleResponse(id: 2, invoiceNumber: 'SR-OLD', status: 'PAID', grandTotal: 20, paidAmount: 20, createdAt: old),
  ];

  @override
  Future<List<SaleResponse>> getActiveShiftSales({String status = 'PAID', int? page, int? size}) async => sales;

  @override
  Future<List<SaleResponse>> listSales({String? query, String? status, DateTime? dateFrom, DateTime? dateTo}) async => sales;

  @override
  Future<Map<String, dynamic>> getReceipt(int saleId) async {
    final s = sales.firstWhere((x) => x.id == saleId);
    return {'saleId': saleId, 'status': s.status, 'createdAt': s.createdAt, 'total': s.grandTotal, 'paidAmount': s.paidAmount};
  }
}
