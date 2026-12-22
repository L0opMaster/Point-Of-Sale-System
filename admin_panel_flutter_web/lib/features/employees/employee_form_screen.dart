import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/stores/store_scope.dart';
import '../../core/widgets/form_page.dart';
import '../access/access_api.dart';
import '../access/store_assignment_field.dart';
import '../shell/nav_state.dart';
import 'employees_provider.dart';

const List<String> _payTypes = ['MONTHLY', 'HOURLY', 'DAILY'];
const List<String> _statuses = ['ACTIVE', 'INACTIVE'];

/// The server's words for a refused request.
String apiErrorText(final Object e) => e is DioException ? AuthException.from(e, '$e').message : '$e';

/// Add / Edit Employee, ported from the POS's `CreateEmployee` as a desktop form: basic information in a two-column grid, notes below it;
/// position & payroll, the store and the user account in cards on the right.
///
/// * The salary field needs HR_EMPLOYEES_SALARY_VIEW (without it the server keeps the stored salary and starts a new one at zero).
/// * The store obeys the Top Management rule ([StoreAssignmentField]): a dropdown with "All stores" for top management, a locked field
///   naming their own store for a branch manager.
/// * "Has user account": a new login (email, password, role - only the roles the caller may give) or an existing unlinked account; an
///   account linked before stays as it is (switching it off unlinks it).
class EmployeeFormScreen extends ConsumerStatefulWidget {
  const EmployeeFormScreen({super.key, this.employee});

  /// The employee to edit; null for a new one.
  final Employee? employee;

  @override
  ConsumerState<EmployeeFormScreen> createState() => _EmployeeFormScreenState();
}

class _EmployeeFormScreenState extends ConsumerState<EmployeeFormScreen> {
  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  final TextEditingController _fullName = TextEditingController();
  final TextEditingController _code = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _email = TextEditingController();
  final TextEditingController _salary = TextEditingController(text: '0');
  final TextEditingController _notes = TextEditingController();
  final TextEditingController _loginEmail = TextEditingController();
  final TextEditingController _loginPassword = TextEditingController();

  String? _position;
  String? _department;
  DateTime? _hireDate;
  String _payType = _payTypes.first;
  String _status = _statuses.first;

  int? _store;
  bool _storeTouched = false;
  String? _storeError;

  bool _hasAccount = false;
  bool _newLogin = true;
  String? _role;
  int? _existingUserId;

  bool _saving = false;
  String? _error;

  Employee? get _editing => widget.employee;
  bool get _alreadyLinked => _editing?.linkedUserId != null;

  @override
  void initState() {
    super.initState();
    final Employee? e = _editing;
    if (e != null) {
      _fullName.text = e.fullName;
      _code.text = e.employeeCode ?? '';
      _phone.text = e.phone ?? '';
      _email.text = e.email ?? '';
      _position = (e.position ?? '').trim().isEmpty ? null : e.position!.trim();
      _department = (e.department ?? '').trim().isEmpty ? null : e.department!.trim();
      _salary.text = e.baseSalary == e.baseSalary.roundToDouble() ? e.baseSalary.toStringAsFixed(0) : '${e.baseSalary}';
      _notes.text = e.notes ?? '';
      _hireDate = (e.hireDate ?? '').isEmpty ? null : DateTime.tryParse(e.hireDate!);
      _payType = _payTypes.contains(e.payType) ? e.payType : _payType;
      _status = _statuses.contains(e.status) ? e.status : _status;
      _hasAccount = e.linkedUserId != null;
      _store = e.storeId;
    }
    if (e != null && e.storeId == null && e.linkedUserId != null) Future.microtask(_storeFromLogin);
  }

  /// An employee without a store of their own shows the store(s) of their login (top management only: the memberships need
  /// USERS_STORES_MANAGE).
  Future<void> _storeFromLogin() async {
    if (!ref.read(canAssignUserStoresProvider)) return;
    try {
      final AuthService auth = ref.read(authServiceProvider);
      final List<StoreRef> stores = await ref.read(storesForAssignmentProvider.future);
      final Set<int> ids = await StoreMemberships.activeStoreIds(auth, _editing!.linkedUserId!);
      if (mounted && !_storeTouched) setState(() => _store = StoreMemberships.selectionFrom(ids, stores));
    } catch (_) {
      // not readable: leave the field empty; nothing is overwritten unless it is changed
    }
  }

  @override
  void dispose() {
    for (final c in [_fullName, _code, _phone, _email, _salary, _notes, _loginEmail, _loginPassword]) {
      c.dispose();
    }
    super.dispose();
  }

  void _back() => ref.read(currentRouteProvider.notifier).state = 'employeelist';

  static String _iso(final DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// The login to link: null when none, the existing one, or a new login created now (with its store when it is one store).
  Future<({int? id, bool storeBound})> _resolveLogin(final int? storeSelection) async {
    if (!_hasAccount) return (id: null, storeBound: false);
    if (_alreadyLinked) return (id: _editing!.linkedUserId, storeBound: false);
    if (!_newLogin) {
      if (_existingUserId == null) throw const _FormProblem('Choose the user account to link.');
      return (id: _existingUserId, storeBound: false);
    }
    if (_loginEmail.text.trim().isEmpty || _loginPassword.text.trim().isEmpty || _role == null) {
      throw const _FormProblem('A new login needs an email, a password and a role.');
    }
    final int? single = singleStoreOf(storeSelection);
    final UserAccount created = await createUser(
      ref.read(authServiceProvider),
      email: _loginEmail.text.trim(),
      fullName: _fullName.text.trim(),
      password: _loginPassword.text.trim(),
      role: _role!,
      storeId: single,
    );
    return (id: created.id, storeBound: single != null);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final bool king = ref.read(canAssignUserStoresProvider);
    final int? storeSelection = effectiveStoreSelection(ref, _store);
    // a new login belongs to a store from the start (top management picks it; a branch manager's is theirs)
    if (king && _hasAccount && _newLogin && !_alreadyLinked && storeSelection == null) {
      setState(() => _storeError = 'Choose a store');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final AuthService auth = ref.read(authServiceProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final login = await _resolveLogin(storeSelection);
      String text(final TextEditingController c) => c.text.trim();
      final Map<String, dynamic> body = {
        if (text(_code).isNotEmpty) 'employeeCode': text(_code),
        'fullName': text(_fullName),
        if (text(_phone).isNotEmpty) 'phone': text(_phone),
        if (text(_email).isNotEmpty) 'email': text(_email),
        'position': ?_position,
        'department': ?_department,
        if (_hireDate != null) 'hireDate': _iso(_hireDate!),
        'baseSalary': double.tryParse(text(_salary)) ?? 0,
        'payType': _payType,
        'status': _status,
        'linkedUserId': ?login.id,
        // "All stores" is no single store: the employee is then tied to none
        'storeId': ?singleStoreOf(storeSelection),
        if (_editing != null && king && singleStoreOf(storeSelection) == null) 'clearStore': true,
        if (text(_notes).isNotEmpty) 'notes': text(_notes),
      };
      if (_editing == null) {
        await auth.client.post<Map<String, dynamic>>('/api/employees', data: body);
      } else {
        await auth.client.put<Map<String, dynamic>>('/api/employees/${_editing!.id}', data: body);
      }
      String done = _editing == null ? 'Employee created' : 'Employee updated';
      // The login's store memberships: top management only (a branch manager may not call the membership endpoints). The employee is
      // saved already, so a failure here is reported, not rolled back.
      if (king && login.id != null && storeSelection != null && !login.storeBound && (_storeTouched || !_alreadyLinked)) {
        try {
          await StoreMemberships.assign(auth, login.id!, storeSelection, await ref.read(storesForAssignmentProvider.future));
        } catch (e) {
          done = '$done, but the login\'s store could not be saved: ${apiErrorText(e)}';
        }
      }
      ref
        ..invalidate(employeesProvider)
        ..invalidate(usersProvider);
      messenger.showSnackBar(SnackBar(content: Text(done)));
      if (mounted) _back();
    } on _FormProblem catch (p) {
      if (mounted) setState(() => _error = p.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not save: ${apiErrorText(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(final BuildContext context) {
    final AdminUser? me = ref.watch(currentUserProvider);
    final bool canSave = _editing == null ? HrAccess.canAdd(me) : HrAccess.canEdit(me);
    return Form(
      key: _form,
      child: FormPage(
        title: _editing == null ? 'New employee' : 'Edit employee · ${_editing!.fullName}',
        backLabel: 'Employees',
        onBack: _back,
        onSave: canSave ? _save : null,
        saving: _saving,
        error: _error,
        main: [
          FormSection(
            title: 'Basic information',
            icon: Icons.badge_outlined,
            child: FieldGrid(children: [
              TextFormField(
                key: const ValueKey('employee-full-name'),
                controller: _fullName,
                decoration: const InputDecoration(labelText: 'Full name *', border: OutlineInputBorder()),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              TextFormField(
                key: const ValueKey('employee-code'),
                controller: _code,
                decoration: const InputDecoration(labelText: 'Employee code', hintText: 'e.g. E-001', border: OutlineInputBorder()),
              ),
              TextFormField(
                key: const ValueKey('employee-phone'),
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone', hintText: '+855 12 345 678', border: OutlineInputBorder()),
              ),
              TextFormField(
                key: const ValueKey('employee-email'),
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email', hintText: 'employee@example.com', border: OutlineInputBorder()),
              ),
              _hireDateField(),
              _dropdown('employee-status', 'Status', _status, _statuses, (v) => setState(() => _status = v)),
            ]),
          ),
          FormSection(
            title: 'Notes',
            icon: Icons.notes_outlined,
            child: TextFormField(
              key: const ValueKey('employee-notes'),
              controller: _notes,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'Anything worth knowing about this employee'),
            ),
          ),
        ],
        side: [
          FormSection(
            title: 'Position & payroll',
            icon: Icons.work_outline,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _positionField(me),
                const SizedBox(height: 16),
                _departmentField(me),
                const SizedBox(height: 16),
                FieldGrid(children: [
                  _dropdown('employee-pay-type', 'Pay type', _payType, _payTypes, (v) => setState(() => _payType = v)),
                  if (HrAccess.canSeeSalary(me))
                    TextFormField(
                      key: const ValueKey('employee-salary'),
                      controller: _salary,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Base salary', border: OutlineInputBorder()),
                      validator: (v) => double.tryParse((v ?? '').trim()) == null ? 'A number' : null,
                    ),
                ]),
              ],
            ),
          ),
          FormSection(
            title: 'Store',
            icon: Icons.store_outlined,
            child: StoreAssignmentField(
              value: _store,
              errorText: _storeError,
              fallbackLockedName: _editing?.storeName,
              onChanged: (v) => setState(() {
                _store = v;
                _storeTouched = true;
                _storeError = null;
              }),
            ),
          ),
          _accountSection(),
        ],
      ),
    );
  }

  Widget _dropdown(final String key, final String label, final String value, final List<String> values, final ValueChanged<String> onChanged) =>
      DropdownButtonFormField<String>(
        key: ValueKey(key),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        items: [for (final v in values) DropdownMenuItem(value: v, child: Text('${v[0]}${v.substring(1).toLowerCase()}'))],
        onChanged: (v) => v == null ? null : onChanged(v),
      );

  Widget _hireDateField() => InkWell(
        key: const ValueKey('employee-hire-date'),
        onTap: () async {
          final DateTime now = DateTime.now();
          final DateTime? picked = await showDatePicker(
            context: context,
            initialDate: _hireDate ?? now,
            firstDate: DateTime(2000),
            lastDate: DateTime(now.year + 1),
          );
          if (picked != null && mounted) setState(() => _hireDate = picked);
        },
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: 'Hire date',
            border: const OutlineInputBorder(),
            suffixIcon: _hireDate == null
                ? const Icon(Icons.calendar_today_outlined, size: 18)
                : IconButton(tooltip: 'Clear', icon: const Icon(Icons.clear, size: 18), onPressed: () => setState(() => _hireDate = null)),
          ),
          child: Text(_hireDate == null ? 'Not set' : _iso(_hireDate!)),
        ),
      );

  static const String _none = '\u0000none';
  static const String _addNew = '\u0000add';

  /// A managed list's dropdown: "Not set", the names (an older value not in the list stays selectable) and, with the right, "Add new...".
  Widget _orgDropdown(final String key, final String label, final String? current, final List<String> names, final String addLabel,
      {required bool canAdd, required Future<void> Function() onAdd, required ValueChanged<String?> onChanged}) {
    final all = [...names, if (current != null && !names.contains(current)) current];
    return DropdownButtonFormField<String>(
      key: ValueKey('$key-$current-${names.length}'),
      initialValue: current ?? _none,
      isExpanded: true,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      items: [
        const DropdownMenuItem(value: _none, child: Text('Not set')),
        for (final n in all) DropdownMenuItem(value: n, child: Text(n, overflow: TextOverflow.ellipsis)),
        if (canAdd)
          DropdownMenuItem(
            value: _addNew,
            child: Row(children: [const Icon(Icons.add, size: 18), const SizedBox(width: 6), Text(addLabel)]),
          ),
      ],
      onChanged: (v) async {
        if (v == _addNew) {
          await onAdd();
        } else {
          onChanged(v == _none ? null : v);
        }
      },
    );
  }

  Widget _positionField(final AdminUser? me) {
    final List<PositionRef> positions = ref.watch(positionsProvider).valueOrNull ?? const [];
    return _orgDropdown(
      'employee-position',
      'Position',
      _position,
      [for (final p in positions) p.title],
      'Add new position...',
      canAdd: HrAccess.canManagePositions(me),
      onAdd: _addPosition,
      onChanged: (chosen) => setState(() {
        _position = chosen;
        // a position that belongs to a department fills the department in when none is chosen yet
        final String? dept = positions.where((p) => p.title == chosen).map((p) => p.departmentName).firstOrNull;
        if (_department == null && dept != null) _department = dept;
      }),
    );
  }

  Widget _departmentField(final AdminUser? me) {
    final List<(int, String)> departments = ref.watch(departmentsProvider).valueOrNull ?? const [];
    return _orgDropdown(
      'employee-department',
      'Department',
      _department,
      [for (final d in departments) d.$2],
      'Add new department...',
      canAdd: HrAccess.canManageDepartments(me),
      onAdd: _addDepartment,
      onChanged: (v) => setState(() => _department = v),
    );
  }

  Future<void> _addDepartment() async {
    final result = await showDialog<_NewItem>(context: context, builder: (_) => const _NewItemDialog(title: 'New department'));
    if (result == null || !mounted) return;
    await _createAndSelect(() async {
      final response = await ref.read(authServiceProvider).client.post<Map<String, dynamic>>('/api/departments', data: {'name': result.name});
      ref.invalidate(departmentsProvider);
      if (mounted) setState(() => _department = response.data?['name'] as String? ?? result.name);
    });
  }

  Future<void> _addPosition() async {
    final List<(int, String)> departments = ref.read(departmentsProvider).valueOrNull ?? const [];
    final result = await showDialog<_NewItem>(context: context, builder: (_) => _NewItemDialog(title: 'New position', departments: departments));
    if (result == null || !mounted) return;
    await _createAndSelect(() async {
      final response = await ref.read(authServiceProvider).client.post<Map<String, dynamic>>(
        '/api/positions',
        data: {'title': result.name, 'departmentId': ?result.departmentId},
      );
      ref.invalidate(positionsProvider);
      if (!mounted) return;
      setState(() {
        _position = response.data?['title'] as String? ?? result.name;
        final String? dept = response.data?['departmentName'] as String?;
        if (_department == null && dept != null) _department = dept;
      });
    });
  }

  /// A refused create (duplicate name, no right) is reported instead of selecting anything.
  Future<void> _createAndSelect(final Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorText(e))));
    }
  }

  Widget _accountSection() {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return FormSection(
      title: 'User account',
      icon: Icons.manage_accounts_outlined,
      trailing: Switch(
        key: const ValueKey('employee-has-account'),
        value: _hasAccount,
        onChanged: (v) => setState(() => _hasAccount = v),
      ),
      child: !_hasAccount
          ? Text(
              _alreadyLinked ? 'Switching this off unlinks the login from the employee (the login itself stays).' : 'This employee does not sign in.',
              style: TextStyle(color: scheme.onSurfaceVariant),
            )
          : _alreadyLinked
              ? Row(children: [
                  Icon(Icons.verified_user, color: scheme.primary, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Linked to ${_editing!.linkedUserName ?? '#${_editing!.linkedUserId}'}. Manage the login under User Accounts.',
                      key: const ValueKey('employee-linked-account'),
                    ),
                  ),
                ])
              : _loginFields(),
    );
  }

  Widget _loginFields() {
    final bool canViewUsers = ref.watch(currentUserProvider)?.can('USERS_VIEW') ?? false;
    final List<UserAccount> users = (!_newLogin && canViewUsers) ? (ref.watch(usersProvider).valueOrNull ?? const []) : const [];
    final Set<int> linked = {for (final e in ref.watch(allEmployeesProvider).valueOrNull ?? const <Employee>[]) ?e.linkedUserId};
    final List<UserAccount> unlinked = users.where((u) => !linked.contains(u.id)).toList();
    final List<String> roles = ref.watch(assignableRolesProvider).valueOrNull ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<bool>(
          key: const ValueKey('employee-account-mode'),
          segments: const [
            ButtonSegment(value: true, label: Text('Create new login')),
            ButtonSegment(value: false, label: Text('Link existing')),
          ],
          selected: {_newLogin},
          onSelectionChanged: (s) => setState(() => _newLogin = s.first),
        ),
        const SizedBox(height: 16),
        if (_newLogin) ...[
          TextFormField(
            key: const ValueKey('employee-login-email'),
            controller: _loginEmail,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Login email', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          TextFormField(
            key: const ValueKey('employee-login-password'),
            controller: _loginPassword,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            key: ValueKey('employee-login-role-${roles.length}'),
            initialValue: roles.contains(_role) ? _role : null,
            isExpanded: true,
            hint: const Text('Select a role'),
            decoration: const InputDecoration(labelText: 'Role', border: OutlineInputBorder()),
            items: [for (final r in roles) DropdownMenuItem(value: r, child: Text(r))],
            onChanged: (v) => setState(() => _role = v),
          ),
        ] else ...[
          DropdownButtonFormField<int>(
            key: ValueKey('employee-existing-user-${unlinked.length}'),
            initialValue: unlinked.any((u) => u.id == _existingUserId) ? _existingUserId : null,
            isExpanded: true,
            hint: const Text('Select a user account'),
            decoration: const InputDecoration(labelText: 'User account', border: OutlineInputBorder()),
            items: [for (final u in unlinked) DropdownMenuItem(value: u.id, child: Text('${u.fullName} (${u.email})', overflow: TextOverflow.ellipsis))],
            onChanged: (v) => setState(() => _existingUserId = v),
          ),
          if (unlinked.isEmpty)
            const Padding(padding: EdgeInsets.only(top: 8), child: Text('Every user account is linked to an employee already.')),
        ],
      ],
    );
  }
}

class _FormProblem implements Exception {
  const _FormProblem(this.message);

  final String message;
}

class _NewItem {
  const _NewItem(this.name, this.departmentId);

  final String name;
  final int? departmentId;
}

/// A name for a new department / position title, and (for a position) its optional department.
class _NewItemDialog extends StatefulWidget {
  const _NewItemDialog({required this.title, this.departments});

  final String title;
  final List<(int, String)>? departments;

  @override
  State<_NewItemDialog> createState() => _NewItemDialogState();
}

class _NewItemDialogState extends State<_NewItemDialog> {
  final TextEditingController _name = TextEditingController();
  int? _department;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    if (_name.text.trim().isEmpty) return;
    Navigator.of(context).pop(_NewItem(_name.text.trim(), _department));
  }

  @override
  Widget build(final BuildContext context) => HeaderedAlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const ValueKey('new-item-name'),
                controller: _name,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder()),
                onSubmitted: (_) => _submit(),
              ),
              if (widget.departments != null && widget.departments!.isNotEmpty) ...[
                const SizedBox(height: 16),
                DropdownButtonFormField<int?>(
                  initialValue: _department,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Department (optional)', border: OutlineInputBorder()),
                  items: [
                    const DropdownMenuItem<int?>(value: null, child: Text('None')),
                    for (final d in widget.departments!) DropdownMenuItem<int?>(value: d.$1, child: Text(d.$2)),
                  ],
                  onChanged: (v) => setState(() => _department = v),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(key: const ValueKey('new-item-create'), onPressed: _submit, child: const Text('Create')),
        ],
      );
}
