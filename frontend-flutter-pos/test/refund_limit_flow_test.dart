import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/approval_coordinator.dart';
import 'package:frontend_flutter_pos/features/pos/screens/receipts_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/sale_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/role_permissions.dart';
import 'test_l10n_helper.dart';

final _l10n = AppLocalizationsEn();

User _user(String role) => User(id: 2, email: '${role.toLowerCase()}@k', fullName: role, roles: [role], permissions: kRolePermissions[role]);

class _Sales extends SaleService {
  _Sales(this.total) : super(ApiService());
  final double total;
  final List<({double amount, String? email, String? password, String? token})> refunds = [];

  @override
  Future<List<SaleResponse>> getActiveShiftSales({String status = 'PAID', int? page, int? size}) async =>
      [SaleResponse(id: 1, invoiceNumber: 'SR-1', status: 'PAID', grandTotal: total, paidAmount: total)];
  @override
  Future<List<SaleResponse>> listSales({String? query, String? status, DateTime? dateFrom, DateTime? dateTo}) async =>
      [SaleResponse(id: 1, invoiceNumber: 'SR-1', status: 'PAID', grandTotal: total, paidAmount: total)];
  @override
  Future<Map<String, dynamic>> getReceipt(int saleId) async => {
        'saleId': saleId,
        'saleNumber': 'SR-1',
        'status': refunds.isEmpty ? 'PAID' : 'REFUNDED',
        'total': total,
        'paidAmount': total,
        'refundedAmount': 0.0,
        'lines': <dynamic>[],
        'payments': <dynamic>[],
      };
  @override
  Future<SaleResponse> refundSale(
    int saleId, {
    required double amount,
    required String method,
    String? reason,
    String? managerEmail,
    String? managerPassword,
    String? approvalToken,
    String? idempotencyKey,
  }) async {
    refunds.add((amount: amount, email: managerEmail, password: managerPassword, token: approvalToken));
    return SaleResponse(id: saleId, status: 'REFUNDED', grandTotal: total, paidAmount: 0);
  }
}

Future<_Sales> _pump(WidgetTester tester, User user, double total, {StorePolicy policy = const StorePolicy(refundApprovalLimit: 50)}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1600, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final sales = _Sales(total);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      saleServiceProvider.overrideWithValue(sales),
      currentUserProvider.overrideWithValue(user),
      storePolicyProvider.overrideWith((ref) => policy),
    ],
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
  await tester.tap(find.widgetWithText(TextButton, _l10n.receiptsScreenRefund));
  await tester.pumpAndSettle();
  return sales;
}

void main() {
  tearDown(() => ApprovalCoordinator.prompt = null);

  testWidgets('the refund dialog asks for no credentials any more: approval is a separate step, through the shared dialog', (tester) async {
    await _pump(tester, _user('MANAGER'), 30);
    expect(find.text(_l10n.receiptsScreenManagerEmailLabel), findsNothing);
    expect(find.text(_l10n.receiptsScreenManagerPasswordLabel), findsNothing);
  });

  testWidgets('a holder of POS_REFUND refunds within the store limit with no approval and no credentials', (tester) async {
    var asked = 0;
    ApprovalCoordinator.prompt = (r) async {
      asked++;
      return 't';
    };
    final sales = await _pump(tester, _user('MANAGER'), 30);
    expect(find.text(_l10n.refundConfirmNoApproval), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('refund-confirm')));
    await tester.pumpAndSettle();
    expect(asked, 0);
    expect(sales.refunds.single.amount, 30.0);
    expect(sales.refunds.single.token, isNull);
    expect(sales.refunds.single.email, isNull);
    expect(sales.refunds.single.password, isNull);
  });

  testWidgets('above the limit another user who may refund is asked, for exactly that sale and amount', (tester) async {
    final asked = <ApprovalRequest>[];
    ApprovalCoordinator.prompt = (r) async {
      asked.add(r);
      return 'tok-refund';
    };
    final sales = await _pump(tester, _user('MANAGER'), 80);
    expect(find.text(_l10n.refundConfirmNeedsApproval), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('refund-confirm')));
    await tester.pumpAndSettle();
    expect(asked.single.actionType, 'POS_REFUND');
    expect(asked.single.targetId, 1);
    expect(asked.single.amount, 80.0);
    expect(sales.refunds.single.token, 'tok-refund');
    expect(sales.refunds.single.email, isNull);
  });

  testWidgets('the OWNER is never asked, whatever the amount', (tester) async {
    var asked = 0;
    ApprovalCoordinator.prompt = (r) async {
      asked++;
      return 't';
    };
    final sales = await _pump(tester, _user('OWNER'), 5000, policy: const StorePolicy(refundApprovalLimit: 50, refundApprovalExempt: true));
    await tester.tap(find.byKey(const ValueKey('refund-confirm')));
    await tester.pumpAndSettle();
    expect(asked, 0);
    expect(sales.refunds.single.amount, 5000.0);
  });

  testWidgets('a user without POS_REFUND is always asked, even for a small amount', (tester) async {
    final asked = <ApprovalRequest>[];
    ApprovalCoordinator.prompt = (r) async {
      asked.add(r);
      return 'tok';
    };
    final sales = await _pump(tester, _user('CASHIER'), 10);
    await tester.tap(find.byKey(const ValueKey('refund-confirm')));
    await tester.pumpAndSettle();
    expect(asked.single.amount, 10.0);
    expect(sales.refunds.single.token, 'tok');
  });

  testWidgets('cancelling the approval refunds nothing', (tester) async {
    ApprovalCoordinator.prompt = (r) async => null;
    final sales = await _pump(tester, _user('MANAGER'), 80);
    await tester.tap(find.byKey(const ValueKey('refund-confirm')));
    await tester.pumpAndSettle();
    expect(sales.refunds, isEmpty);
  });

  test('the rule: limit read from the policy, owner exempt, unknown limit asks', () {
    const p = StorePolicy(refundApprovalLimit: 50);
    expect(ApprovalRules.refundNeedsApproval(_user('MANAGER'), p, 50), isFalse);
    expect(ApprovalRules.refundNeedsApproval(_user('MANAGER'), p, 50.01), isTrue);
    expect(ApprovalRules.refundNeedsApproval(_user('MANAGER'), const StorePolicy(refundApprovalLimit: 400000), 300000), isFalse);
    expect(ApprovalRules.refundNeedsApproval(_user('OWNER'), const StorePolicy(refundApprovalLimit: 50, refundApprovalExempt: true), 99999), isFalse);
    expect(ApprovalRules.refundNeedsApproval(_user('MANAGER'), const StorePolicy(), 1), isTrue);
    expect(ApprovalRules.refundNeedsApproval(_user('CASHIER'), p, 1), isTrue);
  });
}
