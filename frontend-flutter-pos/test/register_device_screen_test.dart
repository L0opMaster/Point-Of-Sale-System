import 'fixtures/role_permissions.dart';
import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/models/device_register_context.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/device_register_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/device_register_service.dart';
import 'package:frontend_flutter_pos/core/services/register_binding_errors.dart';
import 'package:frontend_flutter_pos/core/services/terminal_id_service.dart';
import 'package:frontend_flutter_pos/core/utils/register_access.dart';
import 'package:frontend_flutter_pos/features/pos/screens/register_device_screen.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';
import 'package:frontend_flutter_pos/core/models/register_option.dart';
import 'package:frontend_flutter_pos/features/pos/models/cash_event_model.dart';
import 'package:frontend_flutter_pos/features/pos/models/shift_model.dart';
import 'package:frontend_flutter_pos/features/pos/screens/shift_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/cash_event_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/shift_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Phase 2B-2: Settings -> Register & POS Device.

const _store = {'id': 1, 'name': 'Main Store'};

Map<String, dynamic> _reg(int id, String code, String name, {int storeId = 1, String storeName = 'Main Store', bool active = true, bool inUse = false}) =>
    {'id': id, 'storeId': storeId, 'storeName': storeName, 'code': code, 'name': name, 'active': active, 'inUse': inUse};

/// A fake backend for the device endpoints: it owns the binding, like the real one, so a successful
/// bind/unbind is only visible through a fresh /api/devices/current.
class _FakeDevices extends DeviceRegisterService {
  _FakeDevices({int? boundRegisterId, this.known = true}) : super(ApiService()) {
    _bound = boundRegisterId;
  }

  final bool known;
  int? _bound;
  final List<Map<String, dynamic>> registers = [
    _reg(1, 'POS-01', 'Front Counter'),
    _reg(2, 'POS-02', 'Bar Counter'),
    _reg(3, 'POS-03', 'Other Store Counter', storeId: 2, storeName: 'Branch'),
    _reg(4, 'POS-04', 'Old Counter', active: false),
  ];
  int currentCalls = 0;
  final List<String> writes = [];

  /// Registers another POS device holds: binding one is refused like the real backend does, until it is force-unbound.
  final Set<int> heldByOther = {};
  Object? failForceUnbindWith;
  Object? failNextWith;
  Completer<void>? hold;

  Map<String, dynamic>? get _boundRegister =>
      _bound == null ? null : registers.firstWhere((r) => r['id'] == _bound);

  @override
  Future<DeviceRegisterContext> fetchCurrent() async {
    currentCalls++;
    final r = _boundRegister;
    return DeviceRegisterContext.fromJson({
      'terminalId': 'POS-test',
      'knownDevice': known,
      'bound': r != null,
      if (known)
        'device': {
          'deviceId': 10,
          'terminalId': 'POS-test',
          if (r != null) 'register': {'id': r['id'], 'code': r['code'], 'name': r['name'], 'storeId': r['storeId'], 'storeName': r['storeName'], 'active': r['active']},
        },
    });
  }

  @override
  Future<List<RegisterOption>> listRegisters() async => registers.map(RegisterOption.fromJson).toList();

  Future<void> _maybeFail() async {
    if (hold != null) await hold!.future;
    final f = failNextWith;
    if (f != null) {
      failNextWith = null;
      throw f;
    }
  }

  @override
  Future<void> bind(int deviceId, int registerId) async {
    writes.add('bind $deviceId $registerId');
    await _maybeFail();
    if (heldByOther.contains(registerId)) {
      throw ApiException('Register POS-0$registerId is already bound to device POS-other', statusCode: 400);
    }
    _bound = registerId;
  }

  @override
  Future<void> forceUnbindRegister(int registerId) async {
    writes.add('force-unbind $registerId');
    final f = failForceUnbindWith;
    if (f != null) throw f;
    heldByOther.remove(registerId);
  }

  @override
  Future<void> unbind(int deviceId) async {
    writes.add('unbind $deviceId');
    await _maybeFail();
    _bound = null;
  }
}

User _user(List<String> roles, [List<String>? permissions]) =>
    User(id: 1, email: 'u@k', fullName: 'U', roles: roles, permissions: permissions ?? permissionsForRoles(roles));

Future<void> _pump(WidgetTester tester, _FakeDevices fake, User user) async {
  tester.view.physicalSize = const Size(900, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      deviceRegisterServiceProvider.overrideWithValue(fake),
      currentUserProvider.overrideWithValue(user),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const RegisterDeviceScreen(),
    ),
  ));
  await tester.pumpAndSettle();
}

AppLocalizations _l10n(WidgetTester t) => AppLocalizations.of(t.element(find.byType(Scaffold).first));

Finder _k(String key) => find.byKey(ValueKey(key));

Future<void> _assignFlow(WidgetTester tester, String buttonKey, int optionId) async {
  await tester.tap(_k(buttonKey));
  await tester.pumpAndSettle();
  await tester.tap(_k('register-option-$optionId'));
  await tester.pumpAndSettle();
  await tester.tap(_k('register-picker-confirm'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TerminalIdService.resetMemoryForTesting();
    ApiService.boundRegisterId = null;
  });

  group('what is shown', () {
    testWidgets('a bound device shows its register, store and terminal - and a cashier gets no actions', (tester) async {
      await _pump(tester, _FakeDevices(boundRegisterId: 1), _user(['CASHIER']));
      expect(find.text('POS-01'), findsOneWidget);
      expect(find.text('Front Counter'), findsOneWidget);
      expect(find.text('Main Store'), findsOneWidget);
      expect(_k('register-device-status'), findsOneWidget);
      expect(tester.widget<SelectableText>(_k('register-device-terminal')).data, startsWith('POS-')); // device identity, separate
      expect(_k('register-assign'), findsNothing);
      expect(_k('register-change'), findsNothing);
      expect(_k('register-remove'), findsNothing);
      expect(find.byWidgetPredicate((w) => w is TextField), findsNothing); // the terminal id cannot be edited
    });

    testWidgets('an unbound device says Not assigned; a cashier is told to contact a manager and sees no Assign', (tester) async {
      await _pump(tester, _FakeDevices(), _user(['CASHIER']));
      final l10n = _l10n(tester);
      expect(_k('register-device-not-assigned'), findsOneWidget);
      expect(find.text(l10n.registerDeviceUnassignedInfo), findsOneWidget);
      expect(_k('register-device-contact-manager'), findsOneWidget);
      expect(_k('register-assign'), findsNothing);
    });

    testWidgets('a device the server does not know yet offers no binding, even to a manager', (tester) async {
      await _pump(tester, _FakeDevices(known: false), _user(['MANAGER']));
      expect(_k('register-device-unknown'), findsOneWidget);
      expect(_k('register-assign'), findsNothing);
    });
  });

  group('who may manage', () {
    test('SYSTEM_ADMIN and any role holding SHIFTS_REGISTERS_BIND_DEVICE yes; OWNER, MANAGER (V207) and CASHIER no; the purged SHIFT_MANAGE nothing', () {
      expect(RegisterAccess.canManageDeviceRegister(_user(['SYSTEM_ADMIN'])), isTrue);
      expect(RegisterAccess.canManageDeviceRegister(_user(['OWNER'])), isFalse);
      expect(RegisterAccess.canManageDeviceRegister(_user(['MANAGER'])), isFalse);
      expect(RegisterAccess.canManageDeviceRegister(_user(['ADMIN'], ['SHIFTS_REGISTERS_BIND_DEVICE'])), isTrue);
      expect(RegisterAccess.canManageDeviceRegister(_user(['CASHIER'], ['PERM_SHIFTS_REGISTERS_BIND_DEVICE'])), isTrue);
      expect(RegisterAccess.canManageDeviceRegister(_user(['CASHIER'], ['SHIFT_MANAGE'])), isFalse);
      expect(RegisterAccess.canManageDeviceRegister(_user(['CASHIER'], ['PERM_SHIFT_MANAGE'])), isFalse);
      expect(RegisterAccess.canManageDeviceRegister(_user(['CASHIER'], ['POS_REGISTER_SELL'])), isFalse);
      expect(RegisterAccess.canManageDeviceRegister(_user(['ACCOUNTANT'], ['REPORTS_SALES_VIEW'])), isFalse);
      expect(RegisterAccess.canManageDeviceRegister(null), isFalse);
    });

    for (final u in <String, User>{
      'SYSTEM_ADMIN': _user(['SYSTEM_ADMIN']),
      'ADMIN': _user(['ADMIN'], ['SHIFTS_REGISTERS_BIND_DEVICE']),
      'PERM_SHIFTS_REGISTERS_BIND_DEVICE': _user(['CASHIER'], ['PERM_SHIFTS_REGISTERS_BIND_DEVICE']),
    }.entries) {
      testWidgets('${u.key} is offered Assign Register on an unbound device', (tester) async {
        await _pump(tester, _FakeDevices(), u.value);
        expect(_k('register-assign'), findsOneWidget);
        expect(_k('register-device-contact-manager'), findsNothing);
      });
    }

    for (final role in ['CASHIER', 'MANAGER', 'OWNER']) {
      testWidgets('$role is not offered Assign on the same device', (tester) async {
        await _pump(tester, _FakeDevices(), _user([role]));
        expect(_k('register-assign'), findsNothing);
      });
    }
  });

  group('assign / change / remove', () {
    testWidgets('assign: pick, confirm with explicit buttons, backend called once, context refreshed without a restart', (tester) async {
      final fake = _FakeDevices();
      await _pump(tester, fake, _user(['SYSTEM_ADMIN']));
      final before = fake.currentCalls;
      final terminalBefore = await TerminalIdService.getOrCreate();

      await tester.tap(_k('register-assign'));
      await tester.pumpAndSettle();
      // inactive registers are not offered; an unbound device may take any active register, labelled with its store
      expect(_k('register-option-1'), findsOneWidget);
      expect(_k('register-option-2'), findsOneWidget);
      expect(_k('register-option-3'), findsOneWidget);
      expect(_k('register-option-4'), findsNothing);
      expect(find.textContaining('Branch'), findsOneWidget);
      await tester.tap(_k('register-option-1'));
      await tester.pumpAndSettle();
      await tester.tap(_k('register-picker-confirm'));
      await tester.pumpAndSettle();

      final l10n = _l10n(tester);
      expect(find.text(l10n.registerDeviceConfirmAssignTitle('POS-01 — Front Counter')), findsOneWidget);
      expect(find.text('OK'), findsNothing); // never an ambiguous button
      expect(find.descendant(of: _k('register-confirm-dialog'), matching: find.text(l10n.registerDeviceConfirmAssignAction)),
          findsOneWidget);
      expect(fake.writes, isEmpty); // nothing happens before the confirmation

      await tester.tap(_k('register-confirm-action'));
      await tester.pumpAndSettle();

      expect(fake.writes, ['bind 10 1']);
      expect(fake.currentCalls, greaterThan(before)); // refreshed from /api/devices/current
      expect(find.text('POS-01'), findsOneWidget);
      expect(_k('register-device-status'), findsOneWidget);
      expect(_k('register-change'), findsOneWidget);
      expect(await TerminalIdService.getOrCreate(), terminalBefore); // same device identity
    });

    testWidgets('cancelling the confirmation changes nothing', (tester) async {
      final fake = _FakeDevices();
      await _pump(tester, fake, _user(['SYSTEM_ADMIN']));
      await tester.tap(_k('register-assign'));
      await tester.pumpAndSettle();
      await tester.tap(_k('register-option-2'));
      await tester.pumpAndSettle();
      await tester.tap(_k('register-picker-confirm'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n(tester).commonCancel));
      await tester.pumpAndSettle();
      expect(fake.writes, isEmpty);
      expect(_k('register-device-not-assigned'), findsOneWidget);
    });

    testWidgets('change: only same-store registers other than the current one; confirmation names both; Shift line source updates', (tester) async {
      final fake = _FakeDevices(boundRegisterId: 1);
      await _pump(tester, fake, _user(['SYSTEM_ADMIN']));
      await tester.tap(_k('register-change'));
      await tester.pumpAndSettle();
      expect(_k('register-option-1'), findsNothing); // current
      expect(_k('register-option-3'), findsNothing); // another store: no cross-store move from this screen
      expect(_k('register-option-4'), findsNothing); // inactive
      expect(_k('register-option-2'), findsOneWidget);
      await tester.tap(_k('register-option-2'));
      await tester.pumpAndSettle();
      await tester.tap(_k('register-picker-confirm'));
      await tester.pumpAndSettle();
      final l10n = _l10n(tester);
      expect(find.text(l10n.registerDeviceConfirmChangeBody('POS-01 — Front Counter', 'POS-02 — Bar Counter')), findsOneWidget);
      await tester.tap(_k('register-confirm-action'));
      await tester.pumpAndSettle();

      expect(fake.writes, ['bind 10 2']);
      expect(find.text('POS-02'), findsOneWidget);
      expect(find.text('POS-01'), findsNothing);
    });

    testWidgets('remove: confirmation with its own wording, then Not assigned', (tester) async {
      final fake = _FakeDevices(boundRegisterId: 2);
      await _pump(tester, fake, _user(['ADMIN'], ['SHIFTS_REGISTERS_BIND_DEVICE']));
      await tester.tap(_k('register-remove'));
      await tester.pumpAndSettle();
      final l10n = _l10n(tester);
      expect(find.text(l10n.registerDeviceConfirmRemoveTitle), findsOneWidget);
      expect(find.descendant(of: _k('register-confirm-dialog'), matching: find.text(l10n.registerDeviceConfirmRemoveAction)),
          findsOneWidget);
      await tester.tap(_k('register-confirm-action'));
      await tester.pumpAndSettle();
      expect(fake.writes, ['unbind 10']);
      expect(_k('register-device-not-assigned'), findsOneWidget);
      expect(_k('register-assign'), findsOneWidget);
    });

    testWidgets('nothing is ever bound without a user action (opening the screen binds nothing)', (tester) async {
      final fake = _FakeDevices();
      await _pump(tester, fake, _user(['SYSTEM_ADMIN']));
      expect(fake.writes, isEmpty);
    });

    testWidgets('while an operation runs the buttons are disabled and a second tap sends nothing', (tester) async {
      final fake = _FakeDevices(boundRegisterId: 1)..hold = Completer<void>();
      await _pump(tester, fake, _user(['SYSTEM_ADMIN']));
      await _assignFlow(tester, 'register-change', 2);
      await tester.tap(_k('register-confirm-action'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text(_l10n(tester).registerDeviceChanging), findsOneWidget);
      expect(tester.widget<FilledButton>(_k('register-change')).onPressed, isNull);
      expect(tester.widget<OutlinedButton>(_k('register-remove')).onPressed, isNull);
      await tester.tap(_k('register-remove'), warnIfMissed: false);
      await tester.pump();
      expect(fake.writes, ['bind 10 2']); // exactly one request

      fake.hold!.complete();
      await tester.pumpAndSettle();
      expect(find.text('POS-02'), findsOneWidget);
    });
  });

  group('backend refusals are explained, not dumped', () {
    Future<AppLocalizations> failWith(WidgetTester tester, Object error, {int bound = 1}) async {
      final fake = _FakeDevices(boundRegisterId: bound)..failNextWith = error;
      await _pump(tester, fake, _user(['SYSTEM_ADMIN']));
      await _assignFlow(tester, 'register-change', 2);
      await tester.tap(_k('register-confirm-action'));
      await tester.pumpAndSettle();
      expect(find.text('POS-01'), findsOneWidget); // nothing changed
      return _l10n(tester);
    }

    testWidgets('403', (tester) async {
      final l10n = await failWith(tester, ApiException('Access forbidden', statusCode: 403));
      expect(find.text(l10n.registerDeviceErrForbidden), findsOneWidget);
    });

    testWidgets('active shift (open or pending approval)', (tester) async {
      final l10n = await failWith(
          tester,
          ApiException('This device cannot be rebound while register POS-01 has an active shift (open, or waiting for manager approval)',
              statusCode: 400));
      expect(find.text(l10n.registerDeviceErrActiveShift), findsOneWidget);
      expect(find.textContaining('waiting for manager approval'), findsOneWidget);
    });

    testWidgets('register already assigned to another device', (tester) async {
      final l10n = await failWith(tester, ApiException('Register POS-02 is already bound to device POS-x', statusCode: 400));
      expect(find.text(l10n.registerDeviceErrAlreadyAssigned), findsOneWidget);
    });

    testWidgets('inactive register', (tester) async {
      final l10n = await failWith(tester, ApiException('This register is inactive and cannot be bound', statusCode: 400));
      expect(find.text(l10n.registerDeviceErrInactive), findsOneWidget);
    });

    testWidgets('network failure', (tester) async {
      final l10n = await failWith(tester, ApiException('Connection timeout'));
      expect(find.text(l10n.registerDeviceErrNetwork), findsOneWidget);
    });

    testWidgets('500', (tester) async {
      final l10n = await failWith(tester, ApiException('Internal server error', statusCode: 500));
      expect(find.text(l10n.registerDeviceErrServer), findsOneWidget);
    });

    testWidgets('stale assignment (mismatch): explained and the context is re-read, the action is not retried', (tester) async {
      final fake = _FakeDevices(boundRegisterId: 1)
        ..failNextWith = ApiException(
            'The POS Register assignment has changed. The current Register information has been refreshed. Please try again.',
            statusCode: 400);
      await _pump(tester, fake, _user(['SYSTEM_ADMIN']));
      final before = fake.currentCalls;
      await _assignFlow(tester, 'register-change', 2);
      await tester.tap(_k('register-confirm-action'));
      await tester.pumpAndSettle();
      expect(find.text(_l10n(tester).registerDeviceErrMismatch), findsOneWidget);
      expect(fake.writes, ['bind 10 2']); // one attempt only
      expect(fake.currentCalls, greaterThan(before)); // refreshed
    });

    test('classification of the backend answers', () {
      RegisterBindingFailure c(ApiException e) => classifyRegisterBindingError(e);
      expect(c(ApiException('x', statusCode: 403)), RegisterBindingFailure.forbidden);
      expect(c(ApiException('...has an active shift (open, ...)', statusCode: 400)), RegisterBindingFailure.activeShift);
      expect(c(ApiException('Register A is already bound to device B', statusCode: 400)), RegisterBindingFailure.alreadyAssigned);
      expect(c(ApiException('Conflict', statusCode: 409)), RegisterBindingFailure.alreadyAssigned);
      expect(c(ApiException('This register is inactive', statusCode: 400)), RegisterBindingFailure.inactive);
      expect(c(ApiException('Resource not found', statusCode: 404)), RegisterBindingFailure.notFound);
      expect(c(ApiException('Network error')), RegisterBindingFailure.network);
      expect(c(ApiException('boom', statusCode: 500)), RegisterBindingFailure.server);
      expect(c(ApiException('other', statusCode: 400)), RegisterBindingFailure.other);
      expect(classifyRegisterBindingError(Exception('x')), RegisterBindingFailure.other);
    });
  });

  group('force unbind', () {
    Future<_FakeDevices> conflict(WidgetTester tester, User user, {int? bound}) async {
      final fake = _FakeDevices(boundRegisterId: bound)..heldByOther.add(2);
      await _pump(tester, fake, user);
      await _assignFlow(tester, bound == null ? 'register-assign' : 'register-change', 2);
      await tester.tap(_k('register-confirm-action'));
      await tester.pumpAndSettle();
      expect(find.text(_l10n(tester).registerDeviceErrAlreadyAssigned), findsOneWidget);
      return fake;
    }

    test('DEVICE_TERMINATE or DEVICE_TERMINATE_ALL, nothing else, decides who is offered it', () {
      expect(RegisterAccess.canForceUnbindDevice(_user(['SYSTEM_ADMIN'])), isTrue);
      expect(RegisterAccess.canForceUnbindDevice(_user(['SYSTEM_ADMIN'])), isTrue);
      expect(RegisterAccess.canForceUnbindDevice(_user(['SYSTEM_ADMIN'])), isTrue);
      expect(RegisterAccess.canForceUnbindDevice(_user(['CASHIER'], ['PERM_DEVICE_TERMINATE_ALL'])), isTrue);
      expect(RegisterAccess.canForceUnbindDevice(_user(['CASHIER'])), isFalse);
      expect(RegisterAccess.canForceUnbindDevice(_user(['MANAGER'], ['SHIFTS_REGISTERS_BIND_DEVICE'])), isFalse);
      expect(RegisterAccess.canForceUnbindDevice(null), isFalse);
    });

    testWidgets('the button shows under the "already assigned" error, and unbinds then retries the same assignment', (tester) async {
      final fake = await conflict(tester, _user(['SYSTEM_ADMIN']));
      expect(find.text('Force Unbind'), findsOneWidget);
      expect(fake.writes, ['bind 10 2']); // the refused attempt only: nothing unbound yet

      await tester.tap(_k('register-force-unbind'));
      await tester.pumpAndSettle();
      expect(fake.writes, ['bind 10 2']); // asks first
      await tester.tap(_k('register-confirm-action'));
      await tester.pumpAndSettle();

      expect(fake.writes, ['bind 10 2', 'force-unbind 2', 'bind 10 2']);
      expect(find.text('POS-02'), findsOneWidget); // now assigned to this device
      expect(_k('register-force-unbind'), findsNothing);
      expect(_k('register-device-failure'), findsNothing);
    });

    testWidgets('cancelling the confirmation unbinds nothing', (tester) async {
      final fake = await conflict(tester, _user(['SYSTEM_ADMIN']));
      await tester.tap(_k('register-force-unbind'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n(tester).commonCancel));
      await tester.pumpAndSettle();
      expect(fake.writes, ['bind 10 2']);
      expect(_k('register-force-unbind'), findsOneWidget);
    });

    testWidgets('works for a change of register too (the device keeps its store)', (tester) async {
      final fake = await conflict(tester, _user(['SYSTEM_ADMIN']), bound: 1);
      await tester.tap(_k('register-force-unbind'));
      await tester.pumpAndSettle();
      await tester.tap(_k('register-confirm-action'));
      await tester.pumpAndSettle();
      expect(fake.writes, ['bind 10 2', 'force-unbind 2', 'bind 10 2']);
      expect(find.text('POS-02'), findsOneWidget);
    });

    testWidgets('a user without a terminate permission sees the error but no button', (tester) async {
      final fake = await conflict(tester, _user(['CASHIER'], ['SHIFTS_REGISTERS_BIND_DEVICE']));
      expect(_k('register-force-unbind'), findsNothing);
      expect(fake.writes, ['bind 10 2']);
    });

    testWidgets('other errors (inactive, active shift) do not offer it', (tester) async {
      final fake = _FakeDevices()..failNextWith = ApiException('This register is inactive and cannot be bound', statusCode: 400);
      await _pump(tester, fake, _user(['SYSTEM_ADMIN']));
      await _assignFlow(tester, 'register-assign', 2);
      await tester.tap(_k('register-confirm-action'));
      await tester.pumpAndSettle();
      expect(find.text(_l10n(tester).registerDeviceErrInactive), findsOneWidget);
      expect(_k('register-force-unbind'), findsNothing);
    });

    testWidgets('a refused force unbind (active shift) is explained and the assignment is not retried', (tester) async {
      final fake = await conflict(tester, _user(['SYSTEM_ADMIN']));
      fake.failForceUnbindWith = ApiException(
          'This device cannot be unbound while register POS-02 has an active shift (open, or waiting for manager approval)',
          statusCode: 400);
      await tester.tap(_k('register-force-unbind'));
      await tester.pumpAndSettle();
      await tester.tap(_k('register-confirm-action'));
      await tester.pumpAndSettle();
      expect(fake.writes, ['bind 10 2', 'force-unbind 2']); // no second bind
      expect(find.text(_l10n(tester).registerDeviceErrActiveShift), findsOneWidget);
      expect(_k('register-force-unbind'), findsNothing);
      expect(find.text('POS-02'), findsNothing);
    });

    testWidgets('a 403 on the force unbind is shown as a permission error', (tester) async {
      final fake = await conflict(tester, _user(['SYSTEM_ADMIN']));
      fake.failForceUnbindWith = ApiException('Access forbidden', statusCode: 403);
      await tester.tap(_k('register-force-unbind'));
      await tester.pumpAndSettle();
      await tester.tap(_k('register-confirm-action'));
      await tester.pumpAndSettle();
      expect(find.text(_l10n(tester).registerDeviceErrForbidden), findsOneWidget);
      expect(fake.writes, ['bind 10 2', 'force-unbind 2']);
    });
  });

  group('the Shift screen follows the binding', () {
    testWidgets('its Register line changes when the device is rebound, with no restart', (tester) async {
      final fake = _FakeDevices(boundRegisterId: 1);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          deviceRegisterServiceProvider.overrideWithValue(fake),
          currentUserProvider.overrideWithValue(_user(['CASHIER'])),
          shiftServiceProvider.overrideWithValue(_NoShiftService()),
          cashEventServiceProvider.overrideWithValue(_NoCashEvents()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ShiftScreen(),
        ),
      ));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(tester.element(find.byType(ShiftScreen)));
      await container.read(deviceRegisterProvider.notifier).refresh();
      await tester.pumpAndSettle();
      expect(find.text('Register: POS-01'), findsOneWidget);

      await fake.bind(10, 2);
      await container.read(deviceRegisterProvider.notifier).refresh();
      await tester.pumpAndSettle();
      expect(find.text('Register: POS-02'), findsOneWidget);
      expect(find.text('Register: POS-01'), findsNothing);

      await fake.unbind(10);
      await container.read(deviceRegisterProvider.notifier).refresh();
      await tester.pumpAndSettle();
      expect(find.text('This POS device is not assigned to a register.'), findsOneWidget);
    });
  });

  group('a register mismatch never repeats a payment', () {
    test('one 400 mismatch = one request on the wire; the hook refreshes context with a GET only', () async {
      final requests = <RequestOptions>[];
      final adapter = _ScriptedAdapter((o) {
        requests.add(o);
        if (o.path.contains('/pay')) {
          return ResponseBody.fromString(
              '{"message":"This device is bound to a different register than the one requested (X-Register-Id conflicts with the device\'s register)"}',
              400,
              headers: {Headers.contentTypeHeader: ['application/json']});
        }
        return ResponseBody.fromString('{"terminalId":"POS-test","knownDevice":true,"bound":false}', 200,
            headers: {Headers.contentTypeHeader: ['application/json']});
      });
      final api = ApiService.forTesting(Dio(BaseOptions(baseUrl: 'http://pos.test'))..httpClientAdapter = adapter);
      ApiService.boundRegisterId = 1;
      var refreshed = 0;
      ApiService.onRegisterMismatch = () {
        refreshed++;
        // what the app does: re-read the device context (a GET), nothing else
        unawaited(api.get<Map<String, dynamic>>('/api/devices/current'));
      };
      addTearDown(() => ApiService.onRegisterMismatch = null);

      Object? error;
      try {
        await api.post<Map<String, dynamic>>('/api/pos/sales/5/pay', data: {'payments': []});
      } catch (e) {
        error = e;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(error, isA<ApiException>());
      expect((error! as ApiException).message, contains('assignment has changed'));
      expect(refreshed, 1);
      final payPosts = requests.where((r) => r.method == 'POST' && r.path.contains('/pay'));
      expect(payPosts, hasLength(1)); // never automatically retried
      expect(requests.where((r) => r.method == 'POST'), hasLength(1)); // the refresh posted nothing
      expect(requests.where((r) => r.path == '/api/devices/current'), hasLength(1));
    });
  });
  group('DEVICE_NOT_REGISTERED', () {
    test('opening a shift from an unbound device: the 400 code makes the app reload the device context (the gate closes)', () async {
      final adapter = _ScriptedAdapter((o) => ResponseBody.fromString(
          '{"message":"This device is not registered to a POS register. Ask a system administrator to assign it to a register first.","code":"DEVICE_NOT_REGISTERED"}',
          400,
          headers: {Headers.contentTypeHeader: ['application/json']}));
      final api = ApiService.forTesting(Dio(BaseOptions(baseUrl: 'http://pos.test'))..httpClientAdapter = adapter);
      var refreshed = 0;
      ApiService.onRegisterMismatch = () => refreshed++;
      addTearDown(() => ApiService.onRegisterMismatch = null);
      Object? error;
      try {
        await api.post<Map<String, dynamic>>('/api/shifts/open', data: {'openingCash': 0});
      } catch (e) {
        error = e;
      }
      expect(error, isA<ApiException>());
      expect((error! as ApiException).code, 'DEVICE_NOT_REGISTERED');
      expect(refreshed, 1);
    });
  });

  // Bind / change / unbind this device's register: SHIFTS_REGISTERS_BIND_DEVICE (the purged SETTINGS_MANAGE / SHIFT_MANAGE bind nothing).
  group('bind device permissions', () {
    User holding(List<String> p) => _user(['X'], p);

    testWidgets('SHIFTS_REGISTERS_BIND_DEVICE is offered Assign on an unbound device; the purged SETTINGS_MANAGE / SHIFT_MANAGE are not', (tester) async {
      for (final p in ['SHIFTS_REGISTERS_BIND_DEVICE', 'PERM_SHIFTS_REGISTERS_BIND_DEVICE']) {
        await _pump(tester, _FakeDevices(), holding([p]));
        expect(_k('register-assign'), findsOneWidget, reason: p);
        await tester.pumpWidget(const SizedBox());
      }
      for (final p in ['SETTINGS_MANAGE', 'SHIFT_MANAGE']) {
        await _pump(tester, _FakeDevices(), holding([p]));
        expect(_k('register-assign'), findsNothing, reason: p);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a registers view or manage right does not bind a device: no Assign, a manager is to be contacted', (tester) async {
      for (final p in ['SHIFTS_REGISTERS_VIEW', 'SHIFTS_REGISTERS_MANAGE', 'SHIFTS_CURRENT_VIEW', 'POS_REGISTER_SELL']) {
        await _pump(tester, _FakeDevices(), holding([p]));
        expect(_k('register-assign'), findsNothing, reason: p);
        expect(_k('register-device-contact-manager'), findsOneWidget, reason: p);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('on a bound device Change and Remove need the bind permission too', (tester) async {
      await _pump(tester, _FakeDevices(boundRegisterId: 1), holding(['SHIFTS_REGISTERS_BIND_DEVICE']));
      expect(_k('register-change'), findsOneWidget);
      expect(_k('register-remove'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await _pump(tester, _FakeDevices(boundRegisterId: 1), holding(['SHIFTS_REGISTERS_VIEW', 'SHIFTS_REGISTERS_MANAGE']));
      expect(_k('register-change'), findsNothing);
      expect(_k('register-remove'), findsNothing);
    });

    test('RegisterAccess: manage registers, bind device and view are three different rights', () {
      expect(RegisterAccess.canManageRegisters(holding(['SHIFTS_REGISTERS_MANAGE'])), isTrue);
      expect(RegisterAccess.canManageRegisters(holding(['SHIFTS_REGISTERS_BIND_DEVICE'])), isFalse);
      expect(RegisterAccess.canManageDeviceRegister(holding(['SHIFTS_REGISTERS_MANAGE'])), isFalse);
      expect(RegisterAccess.canViewRegisters(holding(['SHIFTS_REGISTERS_VIEW'])), isTrue);
      expect(RegisterAccess.canViewRegisters(holding(['SHIFTS_REGISTERS_MANAGE'])), isTrue, reason: 'managing needs the list');
      expect(RegisterAccess.canViewRegisters(holding(['SHIFTS_REGISTERS_BIND_DEVICE'])), isTrue);
      expect(RegisterAccess.canViewRegisters(holding(['SETTINGS_MANAGE'])), isFalse);
      expect(RegisterAccess.canViewRegisters(holding(['POS_REGISTER_SELL'])), isFalse);
      expect(RegisterAccess.canViewRegisters(null), isFalse);
    });
  });
}

class _NoShiftService extends ShiftService {
  _NoShiftService() : super(ApiService());
  @override
  Future<Shift?> getCurrentShift() async => null;
  @override
  Future<List<Shift>> getShiftHistory() async => const [];
  @override
  Future<Shift> openShift(double openingCash) => throw UnimplementedError();
  @override
  Future<Shift> closeShift(int shiftId, double closingCash) => throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> getClosePrecheck(int shiftId) async => const {};
}

class _NoCashEvents extends CashEventService {
  @override
  Future<List<CashEvent>> fetchByShift(int shiftId) async => [];
  @override
  Future<CashEvent> createForShift({
    required int shiftId,
    required CashEventType type,
    required double amount,
    String? reason,
  }) =>
      throw UnimplementedError();
}

class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this._respond);
  final ResponseBody Function(RequestOptions) _respond;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async =>
      _respond(options);

  @override
  void close({bool force = false}) {}
}
