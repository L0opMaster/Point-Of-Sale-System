import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/models/auth_models.dart';
import 'package:frontend_flutter_mobile_app/core/providers/auth_provider.dart';
import 'package:frontend_flutter_mobile_app/core/providers/currency_provider.dart';
import 'package:frontend_flutter_mobile_app/core/providers/me_provider.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:frontend_flutter_mobile_app/core/services/approval_coordinator.dart';
import 'package:frontend_flutter_mobile_app/core/services/auth_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/product_models.dart';
import 'package:frontend_flutter_mobile_app/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/providers/held_ticket_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/providers/table_selection_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/receipt_detail_page.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/held_ticket_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/sale_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/waiting_number_service.dart';
import 'package:frontend_flutter_mobile_app/features/shell/app_shell.dart';
import 'package:frontend_flutter_mobile_app/features/shell/more_page.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/role_permissions.dart';
import 'support/fake_backend.dart';

final _l10n = AppLocalizationsEn();

User _user(String role) => User(id: 2, email: '${role.toLowerCase()}@k', fullName: role, roles: [role], permissions: kRolePermissions[role]);

class _Auth extends AuthService {
  _Auth(this.user) : super(apiService);
  final User? user;
  @override
  Future<String?> getToken() async {
    String b64(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    return '${b64({'alg': 'none'})}.${b64({'exp': 4102444800})}.x';
  }

  @override
  Future<User?> getCurrentUser() async => user;
}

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

class _Sales extends SaleService {
  _Sales(this.total) : super(apiService);
  final double total;
  final List<({int id, String? reason, String? token})> voided = [];
  final List<({double amount, String? email, String? token})> refunds = [];
  @override
  Future<Map<String, dynamic>> getReceipt(int saleId) async => {
        'saleId': saleId,
        'saleNumber': 'INV-$saleId',
        'status': 'PAID',
        'currency': 'USD',
        'businessName': 'Test Shop',
        'subtotal': total,
        'total': total,
        'paidAmount': total,
        'lines': [
          {'nameEn': 'Coffee', 'nameKm': 'កាហ្វេ', 'qty': 1, 'unitPrice': total, 'lineTotal': total},
        ],
        'payments': [
          {'method': 'CASH', 'amount': total},
        ],
      };
  @override
  Future<SaleResponse> voidSale(int saleId, {String? reason, String? approvalToken}) async {
    voided.add((id: saleId, reason: reason, token: approvalToken));
    return SaleResponse(id: saleId, status: 'REFUNDED', grandTotal: total, paidAmount: 0);
  }

  @override
  Future<SaleResponse> refundSale(int saleId,
      {required double amount, required String method, String? reason, String? managerEmail, String? managerPassword, String? approvalToken, String? idempotencyKey}) async {
    refunds.add((amount: amount, email: managerEmail, token: approvalToken));
    return SaleResponse(id: saleId, status: 'REFUNDED', grandTotal: total, paidAmount: 0);
  }
}

Future<_Sales> _pumpReceipt(WidgetTester tester, User user, double total, {StorePolicy policy = const StorePolicy(refundApprovalLimit: 50)}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final sales = _Sales(total);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      saleServiceProvider.overrideWithValue(sales),
      currencyCodeProvider.overrideWith((ref) async => 'USD'),
      currentUserProvider.overrideWithValue(user),
      storePolicyProvider.overrideWith((ref) => policy),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const ReceiptDetailPage(saleId: 9),
    ),
  ));
  await tester.pumpAndSettle();
  return sales;
}

void main() {
  tearDown(() => ApprovalCoordinator.prompt = null);

  group('void on a completed sale (receipt detail)', () {
    testWidgets('a cashier: reason, then a manager approves, then the sale is voided', (tester) async {
      final asked = <ApprovalRequest>[];
      ApprovalCoordinator.prompt = (r) async {
        asked.add(r);
        return 'tok-v';
      };
      final sales = await _pumpReceipt(tester, _user('CASHIER'), 30);
      await tester.tap(find.byKey(const ValueKey('receipt-void')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('void-reason-confirm')));
      await tester.pumpAndSettle();
      expect(find.text(_l10n.voidReasonRequired), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('void-reason-field')), 'wrong order');
      await tester.tap(find.byKey(const ValueKey('void-reason-confirm')));
      await tester.pumpAndSettle();
      expect(asked.single.actionType, 'VOID_SALE');
      expect(asked.single.targetId, 9);
      expect(asked.single.amount, 30.0);
      expect(sales.voided.single, (id: 9, reason: 'wrong order', token: 'tok-v'));
    });

    testWidgets('a holder of VOID_SALE gives a reason but no approval is asked', (tester) async {
      var asked = 0;
      ApprovalCoordinator.prompt = (r) async {
        asked++;
        return 't';
      };
      final sales = await _pumpReceipt(tester, _user('MANAGER'), 30);
      await tester.tap(find.byKey(const ValueKey('receipt-void')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('void-reason-field')), 'manager void');
      await tester.tap(find.byKey(const ValueKey('void-reason-confirm')));
      await tester.pumpAndSettle();
      expect(asked, 0);
      expect(sales.voided.single.token, isNull);
    });
  });

  group('refund limit (receipt detail)', () {
    Future<void> confirm(WidgetTester tester) async {
      await tester.tap(find.text('Refund'));
      await tester.pumpAndSettle();
      expect(find.text(_l10n.receiptsScreenManagerEmailLabel), findsNothing, reason: 'no credentials are typed in the refund dialog');
      await tester.tap(find.text(_l10n.receiptsScreenConfirmRefundButton));
      await tester.pumpAndSettle();
    }

    testWidgets('a holder refunds within the store limit alone', (tester) async {
      var asked = 0;
      ApprovalCoordinator.prompt = (r) async {
        asked++;
        return 't';
      };
      final sales = await _pumpReceipt(tester, _user('MANAGER'), 30);
      await confirm(tester);
      expect(asked, 0);
      expect(sales.refunds.single.amount, 30.0);
      expect(sales.refunds.single.token, isNull);
    });

    testWidgets('above the limit another user who may refund is asked', (tester) async {
      final asked = <ApprovalRequest>[];
      ApprovalCoordinator.prompt = (r) async {
        asked.add(r);
        return 'tok-r';
      };
      final sales = await _pumpReceipt(tester, _user('MANAGER'), 80);
      await confirm(tester);
      expect(asked.single.actionType, 'POS_REFUND');
      expect(asked.single.amount, 80.0);
      expect(sales.refunds.single.token, 'tok-r');
      expect(sales.refunds.single.email, isNull);
    });

    testWidgets('the OWNER is never asked', (tester) async {
      var asked = 0;
      ApprovalCoordinator.prompt = (r) async {
        asked++;
        return 't';
      };
      final sales = await _pumpReceipt(tester, _user('OWNER'), 900,
          policy: const StorePolicy(refundApprovalLimit: 50, refundApprovalExempt: true));
      await confirm(tester);
      expect(asked, 0);
      expect(sales.refunds.single.amount, 900.0);
    });

    testWidgets('a user without POS_REFUND is always asked', (tester) async {
      final asked = <ApprovalRequest>[];
      ApprovalCoordinator.prompt = (r) async {
        asked.add(r);
        return 'tok';
      };
      final sales = await _pumpReceipt(tester, _user('CASHIER'), 10);
      await confirm(tester);
      expect(asked.single.amount, 10.0);
      expect(sales.refunds.single.token, 'tok');
    });
  });

  group('held tickets', () {
    CartItem item() => CartItem(
          id: 'i1',
          product: Product.sample().copyWith(price: 100),
          qty: 1,
          addedAt: DateTime.now().millisecondsSinceEpoch,
        );

    ProviderContainer container(_Held service, User user) {
      final c = ProviderContainer(overrides: [
        cartProvider.overrideWith((ref) => CartNotifier(_NoopCart(), WaitingNumberService(), ref)),
        heldTicketServiceProvider.overrideWithValue(service),
        tableSelectionProvider.overrideWith((ref) => TableSelectionNotifier.withValue(null)),
        currentUserProvider.overrideWithValue(user),
        storePolicyProvider.overrideWith((ref) => const StorePolicy(discountLimitPercent: 10)),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('holding with a discount over the store limit asks a manager and sends the token', () async {
      final asked = <ApprovalRequest>[];
      ApprovalCoordinator.prompt = (r) async {
        asked.add(r);
        return 'tok-hold';
      };
      final service = _Held();
      final c = container(service, _user('CASHIER'));
      await c.read(cartProvider.notifier).addItem(item());
      c.read(cartProvider.notifier).applyDiscount(50);
      await c.read(heldTicketProvider.notifier).holdCurrentCart(c.read(cartProvider).items);
      expect(asked.single.actionType, 'DISCOUNT_OVER_LIMIT');
      expect(asked.single.amount, 50.0);
      expect(service.holds.single['approvalTokens'], ['tok-hold']);
    });

    test('a discount within the limit is held without asking', () async {
      var asked = 0;
      ApprovalCoordinator.prompt = (r) async {
        asked++;
        return 't';
      };
      final service = _Held();
      final c = container(service, _user('CASHIER'));
      await c.read(cartProvider.notifier).addItem(item());
      c.read(cartProvider.notifier).applyDiscount(10);
      await c.read(heldTicketProvider.notifier).holdCurrentCart(c.read(cartProvider).items);
      expect(asked, 0);
    });

    test('voiding a ticket sent to the kitchen asks a manager, for that ticket and its total, and sends reason and token', () async {
      final asked = <ApprovalRequest>[];
      ApprovalCoordinator.prompt = (r) async {
        asked.add(r);
        return 'tok-void';
      };
      final service = _Held();
      final c = container(service, _user('CASHIER'));
      final ticket = HeldOrder(id: 300, status: 'HOLD', serverTotal: 20, voidNeedsApproval: true);
      await c.read(heldTicketProvider.notifier).voidTicket(ticket, reason: 'customer left');
      expect(asked.single.targetId, 300);
      expect(asked.single.amount, 20.0);
      expect(service.voids.single, (id: '300', reason: 'customer left', token: 'tok-void'));
    });

    test('a ticket never sent to the kitchen is voided without asking', () async {
      var asked = 0;
      ApprovalCoordinator.prompt = (r) async {
        asked++;
        return 't';
      };
      final service = _Held();
      final c = container(service, _user('CASHIER'));
      await c.read(heldTicketProvider.notifier).voidTicket(HeldOrder(id: 301, status: 'HOLD', serverTotal: 5));
      expect(asked, 0);
      expect(service.voids.single.token, isNull);
    });
  });

  group('bottom tabs follow permissions', () {
    Future<void> pumpShell(WidgetTester tester, User user) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(412, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      FakeBackend({}, fallback: <Object>[]).install();
      await tester.pumpWidget(ProviderScope(
        overrides: [currentUserProvider.overrideWithValue(user), currencyCodeProvider.overrideWith((ref) async => 'USD')],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const AppShell(),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 300));
    }

    Map<String, bool> tabs(WidgetTester tester) {
      bool has(String t) => find.descendant(of: find.byType(NavigationBar), matching: find.text(t)).evaluate().isNotEmpty;
      return {
        'Home': has(_l10n.navHome),
        'Register': has(_l10n.posDrawerRegister),
        'Tickets': has(_l10n.mobileNavTickets),
        'Receipts': has(_l10n.navReceipts),
        'More': has(_l10n.mobileNavMore),
      };
    }

    testWidgets('CASHIER: the four till tabs, no Home (Dashboard)', (tester) async {
      await pumpShell(tester, _user('CASHIER'));
      expect(tabs(tester), {'Home': false, 'Register': true, 'Tickets': true, 'Receipts': true, 'More': true});
    });

    testWidgets('MANAGER and OWNER: Home (the Dashboard) and the four till tabs', (tester) async {
      for (final role in ['MANAGER', 'OWNER']) {
        await pumpShell(tester, _user(role));
        expect(tabs(tester), {'Home': true, 'Register': true, 'Tickets': true, 'Receipts': true, 'More': true}, reason: role);
      }
    });

    testWidgets('ACCOUNTANT: Home, Receipts (the view-all / reprint-any rights open it, as in the POS app) and More, no till tabs', (tester) async {
      await pumpShell(tester, _user('ACCOUNTANT'));
      expect(tabs(tester), {'Home': true, 'Register': false, 'Tickets': false, 'Receipts': true, 'More': true});
    });

    testWidgets('SYSTEM_ADMIN: only More', (tester) async {
      await pumpShell(tester, _user('SYSTEM_ADMIN'));
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byType(MorePage), findsOneWidget);
    });

    testWidgets('a role edited to hold the till rights only (register, held tickets, receipts): the three till tabs and More', (tester) async {
      await pumpShell(
          tester,
          User(
              id: 3,
              email: 'x@k',
              fullName: 'X',
              roles: const ['CUSTOM'],
              permissions: const ['POS_REGISTER_VIEW', 'DINING_TICKETS_VIEW', 'POS_RECEIPTS_VIEW']));
      expect(tabs(tester), {'Home': false, 'Register': true, 'Tickets': true, 'Receipts': true, 'More': true});
    });
  });

  group('More: My account & device', () {
    for (final role in ['CASHIER', 'MANAGER', 'ACCOUNTANT', 'SYSTEM_ADMIN', 'OWNER']) {
      testWidgets(role, (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = const Size(360, 4000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        FakeBackend({'/api/settings/company-profile': {'businessName': 'Shop', 'logoUrl': ''}}, fallback: <Object>[]).install();
        await tester.pumpWidget(ProviderScope(
          overrides: [authServiceProvider.overrideWithValue(_Auth(_user(role))), currencyCodeProvider.overrideWith((ref) async => 'USD')],
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const MorePage(),
          ),
        ));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('my-account-device')), findsOneWidget);
        await tester.tap(find.text(_l10n.myAccountDeviceTitle));
        await tester.pumpAndSettle();
        expect(find.text(_l10n.mobilePrinterTitle), findsOneWidget, reason: 'the device printer is available to everyone');
        expect(find.text(_l10n.myAccountChangePasswordButton), findsOneWidget);
        expect(find.text(_l10n.settingsDarkMode), findsOneWidget);
      });
    }
  });
}

class _Held extends HeldTicketService {
  _Held() : super(apiService, _NoopCart());
  final List<Map<String, dynamic>> holds = [];
  final List<({String id, String? reason, String? token})> voids = [];
  @override
  Future<List<Map<String, dynamic>>> fetchHeldTickets() async => [];
  @override
  Future<bool> releaseTicket({required String ticketId}) async => true;
  @override
  Future<Map<String, dynamic>?> releaseInProgressTicket({required String ticketId, String? reason}) async => null;
  @override
  Future<Map<String, dynamic>?> holdTicket({required Map<String, dynamic> ticketData}) async {
    holds.add(Map<String, dynamic>.from(ticketData));
    return {'id': 900 + holds.length};
  }

  @override
  Future<bool> voidTicket({required String ticketId, String? reason, String? approvalToken}) async {
    voids.add((id: ticketId, reason: reason, token: approvalToken));
    return true;
  }
}
