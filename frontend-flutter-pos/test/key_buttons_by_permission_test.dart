import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/approval_coordinator.dart';
import 'package:frontend_flutter_pos/features/pos/models/cash_event_model.dart';
import 'package:frontend_flutter_pos/features/pos/models/shift_model.dart';
import 'package:frontend_flutter_pos/features/pos/screens/shift_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/cash_event_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/shift_service.dart';

import 'fixtures/role_permissions.dart';
import 'test_l10n_helper.dart';

class _Shifts extends ShiftService {
  _Shifts({this.openedBy}) : super(ApiService());
  final int? openedBy;
  @override
  Future<Shift?> getCurrentShift() async =>
      Shift(id: 7, status: 'OPEN', startTime: DateTime(2026, 10, 18, 9), openingFloat: 0, openedById: openedBy);
  @override
  Future<Shift> openShift(double openingCash) => throw UnimplementedError();
  @override
  Future<Shift> closeShift(int shiftId, double closingCash) => throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> getClosePrecheck(int shiftId) async => const {};
  @override
  Future<List<Shift>> getShiftHistory() async => const [];
}

class _Cash extends CashEventService {
  final List<({CashEventType type, double amount, String? reason, String? token})> created = [];
  @override
  Future<List<CashEvent>> fetchByShift(int shiftId) async => [];
  @override
  Future<CashEvent> createForShift({required int shiftId, required CashEventType type, required double amount, String? reason}) =>
      createForShiftApproved(shiftId: shiftId, type: type, amount: amount, reason: reason);
  @override
  Future<CashEvent> createForShiftApproved(
      {required int shiftId, required CashEventType type, required double amount, String? reason, String? approvalToken}) async {
    created.add((type: type, amount: amount, reason: reason, token: approvalToken));
    return CashEvent(id: '${created.length}', type: type, amount: amount, reason: reason ?? '', createdAt: DateTime(2026, 10, 18, 10));
  }
}

User _user(String role, {int id = 1}) =>
    User(id: id, email: '${role.toLowerCase()}@k', fullName: role, roles: [role], permissions: kRolePermissions[role]);

Future<_Cash> _pump(WidgetTester tester, User user, {int? openedBy, StorePolicy policy = const StorePolicy(discountLimitPercent: 10, cashEventLimit: 100)}) async {
  final cash = _Cash();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      currentUserProvider.overrideWithValue(user),
      storePolicyProvider.overrideWith((ref) => policy),
      shiftServiceProvider.overrideWithValue(_Shifts(openedBy: openedBy)),
      cashEventServiceProvider.overrideWithValue(cash),
    ],
    child: const MaterialApp(
      locale: Locale('en'),
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: ShiftScreen(),
    ),
  ));
  await tester.pumpAndSettle();
  return cash;
}

void main() {
  tearDown(() => ApprovalCoordinator.prompt = null);

  group('shift screen buttons follow permissions', () {
    testWidgets('CASHIER (own shift): Cash In, Cash Out and Close Shift', (tester) async {
      await _pump(tester, _user('CASHIER'), openedBy: 1);
      expect(find.text('Cash In'), findsOneWidget);
      expect(find.text('Cash Out'), findsOneWidget);
      expect(find.byKey(const ValueKey('close-shift')), findsOneWidget);
      expect(find.byKey(const ValueKey('force-close-shift')), findsNothing);
    });

    testWidgets('MANAGER on a cashier\'s shift: Force Close instead of Close', (tester) async {
      await _pump(tester, _user('MANAGER'), openedBy: 99);
      expect(find.byKey(const ValueKey('force-close-shift')), findsOneWidget);
      expect(find.byKey(const ValueKey('close-shift')), findsNothing);
    });

    testWidgets('a cashier on SOMEONE ELSE\'s shift can neither close nor force-close it', (tester) async {
      await _pump(tester, _user('CASHIER'), openedBy: 99);
      expect(find.byKey(const ValueKey('force-close-shift')), findsNothing);
      expect(find.byKey(const ValueKey('close-shift')), findsNothing);

      await _pump(tester, _user('CASHIER'), openedBy: null);
      expect(find.byKey(const ValueKey('force-close-shift')), findsNothing);
      expect(find.byKey(const ValueKey('close-shift')), findsOneWidget, reason: 'unknown owner is treated as their own, the server decides');
    });

    testWidgets('ACCOUNTANT (no CASH_EVENT, no SHIFT_CLOSE): no cash buttons, no close button', (tester) async {
      await _pump(tester, _user('ACCOUNTANT'), openedBy: 1);
      expect(find.text('Cash In'), findsNothing);
      expect(find.text('Cash Out'), findsNothing);
      expect(find.byKey(const ValueKey('close-shift')), findsNothing);
      expect(find.byKey(const ValueKey('force-close-shift')), findsNothing);
    });

    testWidgets('SYSTEM_ADMIN: none of the till buttons', (tester) async {
      await _pump(tester, _user('SYSTEM_ADMIN'), openedBy: 1);
      expect(find.text('Cash In'), findsNothing);
      expect(find.text('Cash Out'), findsNothing);
    });

    testWidgets('OWNER: all of them', (tester) async {
      await _pump(tester, _user('OWNER'), openedBy: 1);
      expect(find.text('Cash In'), findsOneWidget);
      expect(find.text('Cash Out'), findsOneWidget);
      expect(find.byKey(const ValueKey('close-shift')), findsOneWidget);
    });
  });

  group('cash in / cash out from the shift screen', () {
    Future<void> record(WidgetTester tester, String button, String amount, String reason) async {
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      final fields = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
      await tester.enterText(fields.at(0), amount);
      if (reason.isNotEmpty) await tester.enterText(fields.at(1), reason);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();
    }

    testWidgets('a reason is always required (the server needs one) - nothing is sent without it', (tester) async {
      final cash = await _pump(tester, _user('CASHIER'), openedBy: 1);
      await record(tester, 'Cash In', '5', '');
      expect(cash.created, isEmpty);
      expect(find.text('A reason is required for cash in and cash out.'), findsOneWidget);
    });

    testWidgets('cash out under the store limit: no approval', (tester) async {
      var asked = 0;
      ApprovalCoordinator.prompt = (r) async {
        asked++;
        return 'x';
      };
      final cash = await _pump(tester, _user('CASHIER'), openedBy: 1);
      await record(tester, 'Cash Out', '50', 'change');
      expect(asked, 0);
      expect(cash.created.single.amount, 50.0);
      expect(cash.created.single.token, isNull);
    });

    testWidgets('cash out over the limit: a manager is asked for exactly that amount on this shift, and the token goes with the event', (tester) async {
      final asked = <ApprovalRequest>[];
      ApprovalCoordinator.prompt = (r) async {
        asked.add(r);
        return 'tok-cash';
      };
      final cash = await _pump(tester, _user('CASHIER'), openedBy: 1);
      await record(tester, 'Cash Out', '150', 'supplier');
      expect(asked.single.actionType, 'CASH_EVENT_OVERLIMIT');
      expect(asked.single.targetId, 7);
      expect(asked.single.amount, 150.0);
      expect(cash.created.single.token, 'tok-cash');
      expect(cash.created.single.reason, 'supplier');
    });

    testWidgets('the limit is the store\'s: with a 1000 limit the same 150 needs no approval', (tester) async {
      var asked = 0;
      ApprovalCoordinator.prompt = (r) async {
        asked++;
        return 'x';
      };
      final cash = await _pump(tester, _user('CASHIER'), openedBy: 1, policy: const StorePolicy(cashEventLimit: 1000));
      await record(tester, 'Cash Out', '150', 'supplier');
      expect(asked, 0);
      expect(cash.created, hasLength(1));
    });

    testWidgets('cash IN is never asked about, whatever the amount', (tester) async {
      var asked = 0;
      ApprovalCoordinator.prompt = (r) async {
        asked++;
        return 'x';
      };
      final cash = await _pump(tester, _user('CASHIER'), openedBy: 1);
      await record(tester, 'Cash In', '99999', 'float');
      expect(asked, 0);
      expect(cash.created, hasLength(1));
    });

    testWidgets('cancelling the approval records nothing', (tester) async {
      ApprovalCoordinator.prompt = (r) async => null;
      final cash = await _pump(tester, _user('CASHIER'), openedBy: 1);
      await record(tester, 'Cash Out', '150', 'supplier');
      expect(cash.created, isEmpty);
    });
  });
}
