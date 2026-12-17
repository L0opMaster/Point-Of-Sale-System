import 'fixtures/role_permissions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/models/device_register_context.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/device_register_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/device_register_service.dart';
import 'package:frontend_flutter_pos/core/utils/shift_access.dart';
import 'package:frontend_flutter_pos/features/pos/models/cash_event_model.dart';
import 'package:frontend_flutter_pos/features/pos/models/shift_model.dart';
import 'package:frontend_flutter_pos/features/pos/screens/shift_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/cash_event_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/shift_service.dart';

import 'test_l10n_helper.dart';

/// Phase 2D: the manager's Force Close of another cashier's shift.

const _meId = 1;
const _cashierId = 2;

class _FakeShifts extends ShiftService {
  _FakeShifts({this.active}) : super(ApiService());

  Shift? active;
  final List<String> calls = [];
  Object? forceError;
  Shift? forceResult;
  /// What the shift looks like after a failed attempt (e.g. closed by someone else meanwhile).
  Shift? activeAfterFailure;
  bool failureChangesActive = false;

  @override
  Future<Shift?> getCurrentShift() async => active != null && active!.isOpen ? active : null;

  @override
  Future<Shift?> getActiveShift() async => active;

  @override
  Future<Shift> openShift(double openingCash) => throw UnimplementedError();

  @override
  Future<Map<String, dynamic>> getClosePrecheck(int shiftId) async => const {'blockers': []};

  @override
  Future<Map<String, dynamic>> previewClose(int shiftId, double closingCash) async {
    calls.add('preview $closingCash');
    // 99 is not closingCash - 150: the screen must show the server's figure.
    return {'expectedCash': 150.0, 'closingCash': closingCash, 'variance': 99.0, 'varianceThreshold': 10.0, 'requiresApproval': true};
  }

  @override
  Future<Shift> closeShift(int shiftId, double closingCash) async {
    calls.add('close $closingCash');
    active = null;
    return _shift(status: 'CLOSED');
  }

  @override
  Future<Shift> forceCloseShift(int shiftId, double closingCash,
      {required String managerEmail, required String managerPassword, required String reason}) async {
    calls.add('force $shiftId $closingCash $managerEmail $managerPassword $reason');
    if (forceError != null) {
      if (failureChangesActive) active = activeAfterFailure;
      throw forceError!;
    }
    final result = forceResult ?? _shift(status: 'CLOSED', closing: closingCash);
    active = result.isOpen || result.isPendingApproval ? result : null;
    return result;
  }

  @override
  Future<List<Shift>> getShiftHistory() async => const [];
}

Shift _shift({String status = 'OPEN', double? closing, int openedById = _cashierId, String opener = 'Sok Cashier'}) => Shift(
      id: 7,
      status: status,
      startTime: DateTime(2026, 10, 6, 9),
      openingFloat: 100,
      closingCash: closing,
      expectedCash: 150,
      variance: closing == null ? null : 99,
      openedById: openedById,
      openedByName: opener,
      closedByName: closing != null ? 'Boss' : null,
      registerCode: 'POS-01',
    );

class _NoEvents extends CashEventService {
  @override
  Future<List<CashEvent>> fetchByShift(int shiftId) async => [];
  @override
  Future<CashEvent> createForShift({required int shiftId, required CashEventType type, required double amount, String? reason}) =>
      throw UnimplementedError();
}

class _Devices extends DeviceRegisterService {
  _Devices() : super(ApiService());
  @override
  Future<DeviceRegisterContext> fetchCurrent() async =>
      const DeviceRegisterContext(deviceKnown: true, deviceBound: true, registerId: 1, registerCode: 'POS-01', registerName: 'Front');
}

User _user(List<String> roles, {String email = 'boss@k', List<String>? permissions}) =>
    User(id: _meId, email: email, fullName: 'Boss', roles: roles, permissions: permissions ?? permissionsForRoles(roles));

Future<void> _pump(WidgetTester tester, _FakeShifts shifts, User user) async {
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      shiftServiceProvider.overrideWithValue(shifts),
      cashEventServiceProvider.overrideWithValue(_NoEvents()),
      deviceRegisterServiceProvider.overrideWithValue(_Devices()),
      currentUserProvider.overrideWithValue(user),
    ],
    child: const MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: ShiftScreen(),
    ),
  ));
  await tester.pumpAndSettle();
}

Finder _k(String key) => find.byKey(ValueKey(key));

Future<void> _openForceDialog(WidgetTester tester) async {
  await tester.tap(_k('force-close-shift'));
  await tester.pumpAndSettle();
}

Future<void> _fill(WidgetTester tester, {String count = '155', String reason = 'Cashier left', String email = 'boss@k', String password = 'secret'}) async {
  await tester.enterText(_k('close-shift-count'), count);
  await tester.pump(const Duration(milliseconds: 400)); // preview debounce
  await tester.enterText(_k('force-close-reason'), reason);
  await tester.enterText(_k('force-close-email'), email);
  await tester.enterText(_k('force-close-password'), password);
  await tester.pumpAndSettle();
}

Future<void> _submit(WidgetTester tester) async {
  await tester.tap(_k('close-shift-submit'));
  await tester.pumpAndSettle();
}

void main() {
  group('who is offered Force Close', () {
    test('access rules reuse the shift-management group and only apply to another cashier\'s shift', () {
      expect(ShiftAccess.canForceClose(_user(['MANAGER'])), isTrue);
      expect(ShiftAccess.canForceClose(_user(['OWNER'])), isTrue);
      expect(ShiftAccess.canForceClose(_user(['CASHIER'], permissions: ['SHIFTS_CURRENT_FORCE_CLOSE'])), isTrue);
      expect(ShiftAccess.canForceClose(_user(['CASHIER'], permissions: ['SHIFT_MANAGE'])), isFalse, reason: 'purged');
      expect(ShiftAccess.canForceClose(_user(['CASHIER'])), isFalse);
      expect(ShiftAccess.canForceClose(null), isFalse);
      expect(ShiftAccess.isOthersShift(_user(['MANAGER']), _cashierId), isTrue);
      expect(ShiftAccess.isOthersShift(_user(['MANAGER']), _meId), isFalse);
      expect(ShiftAccess.isOthersShift(_user(['MANAGER']), null), isFalse);
    });

    testWidgets('a cashier sees the normal Close Shift on their own shift - no Force Close', (tester) async {
      await _pump(tester, _FakeShifts(active: _shift(openedById: _meId)), _user(['CASHIER']));
      expect(find.widgetWithText(ElevatedButton, 'Close Shift'), findsOneWidget);
      expect(find.text('Force Close Shift'), findsNothing);
    });

    testWidgets('a cashier is never offered Force Close, even if the shift on screen is someone else\'s', (tester) async {
      await _pump(tester, _FakeShifts(active: _shift()), _user(['CASHIER']));
      expect(_k('force-close-shift'), findsNothing);
      expect(find.text('Force Close Shift'), findsNothing);
    });

    testWidgets('a manager closing their OWN shift gets the normal Close Shift', (tester) async {
      await _pump(tester, _FakeShifts(active: _shift(openedById: _meId)), _user(['MANAGER']));
      expect(find.widgetWithText(ElevatedButton, 'Close Shift'), findsOneWidget);
      expect(_k('force-close-shift'), findsNothing);
    });

    testWidgets('a manager viewing another cashier\'s shift gets Force Close Shift', (tester) async {
      await _pump(tester, _FakeShifts(active: _shift()), _user(['MANAGER']));
      expect(find.widgetWithText(ElevatedButton, 'Force Close Shift'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Close Shift'), findsNothing);
    });

    testWidgets('a pending shift is not force-closable: only the approve / recount path exists', (tester) async {
      await _pump(tester, _FakeShifts(active: _shift(status: 'PENDING_APPROVAL', closing: 170)), _user(['MANAGER']));
      expect(_k('pending-shift-card'), findsOneWidget);
      expect(_k('force-close-shift'), findsNothing);
    });
  });

  group('the force-close dialog', () {
    testWidgets('opens with manager fields, an obscured password, and nothing filled in but the e-mail', (tester) async {
      final fake = _FakeShifts(active: _shift());
      await _pump(tester, fake, _user(['MANAGER']));
      await _openForceDialog(tester);

      expect(_k('force-close-dialog'), findsOneWidget);
      expect(find.textContaining("Sok Cashier"), findsWidgets); // whose shift it is
      expect(tester.widget<TextField>(_k('force-close-password')).obscureText, isTrue);
      expect(tester.widget<TextField>(_k('force-close-password')).controller!.text, isEmpty); // never auto-filled
      expect(tester.widget<TextField>(_k('force-close-email')).controller!.text, 'boss@k');
      expect(tester.widget<TextField>(_k('close-shift-count')).controller!.text, isEmpty);
      expect(tester.widget<ElevatedButton>(_k('close-shift-submit')).onPressed, isNull);
    });

    testWidgets('the count, reason, e-mail and password are all required', (tester) async {
      await _pump(tester, _FakeShifts(active: _shift()), _user(['MANAGER']));
      await _openForceDialog(tester);
      bool enabled() => tester.widget<ElevatedButton>(_k('close-shift-submit')).onPressed != null;

      await _fill(tester, count: '');
      expect(enabled(), isFalse);
      await _fill(tester, reason: '   ');
      expect(enabled(), isFalse);
      await _fill(tester, email: '');
      expect(enabled(), isFalse);
      await _fill(tester, password: '');
      expect(enabled(), isFalse);
      await _fill(tester);
      expect(enabled(), isTrue);
    });

    testWidgets('the figures shown are the server\'s - the POS does no arithmetic', (tester) async {
      final fake = _FakeShifts(active: _shift());
      await _pump(tester, fake, _user(['MANAGER']));
      await _openForceDialog(tester);
      await _fill(tester, count: '155');
      expect(find.textContaining('99'), findsWidgets); // server variance (155 - 150 would be 5)
      expect(_k('close-shift-needs-approval'), findsOneWidget);
      expect(fake.calls, contains('preview 155.0'));
      expect(fake.calls.where((c) => c.startsWith('force')), isEmpty); // a preview closes nothing
    });
  });

  group('sending it', () {
    testWidgets('success: one request with the manager credentials, then the screen shows no open shift', (tester) async {
      final fake = _FakeShifts(active: _shift());
      await _pump(tester, fake, _user(['MANAGER']));
      await _openForceDialog(tester);
      await _fill(tester);
      await _submit(tester);

      expect(fake.calls.where((c) => c.startsWith('force')), ['force 7 155.0 boss@k secret Cashier left']);
      expect(find.text('Shift force closed'), findsOneWidget);
      expect(find.text('No open shift'), findsOneWidget);
      expect(_k('force-close-dialog'), findsNothing);
    });

    testWidgets('the server may still answer PENDING_APPROVAL: the screen then shows the locked register', (tester) async {
      final fake = _FakeShifts(active: _shift())..forceResult = _shift(status: 'PENDING_APPROVAL', closing: 300);
      await _pump(tester, fake, _user(['MANAGER']));
      await _openForceDialog(tester);
      await _fill(tester, count: '300');
      await _submit(tester);
      expect(_k('pending-shift-card'), findsOneWidget);
      expect(find.textContaining('Sent for manager approval'), findsOneWidget);
    });

    testWidgets('not permitted (403): says so, closes the dialog, sends once, never retries', (tester) async {
      final fake = _FakeShifts(active: _shift())..forceError = ApiException('Access forbidden', statusCode: 403);
      await _pump(tester, fake, _user(['MANAGER']));
      await _openForceDialog(tester);
      await _fill(tester);
      await _submit(tester);
      expect(find.text('You do not have permission to force close this shift.'), findsOneWidget);
      expect(fake.calls.where((c) => c.startsWith('force')), hasLength(1));
      expect(_k('force-close-dialog'), findsNothing);
    });

    testWidgets('wrong manager credentials: the server\'s refusal is shown, the dialog stays, the password is cleared', (tester) async {
      final fake = _FakeShifts(active: _shift())..forceError = ApiException('Invalid manager credentials', statusCode: 400);
      await _pump(tester, fake, _user(['MANAGER']));
      await _openForceDialog(tester);
      await _fill(tester, password: 'wrong');
      await _submit(tester);

      expect(find.textContaining('Invalid manager credentials'), findsOneWidget);
      expect(_k('force-close-dialog'), findsOneWidget);
      expect(tester.widget<TextField>(_k('force-close-password')).controller!.text, isEmpty);
      expect(fake.calls.where((c) => c.startsWith('force')), hasLength(1)); // no automatic retry
    });

    testWidgets('already closed meanwhile: the screen is refreshed and says it is no longer open', (tester) async {
      final fake = _FakeShifts(active: _shift())
        ..forceError = ApiException('Shift not open', statusCode: 400)
        ..failureChangesActive = true
        ..activeAfterFailure = null;
      await _pump(tester, fake, _user(['MANAGER']));
      await _openForceDialog(tester);
      await _fill(tester);
      await _submit(tester);

      expect(find.textContaining('no longer open'), findsOneWidget);
      expect(find.text('No open shift'), findsOneWidget); // re-read
      expect(fake.calls.where((c) => c.startsWith('force')), hasLength(1));
    });

    testWidgets('it went to approval meanwhile: the refresh shows the pending lock, nothing is re-sent', (tester) async {
      final fake = _FakeShifts(active: _shift())
        ..forceError = ApiException('Shift not open', statusCode: 400)
        ..failureChangesActive = true
        ..activeAfterFailure = _shift(status: 'PENDING_APPROVAL', closing: 300);
      await _pump(tester, fake, _user(['MANAGER']));
      await _openForceDialog(tester);
      await _fill(tester);
      await _submit(tester);
      expect(_k('pending-shift-card'), findsOneWidget);
      expect(_k('force-close-shift'), findsNothing);
      expect(fake.calls.where((c) => c.startsWith('force')), hasLength(1));
    });

    testWidgets('a register mismatch is shown as the server words it and is not retried', (tester) async {
      final fake = _FakeShifts(active: _shift())
        ..forceError = ApiException('This device is bound to a different register than the one requested', statusCode: 400);
      await _pump(tester, fake, _user(['MANAGER']));
      await _openForceDialog(tester);
      await _fill(tester);
      await _submit(tester);
      expect(find.textContaining('different register'), findsOneWidget);
      expect(fake.calls.where((c) => c.startsWith('force')), hasLength(1));
    });

    testWidgets('cancelling sends nothing', (tester) async {
      final fake = _FakeShifts(active: _shift());
      await _pump(tester, fake, _user(['MANAGER']));
      await _openForceDialog(tester);
      await _fill(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(fake.calls.where((c) => c.startsWith('force')), isEmpty);
    });
  });
}
