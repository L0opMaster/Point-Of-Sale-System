// The role editor for someone who may not hand out the infrastructure permissions (an owner): `GET /api/roles/access` names them, the tree shows
// them as they are and cannot move them, so a save never meets the server's 403 and a role never loses one it held.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/admin_fixtures.dart';
import 'support/fake_backend.dart';

const List<String> _roleAdmin = [...adminPermissions, 'ROLES_CREATE', 'ROLES_GRANT_ALL'];
const List<String> _locked = ['DEVICE_TERMINATE_ALL', 'SHIFTS_REGISTERS_BIND_DEVICE', 'SHIFTS_REGISTERS_MANAGE', 'STORE_MANAGE'];

const List<Map<String, String>> _catalogue = [
  {'name': 'POS_REGISTER_VIEW'},
  {'name': 'SHIFTS_REGISTERS_VIEW'},
  {'name': 'SHIFTS_REGISTERS_MANAGE'},
  {'name': 'SHIFTS_REGISTERS_BIND_DEVICE'},
  {'name': 'STORE_MANAGE'},
  {'name': 'DEVICE_TERMINATE'},
  {'name': 'DEVICE_TERMINATE_ALL'},
];

Map<String, Object> _routes({List<String> locked = _locked}) => {
      '/api/permissions': _catalogue,
      '/api/roles/access': {'editable': ['MANAGER', 'SYSTEM_ADMIN'], 'assignable': ['MANAGER'], 'lockedPermissions': locked},
      '/api/roles': [
        {'id': 1, 'name': 'OWNER', 'permissions': <Object>[]},
        // holds one locked permission, and does not hold another
        {'id': 3, 'name': 'MANAGER', 'permissions': [{'name': 'SHIFTS_REGISTERS_VIEW'}, {'name': 'SHIFTS_REGISTERS_MANAGE'}]},
        {'id': 4, 'name': 'SYSTEM_ADMIN', 'permissions': [{'name': 'POS_REGISTER_VIEW'}, {'name': 'STORE_MANAGE'}, {'name': 'DEVICE_TERMINATE_ALL'}]},
      ],
      'PUT /api/roles/3/permissions': {'id': 3, 'name': 'MANAGER', 'permissions': <Object>[]},
      'PUT /api/roles/3/permissions/grant-all': {'id': 3, 'name': 'MANAGER', 'permissions': [{'name': 'SHIFTS_REGISTERS_MANAGE'}, {'name': 'DEVICE_TERMINATE'}]},
      'POST /api/roles': {'id': 9, 'name': 'IT_HELPER', 'permissions': <Object>[]},
    };

Future<FakeBackend> _open(WidgetTester tester, {List<String> locked = _locked}) async {
  final backend = await pumpAdmin(tester, permissions: _roleAdmin, extra: _routes(locked: locked));
  await openAdminPage(tester, 'accessRole');
  await tester.tap(find.byKey(const ValueKey('role-open-MANAGER')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('perm-expand-all')));
  await tester.pumpAndSettle();
  return backend;
}

CheckboxListTile _row(WidgetTester tester, String permission) => tester.widget<CheckboxListTile>(find.byKey(ValueKey('perm-$permission')));

Set<String> _saved(FakeBackend b) => {...(lastBody(b, 'PUT', '/api/roles/3/permissions')['permissions'] as List<dynamic>).cast<String>()};

Future<void> _save(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const ValueKey('form-save')));
  await tester.tap(find.byKey(const ValueKey('form-save')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a locked permission shows the state the role has it in and cannot move, the others can', (tester) async {
    await _open(tester);
    expect(_row(tester, 'SHIFTS_REGISTERS_MANAGE').value, isTrue, reason: 'the role holds it');
    expect(_row(tester, 'STORE_MANAGE').value, isFalse, reason: 'the role does not');
    for (final String p in _locked) {
      expect(_row(tester, p).onChanged, isNull, reason: p);
    }
    expect(find.text('Only a platform administrator (Super Admin) can change this'), findsNWidgets(_locked.length));
    expect(_row(tester, 'DEVICE_TERMINATE').onChanged, isNotNull, reason: 'an owner may hand out the emergency stop');
  });

  testWidgets('the group checkbox ticks everything else and adds no locked permission', (tester) async {
    final FakeBackend b = await _open(tester);
    final Finder group = find.ancestor(of: find.byKey(const ValueKey('perm-SHIFTS_REGISTERS_VIEW')), matching: find.byType(Card)).first;
    final Finder master = find.descendant(of: group, matching: find.byType(Checkbox)).first;
    await tester.ensureVisible(master);
    await tester.tap(master);
    await tester.pumpAndSettle();
    await _save(tester);
    final Set<String> saved = _saved(b);
    expect(saved.contains('SHIFTS_REGISTERS_MANAGE'), isTrue, reason: 'held: kept');
    expect(saved.contains('SHIFTS_REGISTERS_BIND_DEVICE'), isFalse, reason: 'not held: not added');
  });

  testWidgets('clearing a screen keeps the locked action nested under it, so the server sees no change to it', (tester) async {
    final FakeBackend b = await _open(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('perm-SHIFTS_REGISTERS_VIEW')));
    await tester.tap(find.byKey(const ValueKey('perm-SHIFTS_REGISTERS_VIEW')));
    await tester.pumpAndSettle();
    await _save(tester);
    expect(_saved(b), {'SHIFTS_REGISTERS_MANAGE'});
  });

  testWidgets('a system administrator has nothing locked', (tester) async {
    await _open(tester, locked: const []);
    for (final String p in _locked) {
      expect(_row(tester, p).onChanged, isNotNull, reason: p);
    }
  });

  testWidgets('Grant all says what it leaves out, and counts only what the role will hold', (tester) async {
    await _open(tester);
    await tester.tap(find.byKey(const ValueKey('role-grant-all')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Permissions only a system administrator can grant are not included.'), findsOneWidget);
    // 7 offered, 3 locked ones the role does not hold
    expect(find.textContaining('all 4 permissions'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('grant-all-go')));
    await tester.pumpAndSettle();
    expect(find.text('MANAGER now has every permission you can grant'), findsOneWidget);
  });

  testWidgets('a new role copied from one that holds locked permissions leaves them out, and says so', (tester) async {
    final FakeBackend b = await pumpAdmin(tester, permissions: _roleAdmin, extra: _routes());
    await openAdminPage(tester, 'accessRole');
    await tester.tap(find.byKey(const ValueKey('roles-new')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('new-role-name')), 'it helper');
    await tester.pump();
    expect(find.byKey(const ValueKey('new-role-copy-restricted')), findsNothing);
    await pickOption(tester, find.byKey(const ValueKey('new-role-copy-from')), 'A copy of SYSTEM_ADMIN (3)');
    expect(find.byKey(const ValueKey('new-role-copy-restricted')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('new-role-create')));
    await tester.pumpAndSettle();
    expect(lastBody(b, 'POST', '/api/roles')['permissions'], ['POS_REGISTER_VIEW']);
  });
}
