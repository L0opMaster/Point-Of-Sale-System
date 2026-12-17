import 'fixtures/role_permissions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/shift_model.dart';
import 'package:frontend_flutter_pos/features/pos/screens/shift_history_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/shift_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';

/// Shift History: a manager or owner can force-close an OPEN shift from the list (for example an old shift no register
/// screen shows). Nothing is offered to a cashier or for a closed shift, and a refusal changes nothing.
class _Shifts extends ShiftService {
  _Shifts(this.shifts) : super(ApiService());

  List<Shift> shifts;
  final List<String> calls = [];
  Object? failNextWith;

  @override
  Future<List<Shift>> getShiftHistory() async => List.of(shifts);

  @override
  Future<Shift> forceCloseShift(int shiftId, double closingCash,
      {required String managerEmail, required String managerPassword, required String reason}) async {
    calls.add('force $shiftId $closingCash $managerEmail $reason');
    final f = failNextWith;
    if (f != null) {
      failNextWith = null;
      throw f;
    }
    final i = shifts.indexWhere((s) => s.id == shiftId);
    shifts[i] = _shift(shiftId, 'CLOSED');
    return shifts[i];
  }

  @override
  Future<Shift?> getCurrentShift() async => null;
  @override
  Future<Shift> openShift(double openingCash) => throw UnimplementedError();
  @override
  Future<Shift> closeShift(int shiftId, double closingCash) => throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> getClosePrecheck(int shiftId) async => {};
}

Shift _shift(int id, String status) => Shift(
      id: id,
      status: status,
      startTime: DateTime(2026, 10, 3, 15, 57),
      openingFloat: 0,
      storeName: 'Main Store',
      openedById: 99,
      openedByName: 'Old Cashier',
    );

User _user(List<String> roles) => User(id: 1, email: 'owner@k', fullName: 'Owner', roles: roles, permissions: permissionsForRoles(roles));

Finder _k(String key) => find.byKey(ValueKey(key));

Future<void> _pump(WidgetTester tester, _Shifts fake, User user) async {
  tester.view.physicalSize = const Size(1000, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      shiftServiceProvider.overrideWithValue(fake),
      currentUserProvider.overrideWithValue(user),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const ShiftHistoryScreen(),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an owner sees Force Close only on the open shift', (tester) async {
    await _pump(tester, _Shifts([_shift(1, 'OPEN'), _shift(2, 'CLOSED')]), _user(['OWNER']));
    expect(_k('history-force-close-1'), findsOneWidget);
    expect(_k('history-force-close-2'), findsNothing);
  });

  testWidgets('a cashier is offered nothing', (tester) async {
    await _pump(tester, _Shifts([_shift(1, 'OPEN')]), _user(['CASHIER']));
    expect(_k('history-force-close-1'), findsNothing);
  });

  testWidgets('force-closing needs the count, a reason and the manager credentials, then closes the shift and refreshes', (tester) async {
    final fake = _Shifts([_shift(1, 'OPEN')]);
    await _pump(tester, fake, _user(['OWNER']));
    await tester.tap(_k('history-force-close-1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Old Cashier'), findsWidgets);
    expect(tester.widget<ElevatedButton>(_k('history-force-close-submit')).onPressed, isNull);

    await tester.enterText(_k('history-force-close-count'), '1447000');
    await tester.enterText(_k('history-force-close-reason'), 'Old shift left open');
    await tester.enterText(_k('history-force-close-password'), 'secret');
    await tester.pump();
    expect(tester.widget<ElevatedButton>(_k('history-force-close-submit')).onPressed, isNotNull);

    await tester.tap(_k('history-force-close-submit'));
    await tester.pumpAndSettle();
    expect(fake.calls, ['force 1 1447000.0 owner@k Old shift left open']);
    expect(find.text('Shift force closed'), findsOneWidget);
    expect(_k('history-force-close-1'), findsNothing, reason: 'the list was reloaded: the shift is closed now');
  });

  testWidgets('a refusal is reported and the shift stays open', (tester) async {
    final fake = _Shifts([_shift(1, 'OPEN')])..failNextWith = ApiException('Access forbidden', statusCode: 403);
    await _pump(tester, fake, _user(['OWNER']));
    await tester.tap(_k('history-force-close-1'));
    await tester.pumpAndSettle();
    await tester.enterText(_k('history-force-close-count'), '10');
    await tester.enterText(_k('history-force-close-reason'), 'x');
    await tester.enterText(_k('history-force-close-password'), 'p');
    await tester.pump();
    await tester.tap(_k('history-force-close-submit'));
    await tester.pumpAndSettle();
    expect(find.text('You do not have permission to force close this shift.'), findsOneWidget);
    expect(_k('history-force-close-1'), findsOneWidget);
  });
}
