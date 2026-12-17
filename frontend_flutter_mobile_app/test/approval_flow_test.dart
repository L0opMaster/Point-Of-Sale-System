import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/models/auth_models.dart';
import 'package:frontend_flutter_mobile_app/core/providers/auth_provider.dart';
import 'package:frontend_flutter_mobile_app/core/providers/me_provider.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:frontend_flutter_mobile_app/core/services/approval_coordinator.dart';
import 'package:frontend_flutter_mobile_app/core/widgets/approval_dialog.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/cash_event_model.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/cash_event_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/sale_approvals.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/sale_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/role_permissions.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';

/// A scripted server: responses are consumed in order per "METHOD /path"; the last one repeats. Every request is recorded.
class _Server implements HttpClientAdapter {
  final Map<String, List<(int, Object)>> script = {};
  final List<RequestOptions> requests = [];
  final List<Object?> bodies = [];

  void on(String key, int status, Object body) => (script[key] ??= []).add((status, body));

  Iterable<RequestOptions> to(String method, String path) =>
      requests.where((r) => r.method == method && r.path == path);

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    bodies.add(options.data);
    final list = script['${options.method} ${options.path}'];
    if (list == null || list.isEmpty) {
      return ResponseBody.fromString('{"message":"not scripted: ${options.method} ${options.path}"}', 500,
          headers: {Headers.contentTypeHeader: ['application/json']});
    }
    final (status, body) = list.length > 1 ? list.removeAt(0) : list.first;
    return ResponseBody.fromString(body is String ? body : jsonEncode(body), status,
        headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

User _user(String role, [List<String>? permissions]) => User(
      id: 2,
      email: '${role.toLowerCase()}@kaknnea.local',
      fullName: role,
      roles: [role],
      permissions: permissions ?? kRolePermissions[role],
    );

const _saleJson = {'id': 7, 'status': 'PAID', 'grandTotal': 20, 'paidAmount': 20, 'payments': []};

/// A screen with one button that runs [action]; its outcome is kept in [result] / [error].
class _Host extends ConsumerStatefulWidget {
  const _Host({required this.action});
  final Future<Object?> Function(WidgetRef ref) action;

  @override
  ConsumerState<_Host> createState() => _HostState();
}

class _HostState extends ConsumerState<_Host> {
  Object? result;
  Object? error;
  bool done = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Column(children: [
          ElevatedButton(
            key: const ValueKey('go'),
            onPressed: () async {
              try {
                result = await widget.action(ref);
              } catch (e) {
                error = e;
              }
              setState(() => done = true);
            },
            child: const Text('go'),
          ),
          if (done) Text(error == null ? 'RESULT-OK' : 'RESULT-ERR', key: const ValueKey('outcome')),
        ]),
      );
}

Future<_HostState> _pump(
  WidgetTester tester,
  _Server server,
  User? user,
  Future<Object?> Function(WidgetRef ref) action, {
  StorePolicy policy = const StorePolicy(discountLimitPercent: 10, cashEventLimit: 100),
}) async {
  SharedPreferences.setMockInitialValues({});
  final api = ApiService.forTesting(Dio(BaseOptions(baseUrl: 'http://pos.test'))..httpClientAdapter = server);
  ApprovalCoordinator.apiOverride = api;
  final navKey = GlobalKey<NavigatorState>();
  ApprovalCoordinator.prompt = (r) => showApprovalDialog(navKey.currentContext!, r);
  addTearDown(() {
    ApprovalCoordinator.prompt = null;
    ApprovalCoordinator.apiOverride = null;
  });
  await tester.pumpWidget(ProviderScope(
    overrides: [
      currentUserProvider.overrideWithValue(user),
      storePolicyProvider.overrideWith((ref) => policy),
      saleServiceProvider.overrideWithValue(SaleService(api)),
      cashEventServiceProvider.overrideWithValue(ApiCashEventService(api)),
    ],
    child: MaterialApp(
      navigatorKey: navKey,
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: _Host(action: action),
    ),
  ));
  await tester.pumpAndSettle();
  return tester.state<_HostState>(find.byType(_Host));
}

Future<void> _typeManager(WidgetTester tester, {String email = 'manager@kaknnea.local', String password = 'Secret123'}) async {
  await tester.enterText(find.byKey(const ValueKey('approval-email')), email);
  await tester.enterText(find.byKey(const ValueKey('approval-password')), password);
  await tester.tap(find.byKey(const ValueKey('approval-submit')));
  await tester.pumpAndSettle();
}

void main() {
  group('void: cashier -> dialog -> token -> success', () {
    testWidgets('the cashier has no VOID_SALE: the dialog opens, the server issues a token, the void carries it', (tester) async {
      final server = _Server()
        ..on('POST /api/approvals', 200, {'token': 'tok-void', 'actionType': 'VOID_SALE', 'approverId': 9, 'expiresInSeconds': 120})
        ..on('PUT /api/pos/sales/7/void', 200, {..._saleJson, 'status': 'VOID'});
      final host = await _pump(tester, server, _user('CASHIER'), (ref) {
        final user = ref.read(currentUserProvider);
        return ApprovalCoordinator.run<SaleResponse>(
          (tokens) => ref.read(saleServiceProvider).voidSale(7, reason: 'wrong table', approvalToken: tokens.isEmpty ? null : tokens.first),
          upfront: ApprovalRules.voidNeedsApproval(user)
              ? const [ApprovalRequest(actionType: 'VOID_SALE', targetId: 7, amount: 20)]
              : const [],
        );
      });
      await tester.tap(find.byKey(const ValueKey('go')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('approval-dialog')), findsOneWidget);
      expect(find.byKey(const ValueKey('approval-amount')), findsOneWidget);
      expect(server.to('PUT', '/api/pos/sales/7/void'), isEmpty, reason: 'nothing is sent before the manager approves');

      await _typeManager(tester);

      final approval = server.to('POST', '/api/approvals').single.data as Map;
      expect(approval['actionType'], 'VOID_SALE');
      expect(approval['targetId'], 7);
      expect(approval['amount'], 20.0);
      expect(approval['approverEmail'], 'manager@kaknnea.local');
      expect(approval['approverPassword'], 'Secret123');
      final voided = server.to('PUT', '/api/pos/sales/7/void').single.data as Map;
      expect(voided['approvalToken'], 'tok-void');
      expect(voided['reason'], 'wrong table');
      expect(host.error, isNull);
      expect((host.result as SaleResponse).status, 'VOID');
      expect(find.byKey(const ValueKey('approval-dialog')), findsNothing);
    });

    testWidgets('a wrong manager password is refused by the server: the dialog stays open and shows the server\'s reason; nothing is voided', (tester) async {
      final server = _Server()
        ..on('POST /api/approvals', 400, {'message': 'Approval refused: check the approver\'s e-mail and password and that the approver may approve this action'});
      final host = await _pump(tester, server, _user('CASHIER'), (ref) => ApprovalCoordinator.run<SaleResponse>(
            (tokens) => ref.read(saleServiceProvider).voidSale(7, approvalToken: tokens.first),
            upfront: const [ApprovalRequest(actionType: 'VOID_SALE', targetId: 7, amount: 20)],
          ));
      await tester.tap(find.byKey(const ValueKey('go')));
      await tester.pumpAndSettle();
      await _typeManager(tester, password: 'wrong');

      expect(find.byKey(const ValueKey('approval-dialog')), findsOneWidget, reason: 'the dialog stays for another try');
      expect(find.textContaining('Approval refused'), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const ValueKey('approval-password'))).controller!.text, isEmpty,
          reason: 'the wrong password is cleared');
      expect(server.to('PUT', '/api/pos/sales/7/void'), isEmpty);

      await tester.tap(find.byKey(const ValueKey('approval-cancel')));
      await tester.pumpAndSettle();
      expect(host.error, isA<ApprovalCancelled>());
      expect(server.to('PUT', '/api/pos/sales/7/void'), isEmpty, reason: 'cancelled = nothing done');
    });

    testWidgets('empty credentials are not sent to the server', (tester) async {
      final server = _Server();
      await _pump(tester, server, _user('CASHIER'), (ref) => ApprovalCoordinator.run<int>((t) async => 1,
          upfront: const [ApprovalRequest(actionType: 'VOID_SALE', targetId: 7, amount: 20)]));
      await tester.tap(find.byKey(const ValueKey('go')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('approval-submit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('approval-error')), findsOneWidget);
      expect(server.to('POST', '/api/approvals'), isEmpty);
    });

    testWidgets('a user who holds VOID_SALE (a manager) is not asked', (tester) async {
      final server = _Server()..on('PUT /api/pos/sales/7/void', 200, {..._saleJson, 'status': 'VOID'});
      final host = await _pump(tester, server, _user('MANAGER'), (ref) {
        final user = ref.read(currentUserProvider);
        return ApprovalCoordinator.run<SaleResponse>(
          (tokens) => ref.read(saleServiceProvider).voidSale(7, approvalToken: tokens.isEmpty ? null : tokens.first),
          upfront: ApprovalRules.voidNeedsApproval(user) ? const [ApprovalRequest(actionType: 'VOID_SALE')] : const [],
        );
      });
      await tester.tap(find.byKey(const ValueKey('go')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('approval-dialog')), findsNothing);
      expect((server.to('PUT', '/api/pos/sales/7/void').single.data as Map).containsKey('approvalToken'), isFalse);
      expect(host.error, isNull);
    });
  });

  group('discount above the store limit', () {
    Map<String, dynamic> sale({double invoiceDiscount = 0, double lineDiscount = 0}) => {
          'lines': [
            {'productId': 1, 'quantity': 2, 'unitPrice': 10.0, if (lineDiscount > 0) 'lineDiscount': lineDiscount},
          ],
          if (invoiceDiscount > 0) 'invoiceDiscount': invoiceDiscount,
        };

    testWidgets('over the limit (15% of 20 with a 10% limit): asked BEFORE sending, even though the server is in AUDIT mode', (tester) async {
      final server = _Server()
        ..on('POST /api/approvals', 200, {'token': 'tok-disc'})
        ..on('POST /api/pos/sales', 200, _saleJson);
      await _pump(tester, server, _user('CASHIER'), (ref) => createSaleApproved(ref, sale(invoiceDiscount: 3)));
      await tester.tap(find.byKey(const ValueKey('go')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('approval-dialog')), findsOneWidget);
      expect(server.to('POST', '/api/pos/sales'), isEmpty);
      await _typeManager(tester);
      final approval = server.to('POST', '/api/approvals').single.data as Map;
      expect(approval['actionType'], 'DISCOUNT_OVER_LIMIT');
      expect(approval['amount'], 3.0);
      expect((server.to('POST', '/api/pos/sales').single.data as Map)['approvalTokens'], ['tok-disc']);
    });

    testWidgets('line and invoice discounts are added together', (tester) async {
      final server = _Server()
        ..on('POST /api/approvals', 200, {'token': 't'})
        ..on('POST /api/pos/sales', 200, _saleJson);
      await _pump(tester, server, _user('CASHIER'), (ref) => createSaleApproved(ref, sale(invoiceDiscount: 1, lineDiscount: 1.5)));
      await tester.tap(find.byKey(const ValueKey('go')));
      await tester.pumpAndSettle();
      await _typeManager(tester);
      expect((server.to('POST', '/api/approvals').single.data as Map)['amount'], 2.5);
    });

    testWidgets('within the limit (5%): no dialog', (tester) async {
      final server = _Server()..on('POST /api/pos/sales', 200, _saleJson);
      await _pump(tester, server, _user('CASHIER'), (ref) => createSaleApproved(ref, sale(invoiceDiscount: 1)));
      await tester.tap(find.byKey(const ValueKey('go')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('approval-dialog')), findsNothing);
      expect((server.to('POST', '/api/pos/sales').single.data as Map).containsKey('approvalTokens'), isFalse);
    });

    testWidgets('the limit comes from the store policy, not from the app: a 20% limit lets 15% through', (tester) async {
      final server = _Server()..on('POST /api/pos/sales', 200, _saleJson);
      await _pump(tester, server, _user('CASHIER'), (ref) => createSaleApproved(ref, sale(invoiceDiscount: 3)),
          policy: const StorePolicy(discountLimitPercent: 20, cashEventLimit: 100));
      await tester.tap(find.byKey(const ValueKey('go')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('approval-dialog')), findsNothing);
    });

    testWidgets('a user without DISCOUNT_APPLY needs approval for any discount', (tester) async {
      final server = _Server()
        ..on('POST /api/approvals', 200, {'token': 't'})
        ..on('POST /api/pos/sales', 200, _saleJson);
      await _pump(tester, server, _user('X', ['POS_SALE']), (ref) => createSaleApproved(ref, sale(invoiceDiscount: 0.5)));
      await tester.tap(find.byKey(const ValueKey('go')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('approval-dialog')), findsOneWidget);
    });

    testWidgets('a manager (DISCOUNT_OVER_LIMIT) is not asked', (tester) async {
      final server = _Server()..on('POST /api/pos/sales', 200, _saleJson);
      await _pump(tester, server, _user('MANAGER'), (ref) => createSaleApproved(ref, sale(invoiceDiscount: 10)));
      await tester.tap(find.byKey(const ValueKey('go')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('approval-dialog')), findsNothing);
    });
  });

  group('403 APPROVAL_REQUIRED from the server: dialog, then retry with the token', () {
    testWidgets('a typed price (the server names the action, target and amount)', (tester) async {
      final server = _Server()
        ..on('POST /api/pos/sales', 403, {'message': 'A price change needs approval', 'code': 'APPROVAL_REQUIRED', 'actionType': 'PRICE_OVERRIDE', 'amount': 2.5})
        ..on('POST /api/pos/sales', 200, _saleJson)
        ..on('POST /api/approvals', 200, {'token': 'tok-price'});
      final host = await _pump(tester, server, _user('MANAGER'), (ref) => createSaleApproved(ref, {'lines': []}));
      await tester.tap(find.byKey(const ValueKey('go')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('approval-dialog')), findsOneWidget);
      expect(find.text('Amount: 2.50'), findsOneWidget);
      await _typeManager(tester);
      final approval = server.to('POST', '/api/approvals').single.data as Map;
      expect(approval['actionType'], 'PRICE_OVERRIDE');
      expect(approval['amount'], 2.5);
      final sends = server.to('POST', '/api/pos/sales').toList();
      expect(sends, hasLength(2));
      expect((sends.last.data as Map)['approvalTokens'], ['tok-price']);
      expect(host.error, isNull);
    });

    testWidgets('an action the app does not know how to approve is shown as the server\'s error, no dialog', (tester) async {
      final server = _Server()
        ..on('POST /api/pos/sales', 403, {'message': 'Only receipts of your own store can be listed', 'code': 'APPROVAL_REQUIRED', 'actionType': 'RECEIPT_LIST_OTHER_STORE'});
      final host = await _pump(tester, server, _user('MANAGER'), (ref) => createSaleApproved(ref, {'lines': []}));
      await tester.tap(find.byKey(const ValueKey('go')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('approval-dialog')), findsNothing);
      expect(host.error, isA<ApiException>());
    });
  });

  group('cash-out above the store limit', () {
    testWidgets('over the limit: a token is asked for and sent with the cash event', (tester) async {
      final server = _Server()
        ..on('POST /api/approvals', 200, {'token': 'tok-cash'})
        ..on('POST /api/shifts/5/cash-events', 200, {'id': 1, 'shiftId': 5, 'type': 'CASH_OUT', 'amount': -150, 'reason': 'supplier', 'createdAt': '2026-10-18T10:00:00Z'});
      await _pump(tester, server, _user('CASHIER'), (ref) {
        final user = ref.read(currentUserProvider);
        final needs = ApprovalRules.cashOutNeedsApproval(user, ref.read(storePolicyProvider), 150);
        return ApprovalCoordinator.run<CashEvent>(
          (tokens) => ref.read(cashEventServiceProvider).createForShiftApproved(
              shiftId: 5, type: CashEventType.cashOut, amount: 150, reason: 'supplier', approvalToken: tokens.isEmpty ? null : tokens.first),
          upfront: needs ? [const ApprovalRequest(actionType: 'CASH_EVENT_OVERLIMIT', targetId: 5, amount: 150)] : const [],
        );
      });
      await tester.tap(find.byKey(const ValueKey('go')));
      await tester.pumpAndSettle();
      await _typeManager(tester);
      final approval = server.to('POST', '/api/approvals').single.data as Map;
      expect(approval['actionType'], 'CASH_EVENT_OVERLIMIT');
      expect(approval['targetId'], 5);
      expect(approval['amount'], 150.0);
      final event = server.to('POST', '/api/shifts/5/cash-events').single.data as Map;
      expect(event['approvalToken'], 'tok-cash');
      expect(event['reason'], 'supplier');
      expect(event['type'], 'CASH_OUT');
    });

    test('the rule: under the limit no, over it yes, a shift manager never; an unknown limit asks', () {
      const policy = StorePolicy(cashEventLimit: 100);
      expect(ApprovalRules.cashOutNeedsApproval(_user('CASHIER'), policy, 100), isFalse);
      expect(ApprovalRules.cashOutNeedsApproval(_user('CASHIER'), policy, 100.01), isTrue);
      expect(ApprovalRules.cashOutNeedsApproval(_user('MANAGER'), policy, 5000), isFalse);
      expect(ApprovalRules.cashOutNeedsApproval(_user('CASHIER'), const StorePolicy(), 1), isTrue);
    });
  });

  group('refund', () {
    testWidgets('a cashier\'s refund carries the manager\'s token and no typed credentials', (tester) async {
      final server = _Server()
        ..on('POST /api/approvals', 200, {'token': 'tok-refund'})
        ..on('POST /api/pos/sales/7/refund', 200, _saleJson);
      await _pump(tester, server, _user('CASHIER'), (ref) => ApprovalCoordinator.run<SaleResponse>(
            (tokens) => ref.read(saleServiceProvider).refundSale(7, amount: 20, method: 'CASH', approvalToken: tokens.first),
            upfront: const [ApprovalRequest(actionType: 'POS_REFUND', targetId: 7, amount: 20)],
          ));
      await tester.tap(find.byKey(const ValueKey('go')));
      await tester.pumpAndSettle();
      await _typeManager(tester);
      final body = server.to('POST', '/api/pos/sales/7/refund').single.data as Map;
      expect(body['approvalToken'], 'tok-refund');
      expect(body.containsKey('managerEmail'), isFalse);
      expect(body.containsKey('managerPassword'), isFalse);
    });
  });
}
