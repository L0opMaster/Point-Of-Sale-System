import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/features/pos/models/employee_model.dart';
import 'package:frontend_flutter_pos/features/pos/models/user_account_model.dart';
import 'package:frontend_flutter_pos/features/pos/providers/employee_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/role_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/user_account_provider.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/my_stores_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../utils/role_limits.dart';
import '../../../core/utils/api_error_text.dart';
import '../../../core/utils/hr_access.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/department_model.dart';
import '../models/position_model.dart';
import '../providers/department_provider.dart';
import '../providers/position_provider.dart';
import '../services/department_service.dart';
import '../services/position_service.dart';
import '../services/user_account_service.dart';
import '../services/user_store_service.dart';
import '../widgets/store_assignment_field.dart';
import '../../../core/services/store_admin_service.dart';
import '../../../core/widgets/dialog_header.dart';

const List<String> _payTypes = ['MONTHLY', 'HOURLY', 'DAILY'];
const List<String> _statuses = ['ACTIVE', 'INACTIVE'];

// 'new' creates a fresh login for this employee; 'existing' links an
// already-created (and not-yet-linked) user account instead.
const List<String> _accountModes = ['new', 'existing'];

class CreateEmployee extends ConsumerStatefulWidget {
  final EmployeeResponse? initialEmployee;

  const CreateEmployee({super.key, this.initialEmployee});

  @override
  ConsumerState<CreateEmployee> createState() => _CreateEmployeeState();
}

class _CreateEmployeeState extends ConsumerState<CreateEmployee> {
  final _formKey = GlobalKey<FormState>();

  final _fullNameCtl = TextEditingController();
  final _employeeCodeCtl = TextEditingController();
  final _phoneCtl = TextEditingController();
  final _emailCtl = TextEditingController();
  // Position and department are picked from the managed lists (see positionsProvider / departmentsProvider); the employee
  // stores the chosen title / name as text. A value that is not in the list (an older free-text entry) stays selectable.
  String? _position;
  String? _department;

  // Store assignment of the employee's user account (memberships in user_stores): one store, or every store (Top Management only).
  List<StoreRecord> _stores = const [];
  bool _storesLoading = true;
  int? _storeSelection;
  bool _storeTouched = false;
  String? _storeError;
  final _baseSalaryCtl = TextEditingController(text: '0');
  final _notesCtl = TextEditingController();

  final _accountEmailCtl = TextEditingController();
  final _accountPasswordCtl = TextEditingController();

  DateTime? _hireDate;
  String _payType = _payTypes.first;
  String _status = _statuses.first;
  bool _saving = false;

  // --- Has User Account ---
  bool _hasUserAccount = false;
  String _accountMode = _accountModes.first;
  String? _selectedRoleName;
  List<String> _roleNames = const [];
  int? _selectedExistingUserId;

  bool get _isEditing => widget.initialEmployee != null;

  // The employee already had a linked user before this screen opened —
  // toggling the switch off here just unlinks it, it never re-creates it.
  bool get _alreadyLinked => widget.initialEmployee?.linkedUserId != null;

  @override
  void initState() {
    super.initState();

    final employee = widget.initialEmployee;

    if (employee != null) {
      _fullNameCtl.text = employee.fullName;
      _employeeCodeCtl.text = employee.employeeCode ?? '';
      _phoneCtl.text = employee.phone ?? '';
      _emailCtl.text = employee.email ?? '';
      _position = (employee.position ?? '').trim().isEmpty ? null : employee.position!.trim();
      _department = (employee.department ?? '').trim().isEmpty ? null : employee.department!.trim();
      _baseSalaryCtl.text = employee.baseSalary.toString();
      _notesCtl.text = employee.notes ?? '';
      _hireDate = employee.hireDate == null || employee.hireDate!.isEmpty
          ? null
          : DateTime.tryParse(employee.hireDate!);
      _payType =
          _payTypes.contains(employee.payType) ? employee.payType : _payType;
      _status = _statuses.contains(employee.status) ? employee.status : _status;
      _hasUserAccount = employee.linkedUserId != null;
    }

    Future.microtask(_loadStores);

    Future.microtask(() async {
      await ref.read(roleProvider.notifier).load();
      await ref.read(userAccountProvider.notifier).load();
      // the roles to offer a new login: from the role catalogue, or - for a branch manager who cannot read it - the user-management list
      final names = await assignableRoleNames(
        roleState: ref.read(roleProvider),
        caller: ref.read(currentUserProvider),
        service: ref.read(userAccountServiceProvider),
      );
      if (mounted) setState(() => _roleNames = names);
    });
  }

  @override
  void dispose() {
    _fullNameCtl.dispose();
    _employeeCodeCtl.dispose();
    _phoneCtl.dispose();
    _emailCtl.dispose();
    _baseSalaryCtl.dispose();
    _notesCtl.dispose();
    _accountEmailCtl.dispose();
    _accountPasswordCtl.dispose();
    super.dispose();
  }

  Future<void> _pickHireDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _hireDate ?? now,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1),
    );

    if (picked != null) {
      setState(() => _hireDate = picked);
    }
  }

  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }

  /// Loads the stores for the picker and, for an employee that already has a login, the store that login belongs to.
  Future<void> _loadStores() async {
    final service = ref.read(userStoreServiceProvider);
    try {
      final stores = await service.listStores();
      // the employee's own store first (employees.store_id), else the store(s) of their login
      int? current = widget.initialEmployee?.storeId;
      final userId = widget.initialEmployee?.linkedUserId;
      if (current == null && userId != null) {
        try {
          current = UserStoreService.selectionFrom(await service.activeStoreIds(userId), stores);
        } catch (_) {
          // the caller may not read memberships (needs USERS_STORES_MANAGE): leave it empty; nothing is overwritten unless changed
        }
      }
      if (!mounted) return;
      setState(() {
        _stores = stores;
        _storeSelection = current;
        _storesLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _storesLoading = false);
    }
  }

  /// Picking an existing, unlinked user account: show the store it already has.
  Future<void> _prefillStoreFor(int userId) async {
    try {
      final ids = await ref.read(userStoreServiceProvider).activeStoreIds(userId);
      if (mounted && !_storeTouched) setState(() => _storeSelection = UserStoreService.selectionFrom(ids, _stores));
    } catch (_) {
      // not readable: leave the field as it is
    }
  }

  /// A general's store is fixed: their active store (the one the app is working in), or their only store.
  int? get _lockedStoreId {
    final mine = ref.read(myStoresProvider).valueOrNull;
    return ref.read(activeStoreIdProvider) ?? (mine != null && mine.length == 1 ? mine.single.id : null);
  }

  /// The store that will be saved: a king's choice, a general's fixed store.
  /// True when the login made by this save already got its store from the create call, so the separate (king-only) assign is skipped.
  bool _newLoginBoundOnCreate = false;

  int? get _effectiveStore => ref.read(canAssignUserStoresProvider) ? _storeSelection : _lockedStoreId;

  Widget _buildStoreField() {
    if (!ref.watch(canAssignUserStoresProvider)) {
      // A general cannot choose: show their store as plain text.
      final id = _lockedStoreId;
      final name = _stores.where((s) => s.id == id).map((s) => s.name).firstOrNull ??
          ref.watch(myStoresProvider).valueOrNull?.where((s) => s.id == id).map((s) => s.name).firstOrNull ??
          widget.initialEmployee?.storeName ??
          '—';
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: InputDecorator(
          key: const ValueKey('store-assignment-locked'),
          decoration: InputDecoration(
            labelText: context.l10n.storeAssignmentLabel,
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.lock_outline, size: 18),
          ),
          child: Text(context.l10n.employeeAssignedStore(name)),
        ),
      );
    }
    if (!_storesLoading && _stores.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: StoreAssignmentField(
        stores: _stores,
        value: _storeSelection,
        loading: _storesLoading,
        allowAll: true,
        errorText: _storeError,
        onChanged: (v) => setState(() {
          _storeSelection = v;
          _storeTouched = true;
          _storeError = null;
        }),
      ),
    );
  }

  static const String _addNewToken = '\u0000add-new';
  static const String _noneToken = '\u0000none';

  /// The dropdown items for [names] (the managed list), keeping [current] selectable when it is not in the list.
  /// The "add new..." item only exists with [canAdd] (HR_POSITIONS_MANAGE / HR_DEPARTMENTS_MANAGE, or the legacy settings / user management).
  List<DropdownMenuItem<String>> _orgItems(List<String> names, String? current, String addLabel, {required bool canAdd}) {
    final all = [...names, if (current != null && !names.contains(current)) current];
    return [
      DropdownMenuItem(value: _noneToken, child: Text(context.l10n.createEmployeeNotSetLabel)),
      for (final name in all) DropdownMenuItem(value: name, child: Text(name, overflow: TextOverflow.ellipsis)),
      if (canAdd)
        DropdownMenuItem(
          value: _addNewToken,
          child: Row(children: [const Icon(Icons.add, size: 18), const SizedBox(width: 6), Text(addLabel)]),
        ),
    ];
  }

  Widget _buildPositionField() {
    final positions = ref.watch(positionsProvider).valueOrNull ?? const <Position>[];
    final names = positions.map((p) => p.title).toList();
    return DropdownButtonFormField<String>(
      key: ValueKey('position-$_position-${names.length}'),
      initialValue: _position ?? _noneToken,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: context.l10n.createEmployeePositionLabel,
        hintText: context.l10n.createEmployeePositionHint,
        border: const OutlineInputBorder(),
      ),
      items: _orgItems(names, _position, context.l10n.createEmployeeAddNewPosition,
          canAdd: HrAccess.canManagePositions(ref.watch(currentUserProvider))),
      onChanged: (value) async {
        if (value == _addNewToken) {
          await _addPosition();
        } else {
          final chosen = value == _noneToken ? null : value;
          setState(() {
            _position = chosen;
            // a position that belongs to a department fills the department in when none is chosen yet
            final dept = positions.where((p) => p.title == chosen).map((p) => p.departmentName).firstOrNull;
            if (_department == null && dept != null) _department = dept;
          });
        }
      },
    );
  }

  Widget _buildDepartmentField() {
    final departments = ref.watch(departmentsProvider).valueOrNull ?? const <Department>[];
    final names = departments.map((d) => d.name).toList();
    return DropdownButtonFormField<String>(
      key: ValueKey('department-$_department-${names.length}'),
      initialValue: _department ?? _noneToken,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: context.l10n.createEmployeeDepartmentLabel,
        border: const OutlineInputBorder(),
      ),
      items: _orgItems(names, _department, context.l10n.createEmployeeAddNewDepartment,
          canAdd: HrAccess.canManageDepartments(ref.watch(currentUserProvider))),
      onChanged: (value) async {
        if (value == _addNewToken) {
          await _addDepartment();
        } else {
          setState(() => _department = value == _noneToken ? null : value);
        }
      },
    );
  }

  /// "Add new department…": asks for a name, creates it on the server and selects it.
  Future<void> _addDepartment() async {
    final item = await _askName(title: context.l10n.createEmployeeNewDepartmentTitle);
    if (item == null || !mounted) return;
    await _create(() async {
      final created = await ref.read(departmentServiceProvider).createDepartment(DepartmentRequest(name: item.name));
      ref.invalidate(departmentsProvider);
      await ref.read(departmentsProvider.future);
      if (mounted) setState(() => _department = created.name);
    });
  }

  /// "Add new position…": asks for a title (and, optionally, its department), creates it on the server and selects it.
  Future<void> _addPosition() async {
    final departments = ref.read(departmentsProvider).valueOrNull ?? const <Department>[];
    final item = await _askName(title: context.l10n.createEmployeeNewPositionTitle, departments: departments);
    if (item == null || !mounted) return;
    await _create(() async {
      final created = await ref.read(positionServiceProvider).createPosition(
            PositionRequest(title: item.name, departmentId: item.departmentId),
          );
      ref.invalidate(positionsProvider);
      await ref.read(positionsProvider.future);
      if (!mounted) return;
      setState(() {
        _position = created.title;
        if (_department == null && created.departmentName != null) _department = created.departmentName;
      });
    });
  }

  /// Runs a create call, reporting a refusal (duplicate name, no permission) as a snackbar instead of selecting anything.
  Future<void> _create(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(apiErrorText(context, e)), backgroundColor: PosTheme.errorRed),
      );
    }
  }

  /// A small dialog for a new name; with [departments] it also offers an optional department. Returns null when cancelled or
  /// left empty.
  Future<_NewOrgItem?> _askName({required String title, List<Department>? departments}) {
    return showDialog<_NewOrgItem>(
      context: context,
      builder: (_) => _NewOrgItemDialog(title: title, departments: departments),
    );
  }

  /// Resolves the linkedUserId to send with the employee, creating or
  /// linking a user account first if the "Has User Account" section
  /// requires it. Returns null when no account should be linked.
  Future<int?> _resolveLinkedUserId() async {
    if (!_hasUserAccount) {
      return null;
    }

    // Already linked before this screen opened — leave it untouched.
    if (_alreadyLinked) {
      return widget.initialEmployee!.linkedUserId;
    }

    if (_accountMode == 'existing') {
      if (_selectedExistingUserId == null) {
        throw Exception(context.l10n.createEmployeeSelectExistingAccountError);
      }
      return _selectedExistingUserId;
    }

    // A new login belongs to a store from the start.
    if (_stores.isNotEmpty && _effectiveStore == null) {
      setState(() => _storeError = context.l10n.storeAssignmentChoose);
      throw Exception(context.l10n.storeAssignmentChoose);
    }

    // Create a brand-new login for this employee.
    if (_accountEmailCtl.text.trim().isEmpty ||
        _accountPasswordCtl.text.trim().isEmpty ||
        _selectedRoleName == null) {
      throw Exception(context.l10n.createEmployeeAccountFieldsRequiredError);
    }

    final created = await ref.read(userAccountProvider.notifier).create(
          UserAccountCreateRequest(
            email: _accountEmailCtl.text.trim(),
            fullName: _fullNameCtl.text.trim(),
            password: _accountPasswordCtl.text.trim(),
            roles: [_selectedRoleName!],
            storeId: _effectiveStore == null || _effectiveStore == kAllStores ? null : _effectiveStore,
          ),
        );
    _newLoginBoundOnCreate = _effectiveStore != null && _effectiveStore != kAllStores;
    return created.id;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() => _saving = true);

    try {
      final linkedUserId = await _resolveLinkedUserId();

      final request = EmployeeRequest(
        employeeCode: _employeeCodeCtl.text.trim().isEmpty
            ? null
            : _employeeCodeCtl.text.trim(),
        fullName: _fullNameCtl.text.trim(),
        phone: _phoneCtl.text.trim().isEmpty ? null : _phoneCtl.text.trim(),
        email: _emailCtl.text.trim().isEmpty ? null : _emailCtl.text.trim(),
        position: _position,
        department: _department,
        hireDate: _hireDate == null ? null : _formatDate(_hireDate!),
        baseSalary: double.tryParse(_baseSalaryCtl.text.trim()) ?? 0,
        payType: _payType,
        status: _status,
        linkedUserId: linkedUserId,
        // "All stores" (Top Management's choice) is no single store: the employee is then not tied to one
        storeId: _effectiveStore == null || _effectiveStore == kAllStores ? null : _effectiveStore,
        notes: _notesCtl.text.trim().isEmpty ? null : _notesCtl.text.trim(),
      );

      if (_isEditing) {
        await ref
            .read(employeeProvider.notifier)
            .update(widget.initialEmployee!.id, request);
      } else {
        await ref.read(employeeProvider.notifier).create(request);
      }

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_isEditing
              ? context.l10n.createEmployeeUpdatedMessage
              : context.l10n.createEmployeeCreatedMessage),
          backgroundColor: PosTheme.successGreen,
        ),
      );

      // The store belongs to the linked login. The employee is already saved, so a failure here is reported, not rolled back.
      final selection = _effectiveStore;
      if (linkedUserId != null && selection != null && !_newLoginBoundOnCreate && (_storeTouched || !_alreadyLinked)) {
        try {
          await ref.read(userStoreServiceProvider).assign(linkedUserId, selection, _stores);
        } catch (e) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.l10n.storeAssignmentSaveFailed('$e')), backgroundColor: PosTheme.errorRed),
          );
          return;
        }
      }

      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${context.l10n.createEmployeeSaveFailedPrefix}: $e'),
          backgroundColor: PosTheme.errorRed,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Widget _buildUserAccountSection() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.grey.shade300),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(context.l10n.createEmployeeHasUserAccountTitle),
            subtitle: Text(
              context.l10n.createEmployeeHasUserAccountSubtitle,
            ),
            value: _hasUserAccount,
            activeThumbColor: PosTheme.primaryGreen,
            onChanged: (value) => setState(() => _hasUserAccount = value),
          ),
          if (_hasUserAccount) ...[
            const Divider(height: 1),
            const SizedBox(height: 12),
            if (_alreadyLinked)
              _buildAlreadyLinkedInfo()
            else
              _buildAccountCreationFields(),
          ],
        ],
      ),
    );
  }

  Widget _buildAlreadyLinkedInfo() {
    final employee = widget.initialEmployee!;
    return Row(
      children: [
        Icon(Icons.verified_user, color: PosTheme.primaryGreen, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            '${context.l10n.createEmployeeLinkedAccountPrefix} '
            '${employee.linkedUserName ?? '#${employee.linkedUserId}'}.\n'
            '${context.l10n.createEmployeeLinkedAccountManageHint}',
            style: const TextStyle(fontSize: 13, color: Colors.black87),
          ),
        ),
      ],
    );
  }

  Widget _buildAccountCreationFields() {
    final allUsers = ref.watch(userAccountProvider).users;
    final linkedUserIds = ref
        .watch(employeeProvider)
        .employees
        .map((e) => e.linkedUserId)
        .whereType<int>()
        .toSet();
    final availableUsers =
        allUsers.where((u) => !linkedUserIds.contains(u.id)).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SegmentedButton<String>(
          segments: [
            ButtonSegment(
                value: 'new',
                label: Text(context.l10n.createEmployeeCreateNewOption)),
            ButtonSegment(
                value: 'existing',
                label: Text(context.l10n.createEmployeeLinkExistingOption)),
          ],
          selected: {_accountMode},
          onSelectionChanged: (selection) {
            setState(() => _accountMode = selection.first);
          },
        ),
        const SizedBox(height: 12),
        if (_accountMode == 'new') ...[
          TextFormField(
            controller: _accountEmailCtl,
            decoration: InputDecoration(
              labelText: context.l10n.createEmployeeLoginEmailLabel,
              border: const OutlineInputBorder(),
            ),
            keyboardType: TextInputType.emailAddress,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _accountPasswordCtl,
            decoration: InputDecoration(
              labelText: context.l10n.createEmployeeAccountPasswordLabel,
              border: const OutlineInputBorder(),
            ),
            obscureText: true,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _selectedRoleName,
            decoration: InputDecoration(
              labelText: context.l10n.createEmployeeRoleLabel,
              border: const OutlineInputBorder(),
            ),
            hint: Text(context.l10n.createEmployeeSelectRoleHint),
            items: _roleNames.map((name) => DropdownMenuItem(value: name, child: Text(name))).toList(),
            onChanged: (value) => setState(() {
              _selectedRoleName = value;
            }),
          ),
        ] else ...[
          DropdownButtonFormField<int>(
            initialValue: _selectedExistingUserId,
            decoration: InputDecoration(
              labelText: context.l10n.createEmployeeExistingUserAccountLabel,
              border: const OutlineInputBorder(),
            ),
            hint: Text(context.l10n.createEmployeeSelectUserHint),
            items: availableUsers
                .map((u) => DropdownMenuItem(
                      value: u.id,
                      child: Text('${u.fullName} (${u.email})'),
                    ))
                .toList(),
            onChanged: (value) {
              setState(() => _selectedExistingUserId = value);
              if (value != null) _prefillStoreFor(value);
            },
          ),
          if (availableUsers.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                context.l10n.createEmployeeNoUnlinkedAccountsMessage,
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing
            ? context.l10n.createEmployeeEditTitle
            : context.l10n.createEmployeeNewTitle),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    context.l10n.commonSave,
                    style: const TextStyle(color: Colors.white),
                  ),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _fullNameCtl,
              decoration: InputDecoration(
                labelText: context.l10n.createEmployeeFullNameLabel,
                border: const OutlineInputBorder(),
              ),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? context.l10n.commonRequired
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _employeeCodeCtl,
              decoration: InputDecoration(
                labelText: context.l10n.createEmployeeCodeLabel,
                hintText: context.l10n.createEmployeeCodeHint,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phoneCtl,
              decoration: InputDecoration(
                labelText: context.l10n.formPhone,
                hintText: '+855 12 345 678',
                border: const OutlineInputBorder(),
              ),
              keyboardType: TextInputType.phone,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _emailCtl,
              decoration: InputDecoration(
                labelText: context.l10n.formEmail,
                hintText: 'employee@example.com',
                border: const OutlineInputBorder(),
              ),
              keyboardType: TextInputType.emailAddress,
            ),
            const SizedBox(height: 12),
            _buildPositionField(),
            const SizedBox(height: 12),
            _buildDepartmentField(),
            const SizedBox(height: 12),
            _buildStoreField(),
            const SizedBox(height: 12),
            InkWell(
              onTap: _pickHireDate,
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: context.l10n.createEmployeeHireDateLabel,
                  border: const OutlineInputBorder(),
                  suffixIcon: const Icon(Icons.calendar_today, size: 18),
                ),
                child: Text(
                  _hireDate == null
                      ? context.l10n.createEmployeeNotSetLabel
                      : _formatDate(_hireDate!),
                  style: _hireDate == null
                      ? const TextStyle(color: PosTheme.textHint)
                      : null,
                ),
              ),
            ),
            const SizedBox(height: 12),
            // the salary is part of the form only for HR_EMPLOYEES_SALARY_VIEW ; the server scrubs it from the
            // response of anyone else and keeps the stored figure on an edit, so a hidden field cannot overwrite it
            if (HrAccess.canSeeSalary(ref.watch(currentUserProvider)))
            TextFormField(
              key: const ValueKey('employee-base-salary'),
              controller: _baseSalaryCtl,
              decoration: InputDecoration(
                labelText: context.l10n.createEmployeeBaseSalaryLabel,
                border: const OutlineInputBorder(),
              ),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              validator: (v) {
                final value = double.tryParse((v ?? '').trim());

                if (value == null) {
                  return context.l10n.createEmployeeInvalidAmountError;
                }

                if (value < 0) {
                  return context.l10n.createEmployeeNegativeAmountError;
                }

                return null;
              },
            ),
            if (HrAccess.canSeeSalary(ref.watch(currentUserProvider))) const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _payType,
                    decoration: InputDecoration(
                      labelText: context.l10n.createEmployeePayTypeLabel,
                      border: const OutlineInputBorder(),
                    ),
                    items: _payTypes
                        .map(
                          (type) => DropdownMenuItem(
                            value: type,
                            child: Text(
                              '${type[0]}${type.substring(1).toLowerCase()}',
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _payType = value);
                      }
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _status,
                    decoration: InputDecoration(
                      labelText: context.l10n.createEmployeeStatusLabel,
                      border: const OutlineInputBorder(),
                    ),
                    items: _statuses
                        .map(
                          (status) => DropdownMenuItem(
                            value: status,
                            child: Text(
                              '${status[0]}${status.substring(1).toLowerCase()}',
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _status = value);
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            const SizedBox(height: 20),
            _buildUserAccountSection(),
            const SizedBox(height: 12),
            TextFormField(
              controller: _notesCtl,
              decoration: InputDecoration(
                labelText: context.l10n.createEmployeeNotesLabel,
                border: const OutlineInputBorder(),
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save),
                label: Text(_saving
                    ? context.l10n.createEmployeeSavingLabel
                    : (_isEditing
                        ? context.l10n.createEmployeeSaveChangesLabel
                        : context.l10n.createEmployeeCreateButtonLabel)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: PosTheme.primaryGreen,
                  foregroundColor: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What the "new position / department" dialog returns.
class _NewOrgItem {
  const _NewOrgItem(this.name, this.departmentId);
  final String name;
  final int? departmentId;
}

/// Asks for a name (and, for a position, an optional department). Owns its text controller so it is disposed with the dialog.
class _NewOrgItemDialog extends StatefulWidget {
  const _NewOrgItemDialog({required this.title, this.departments});

  final String title;
  final List<Department>? departments;

  @override
  State<_NewOrgItemDialog> createState() => _NewOrgItemDialogState();
}

class _NewOrgItemDialogState extends State<_NewOrgItemDialog> {
  final _controller = TextEditingController();
  int? _departmentId;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    Navigator.pop(context, name.isEmpty ? null : _NewOrgItem(name, _departmentId));
  }

  @override
  Widget build(BuildContext context) {
    final departments = widget.departments;
    return HeaderedAlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('org-name-field'),
              controller: _controller,
              autofocus: true,
              decoration: InputDecoration(labelText: context.l10n.formName, border: const OutlineInputBorder()),
              onSubmitted: (_) => _submit(),
            ),
            if (departments != null) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                key: const ValueKey('org-department-field'),
                initialValue: _departmentId,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.l10n.createEmployeePositionDepartmentLabel,
                  border: const OutlineInputBorder(),
                ),
                items: [for (final d in departments) DropdownMenuItem(value: d.id, child: Text(d.name))],
                onChanged: (id) => setState(() => _departmentId = id),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(context.l10n.commonCancel)),
        FilledButton(key: const ValueKey('org-save'), onPressed: _submit, child: Text(context.l10n.commonSave)),
      ],
    );
  }
}
