import 'fixtures/role_permissions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/models/register_option.dart';
import 'package:frontend_flutter_pos/core/models/store_type.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/store_admin_service.dart';
import 'package:frontend_flutter_pos/features/pos/screens/stores_registers_screen.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';

/// Settings -> Stores & Registers: lists stores with their registers, creates/edits both, switches a register on or
/// off, shows the server's refusal, and offers nothing to a cashier.
class _FakeAdmin extends StoreAdminService {
  _FakeAdmin() : super(ApiService());

  final List<StoreRecord> stores = [const StoreRecord(id: 1, name: 'Main Store', address: 'Phnom Penh', phone: '012')];
  final List<Map<String, dynamic>> registers = [
    {'id': 1, 'storeId': 1, 'storeName': 'Main Store', 'code': 'REG1', 'name': 'Front', 'active': true, 'inUse': false},
  ];
  final List<String> calls = [];
  Object? failNextWith;
  int unbindCount = 2;
  int _next = 10;

  void _maybeFail() {
    final f = failNextWith;
    if (f != null) {
      failNextWith = null;
      throw f;
    }
  }

  @override
  Future<List<StoreRecord>> listStores() async => List.of(stores);

  @override
  Future<List<RegisterOption>> listRegisters() async => registers.map(RegisterOption.fromJson).toList();

  @override
  Future<StoreRecord> createStore({
    required String name,
    String? address,
    String? phone,
    StoreType storeType = StoreType.restaurant,
  }) async {
    calls.add('createStore $name|${address ?? ''}|${phone ?? ''}');
    _maybeFail();
    final s = StoreRecord(id: _next++, name: name, address: address, phone: phone, storeType: storeType);
    stores.add(s);
    return s;
  }

  @override
  Future<StoreRecord> updateStore(
    int id, {
    required String name,
    String? address,
    String? phone,
    StoreType? storeType,
  }) async {
    calls.add('updateStore $id $name');
    _maybeFail();
    final i = stores.indexWhere((s) => s.id == id);
    stores[i] = StoreRecord(
      id: id,
      name: name,
      address: address,
      phone: phone,
      storeType: storeType ?? stores[i].storeType,
    );
    return stores[i];
  }

  @override
  Future<RegisterOption> createRegister({required int storeId, required String code, required String name}) async {
    calls.add('createRegister $storeId $code $name');
    _maybeFail();
    final r = {'id': _next++, 'storeId': storeId, 'storeName': 'Main Store', 'code': code, 'name': name, 'active': true, 'inUse': false};
    registers.add(r);
    return RegisterOption.fromJson(r);
  }

  @override
  Future<int> unbindAllDevices(int storeId) async {
    calls.add('unbindAll $storeId');
    _maybeFail();
    return unbindCount;
  }

  @override
  Future<RegisterOption> updateRegister(int id, {String? name, bool? active}) async {
    calls.add('updateRegister $id name=$name active=$active');
    _maybeFail();
    final r = registers.firstWhere((x) => x['id'] == id);
    if (name != null) r['name'] = name;
    if (active != null) r['active'] = active;
    return RegisterOption.fromJson(r);
  }
}

User _user(List<String> roles) => User(id: 1, email: 'u@k', fullName: 'U', roles: roles, permissions: roles.contains('ADMIN') ? const ['STORE_MANAGE', 'SHIFTS_REGISTERS_VIEW', 'SHIFTS_REGISTERS_MANAGE'] : permissionsForRoles(roles));

Finder _k(String key) => find.byKey(ValueKey(key));

Future<void> _pump(WidgetTester tester, _FakeAdmin fake, User user) async {
  tester.view.physicalSize = const Size(900, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      storeAdminServiceProvider.overrideWithValue(fake),
      currentUserProvider.overrideWithValue(user),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const StoresRegistersScreen(),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> _fill(WidgetTester tester, String key, String text) async {
  await tester.enterText(_k('stores-form-$key'), text);
}

void main() {
  group('unbind all devices', () {
    User withPerms(List<String> p) => User(id: 1, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: p);

    testWidgets('DEVICE_TERMINATE_ALL holders see it on each store; confirming calls the store endpoint and reports the count', (tester) async {
      final fake = _FakeAdmin();
      await _pump(tester, fake, _user(['SYSTEM_ADMIN']));
      expect(_k('store-unbind-all-1'), findsOneWidget);
      await tester.tap(_k('store-unbind-all-1'));
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold).first));
      expect(find.text(l10n.storesRegistersUnbindAllTitle('Main Store')), findsOneWidget);
      expect(fake.calls, isEmpty); // nothing before the confirmation
      await tester.tap(_k('stores-unbind-all-confirm'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['unbindAll 1']);
      expect(find.text(l10n.storesRegistersUnbindAllDone(2)), findsOneWidget);
    });

    testWidgets('cancelling the dialog calls nothing', (tester) async {
      final fake = _FakeAdmin();
      await _pump(tester, fake, _user(['SYSTEM_ADMIN']));
      await tester.tap(_k('store-unbind-all-1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppLocalizations.of(tester.element(find.byType(Scaffold).first)).commonCancel));
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty);
      expect(_k('stores-unbind-all-dialog'), findsNothing);
    });

    testWidgets('a manager (DEVICE_TERMINATE only) and an admin without the _ALL permission are not offered it', (tester) async {
      await _pump(tester, _FakeAdmin(), _user(['MANAGER']));
      expect(_k('store-unbind-all-1'), findsNothing);
      await _pump(tester, _FakeAdmin(), withPerms(const ['SHIFTS_REGISTERS_MANAGE', 'STORE_MANAGE', 'DEVICE_TERMINATE']));
      expect(_k('store-unbind-all-1'), findsNothing);
    });

    testWidgets('the PERM_ prefix is accepted, and SYSTEM_ADMIN (no register-manage right) can open the screen to use it', (tester) async {
      await _pump(tester, _FakeAdmin(), withPerms(const ['PERM_DEVICE_TERMINATE_ALL']));
      expect(_k('stores-not-allowed'), findsNothing);
      expect(_k('store-unbind-all-1'), findsOneWidget);
      await _pump(tester, _FakeAdmin(), _user(['SYSTEM_ADMIN']));
      expect(_k('store-unbind-all-1'), findsOneWidget);
    });

    testWidgets('a refusal (active shift) shows the server reason and the list is unchanged', (tester) async {
      final fake = _FakeAdmin()
        ..failNextWith = ApiException('This device cannot be unbound while register REG1 has an active shift (open, or waiting for manager approval)', statusCode: 400);
      await _pump(tester, fake, _user(['SYSTEM_ADMIN']));
      await tester.tap(_k('store-unbind-all-1'));
      await tester.pumpAndSettle();
      await tester.tap(_k('stores-unbind-all-confirm'));
      await tester.pumpAndSettle();
      expect(find.textContaining('active shift'), findsOneWidget);
      expect(_k('store-unbind-all-1'), findsOneWidget);
    });

    testWidgets('a 403 shows the permission message', (tester) async {
      final fake = _FakeAdmin()..failNextWith = ApiException('Access forbidden', statusCode: 403);
      await _pump(tester, fake, _user(['SYSTEM_ADMIN']));
      await tester.tap(_k('store-unbind-all-1'));
      await tester.pumpAndSettle();
      await tester.tap(_k('stores-unbind-all-confirm'));
      await tester.pumpAndSettle();
      expect(find.text(AppLocalizations.of(tester.element(find.byType(Scaffold).first)).storesRegistersForbidden), findsOneWidget);
    });
  });

  testWidgets('a system administrator sees each store with its registers', (tester) async {
    await _pump(tester, _FakeAdmin(), _user(['SYSTEM_ADMIN']));
    expect(find.text('Main Store'), findsOneWidget);
    expect(find.text('Phnom Penh · 012'), findsOneWidget);
    expect(find.textContaining('REG1'), findsOneWidget);
    expect(_k('stores-add-store'), findsOneWidget);
  });

  // V207: stores and registers are the administrator's. Whoever else reads them sees them and is offered nothing.
  for (final role in ['OWNER', 'MANAGER']) {
    testWidgets('$role reads stores and registers and is offered no way to change them', (tester) async {
      await _pump(tester, _FakeAdmin(), _user([role]));
      expect(find.text('Main Store'), findsOneWidget);
      expect(find.textContaining('REG1'), findsOneWidget);
      expect(_k('stores-add-store'), findsNothing);
      expect(_k('store-edit-1'), findsNothing);
      expect(_k('store-add-register-1'), findsNothing);
      expect(_k('register-active-1'), findsNothing);
      expect(_k('register-status-1'), findsOneWidget, reason: 'the state still reads');
      expect(_k('store-unbind-all-1'), findsNothing);
    });
  }

  testWidgets('an admin is offered store creation', (tester) async {
    await _pump(tester, _FakeAdmin(), _user(['ADMIN']));
    expect(_k('stores-add-store'), findsOneWidget);
    expect(_k('store-edit-1'), findsOneWidget);
  });

  testWidgets('a cashier is offered nothing and nothing is requested', (tester) async {
    final fake = _FakeAdmin();
    await _pump(tester, fake, _user(['CASHIER']));
    expect(_k('stores-not-allowed'), findsOneWidget);
    expect(_k('stores-add-store'), findsNothing);
    expect(fake.calls, isEmpty);
  });

  testWidgets('adding a store sends its name, address and phone and shows it', (tester) async {
    final fake = _FakeAdmin();
    await _pump(tester, fake, _user(['SYSTEM_ADMIN']));
    await tester.tap(_k('stores-add-store'));
    await tester.pumpAndSettle();
    await _fill(tester, 'name', 'Branch 2');
    await _fill(tester, 'address', 'Siem Reap');
    await tester.tap(_k('stores-form-save'));
    await tester.pumpAndSettle();
    expect(fake.calls, ['createStore Branch 2|Siem Reap|']);
    expect(find.text('Branch 2'), findsOneWidget);
  });

  testWidgets('a store needs a name: nothing is sent without one', (tester) async {
    final fake = _FakeAdmin();
    await _pump(tester, fake, _user(['SYSTEM_ADMIN']));
    await tester.tap(_k('stores-add-store'));
    await tester.pumpAndSettle();
    await tester.tap(_k('stores-form-save'));
    await tester.pumpAndSettle();
    expect(find.text('Required'), findsOneWidget);
    expect(fake.calls, isEmpty);
  });

  testWidgets('adding a register creates it in that store with code and name', (tester) async {
    final fake = _FakeAdmin();
    await _pump(tester, fake, _user(['SYSTEM_ADMIN']));
    await tester.tap(_k('store-add-register-1'));
    await tester.pumpAndSettle();
    await _fill(tester, 'code', 'REG2');
    await _fill(tester, 'name', 'Bar');
    await tester.tap(_k('stores-form-save'));
    await tester.pumpAndSettle();
    expect(fake.calls, ['createRegister 1 REG2 Bar']);
    expect(find.textContaining('REG2'), findsOneWidget);
  });

  testWidgets('switching a register off sends only the active flag', (tester) async {
    final fake = _FakeAdmin();
    await _pump(tester, fake, _user(['SYSTEM_ADMIN']));
    await tester.tap(_k('register-active-1'));
    await tester.pumpAndSettle();
    expect(fake.calls, ['updateRegister 1 name=null active=false']);
    expect(tester.widget<Switch>(_k('register-active-1')).value, isFalse);
  });

  testWidgets('renaming a register sends only the name', (tester) async {
    final fake = _FakeAdmin();
    await _pump(tester, fake, _user(['SYSTEM_ADMIN']));
    await tester.tap(_k('register-edit-1'));
    await tester.pumpAndSettle();
    await _fill(tester, 'name', 'Front counter');
    await tester.tap(_k('stores-form-save'));
    await tester.pumpAndSettle();
    expect(fake.calls, ['updateRegister 1 name=Front counter active=null']);
  });

  testWidgets('a 403 shows the permission message, and any other refusal shows the server reason', (tester) async {
    final fake = _FakeAdmin();
    await _pump(tester, fake, _user(['SYSTEM_ADMIN']));

    fake.failNextWith = ApiException('Access forbidden', statusCode: 403);
    await tester.tap(_k('stores-add-store'));
    await tester.pumpAndSettle();
    await _fill(tester, 'name', 'X');
    await tester.tap(_k('stores-form-save'));
    await tester.pumpAndSettle();
    expect(find.text('You do not have permission to do this.'), findsOneWidget);
    expect(find.text('X'), findsNothing, reason: 'a refused store is not shown');

    await tester.pump(const Duration(seconds: 5));
    fake.failNextWith = ApiException("Register code 'REG1' already exists in this store", statusCode: 400);
    await tester.tap(_k('store-add-register-1'));
    await tester.pumpAndSettle();
    await _fill(tester, 'code', 'REG1');
    await _fill(tester, 'name', 'Dup');
    await tester.tap(_k('stores-form-save'));
    await tester.pumpAndSettle();
    expect(find.textContaining("already exists in this store"), findsOneWidget);
  });

  // Registers: Add / Edit / the active switch need SHIFTS_REGISTERS_MANAGE; the list needs the
  // registers view (or any right that works on registers). The purged SETTINGS_MANAGE / SHIFT_MANAGE do nothing here.
  group('registers permissions', () {
    User holding(List<String> p) => User(id: 1, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: p);

    testWidgets('SHIFTS_REGISTERS_VIEW alone lists the registers read-only: status text, no switch, no Edit, no Add register', (tester) async {
      await _pump(tester, _FakeAdmin(), holding(['SHIFTS_REGISTERS_VIEW']));
      expect(find.textContaining('REG1'), findsOneWidget);
      expect(_k('register-status-1'), findsOneWidget);
      expect(_k('register-active-1'), findsNothing);
      expect(_k('register-edit-1'), findsNothing);
      expect(_k('store-add-register-1'), findsNothing);
      expect(_k('stores-add-store'), findsNothing);
    });

    testWidgets('SHIFTS_REGISTERS_MANAGE adds the switch, Edit and Add register', (tester) async {
      await _pump(tester, _FakeAdmin(), holding(['SHIFTS_REGISTERS_VIEW', 'SHIFTS_REGISTERS_MANAGE']));
      expect(_k('register-active-1'), findsOneWidget);
      expect(_k('register-edit-1'), findsOneWidget);
      expect(_k('store-add-register-1'), findsOneWidget);
      expect(_k('register-status-1'), findsNothing);
    });

    testWidgets('the purged SETTINGS_MANAGE and SHIFT_MANAGE no longer manage registers: the user is told they are not allowed', (tester) async {
      for (final p in ['SETTINGS_MANAGE', 'SHIFT_MANAGE', 'PERM_SHIFT_MANAGE']) {
        await _pump(tester, _FakeAdmin(), holding([p]));
        expect(_k('stores-not-allowed'), findsOneWidget, reason: p);
        expect(_k('register-edit-1'), findsNothing, reason: p);
        expect(_k('store-add-register-1'), findsNothing, reason: p);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('binding devices does not manage registers, but it opens the list', (tester) async {
      await _pump(tester, _FakeAdmin(), holding(['SHIFTS_REGISTERS_BIND_DEVICE']));
      expect(find.textContaining('REG1'), findsOneWidget);
      expect(_k('register-edit-1'), findsNothing);
      expect(_k('store-add-register-1'), findsNothing);
    });

    testWidgets('a user with none of these is told they are not allowed and nothing is requested', (tester) async {
      final fake = _FakeAdmin();
      await _pump(tester, fake, holding(['POS_REGISTER_SELL', 'SHIFTS_CURRENT_VIEW', 'SHIFTS_CASH_IN']));
      expect(_k('stores-not-allowed'), findsOneWidget);
      expect(fake.calls, isEmpty);
    });
  });
}
