import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_pos/core/utils/hr_access.dart';
import 'package:frontend_flutter_pos/features/pos/models/employee_model.dart';
import 'package:frontend_flutter_pos/features/pos/providers/employee_provider.dart';
import 'package:frontend_flutter_pos/features/pos/screens/create_employee.dart';
import 'package:frontend_flutter_pos/features/pos/utils/employee_list_options.dart';
import 'package:frontend_flutter_pos/core/utils/l10n_extensions.dart';
import 'package:frontend_flutter_pos/core/widgets/admin_list_skeleton.dart';
import 'package:frontend_flutter_pos/core/widgets/pos_filter_chip.dart';
import 'package:frontend_flutter_pos/core/widgets/pos_filter_dropdown.dart';
import 'package:frontend_flutter_pos/core/widgets/store_filter_dropdown.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/store_assignment_field.dart';
import '../../../core/widgets/dialog_header.dart';

class EmployeeManagementScreen extends ConsumerStatefulWidget {
  const EmployeeManagementScreen({super.key});

  @override
  ConsumerState<EmployeeManagementScreen> createState() =>
      _EmployeeManagementScreenState();
}

class _EmployeeManagementScreenState
    extends ConsumerState<EmployeeManagementScreen> {
  static const int _pageSize = 6;

  final TextEditingController _searchCtl = TextEditingController();
  int _currentPage = 0;

  /// Narrows the list to active/inactive employees — reuses the backend's
  /// own `status` filter (already supported by employeeProvider/
  /// EmployeeService, just never wired into this screen before), so it
  /// reloads from the server rather than filtering client-side. Null means
  /// "All statuses".
  String? _statusFilter;

  /// Orders the loaded list by salary — applied on the client on top of
  /// whatever the server returned (there's no backend sort param for
  /// this), so it doesn't need a reload.
  EmployeeSalarySort _salarySort = EmployeeSalarySort.none;

  /// Top management's store filter (see [StoreFilter]): applied on the client to the employees the server returned (every store's, for
  /// them). Null = every store.
  int? _storeFilter;

  // Selected employee IDs remain selected when changing pages.
  final Set<int> _selectedEmployeeIds = {};

  // Once the very first load finishes, the card stays mounted for good —
  // later fetches (search, refresh) only ever update its contents instead
  // of tearing down the whole screen for a bare spinner.
  bool _hasLoadedOnce = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      await ref.read(employeeProvider.notifier).load();
      if (mounted) {
        setState(() => _hasLoadedOnce = true);
      }
    });
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  /// Top management (all-stores access) sees the Store column and the store filter when more than one store is present. A single-store
  /// shop or a branch manager's list is already only one store, so the column would say the same thing on every row: they see neither.
  bool get _crossStore => ref.watch(canSwitchStoreProvider);

  /// The badge for an employee: the store they work in (`employees.store_id`, as the server names it), else "No store" - top management
  /// only (see [_crossStore]).
  (String label, bool muted) _storeBadge(EmployeeResponse employee) {
    final name = employee.storeName;
    if (name != null && name.trim().isNotEmpty) return (name, false);
    return (context.l10n.storeAssignmentNone, true);
  }

  Future<void> _refresh() async {
    await ref.read(employeeProvider.notifier).load(
          query: _searchCtl.text.trim(),
          status: _statusFilter,
        );
  }

  void _search(String query) {
    ref
        .read(employeeProvider.notifier)
        .load(query: query.trim(), status: _statusFilter);

    setState(() {
      _currentPage = 0;
    });
  }

  /// Narrows the list to active/inactive employees, or clears the filter
  /// for `null` ("All statuses"). Reloads from the server (see this
  /// field's doc comment) and returns to page 1, same as a new search.
  void _setStatusFilter(String? status) {
    ref
        .read(employeeProvider.notifier)
        .load(query: _searchCtl.text.trim(), status: status);

    setState(() {
      _statusFilter = status;
      _currentPage = 0;
    });
  }

  /// Cycles the salary sort — see [EmployeeSalarySort.next]. Purely local:
  /// no reload, since sorting only re-orders what's already loaded.
  void _cycleSalarySort() {
    setState(() {
      _salarySort = _salarySort.next;
      _currentPage = 0;
    });
  }

  /// Dropdown on the toolbar row that narrows the list to active or
  /// inactive employees — same control (and Active/Inactive wording) as
  /// the Items screen's status filter.
  Widget _buildStatusFilter() {
    final l10n = context.l10n;
    return PosFilterDropdown<String>(
      value: _statusFilter,
      allLabel: l10n.employeeManagementStatusFilterAll,
      options: [
        PosFilterOption(
          value: 'ACTIVE',
          label: l10n.commonActive,
          color: PosTheme.successGreen,
        ),
        PosFilterOption(
          value: 'INACTIVE',
          label: l10n.commonInactive,
          color: PosTheme.errorRed,
        ),
      ],
      onChanged: _setStatusFilter,
    );
  }

  /// One chip that cycles the salary sort on tap — see [EmployeeSalarySort].
  /// The label itself shows the current direction (▲/▼) once a sort is on,
  /// since there's only one sortable column here, unlike the Items
  /// screen's row of independent switches.
  Widget _buildSalarySortChip() {
    final l10n = context.l10n;
    final label = switch (_salarySort) {
      EmployeeSalarySort.none => l10n.employeeManagementSortSalary,
      EmployeeSalarySort.ascending => '${l10n.employeeManagementSortSalary} ▲',
      EmployeeSalarySort.descending => '${l10n.employeeManagementSortSalary} ▼',
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: Text(
            l10n.employeeManagementSortByLabel,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: Colors.black54,
            ),
          ),
        ),
        PosFilterChip(
          label: label,
          selected: _salarySort != EmployeeSalarySort.none,
          onTap: _cycleSalarySort,
        ),
      ],
    );
  }

  // Level 3: each button and the salary sort need their own right (V198); the server enforces them too.
  bool get _canAdd => HrAccess.canAddEmployee(ref.watch(currentUserProvider));
  bool get _canEdit => HrAccess.canEditEmployee(ref.watch(currentUserProvider));
  bool get _canDelete => HrAccess.canDeleteEmployee(ref.watch(currentUserProvider));
  bool get _canSeeSalary => HrAccess.canSeeSalary(ref.watch(currentUserProvider));

  Future<void> _openCreateEmployee() async {
    final result = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (context) {
        return const CreateEmployee();
      },
    ));

    if (!mounted) {
      return;
    }

    if (result == true) {
      await ref.read(employeeProvider.notifier).load(
            query: _searchCtl.text.trim(),
            status: _statusFilter,
          );

      if (!mounted) return;

      // Return to first page after adding an employee.
      setState(() {
        _currentPage = 0;
      });
    }
  }

  Future<void> _openEditEmployee(EmployeeResponse employee) async {
    final result = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (context) {
        return CreateEmployee(initialEmployee: employee);
      },
    ));

    if (!mounted) return;

    if (result == true) {
      await ref.read(employeeProvider.notifier).load(
            query: _searchCtl.text.trim(),
            status: _statusFilter,
          );
    }
  }

  void _toggleEmployee(int employeeId, bool selected) {
    setState(() {
      if (selected) {
        _selectedEmployeeIds.add(employeeId);
      } else {
        _selectedEmployeeIds.remove(employeeId);
      }
    });
  }

  /// Selects or deselects only the employees visible
  /// on the current page.
  void _toggleCurrentPage(List<EmployeeResponse> pageEmployees) {
    final pageIds = pageEmployees.map((employee) => employee.id).toSet();

    final allPageItemsSelected =
        pageIds.isNotEmpty && pageIds.every(_selectedEmployeeIds.contains);

    setState(() {
      if (allPageItemsSelected) {
        _selectedEmployeeIds.removeAll(pageIds);
      } else {
        _selectedEmployeeIds.addAll(pageIds);
      }
    });
  }

  Future<void> _deleteSelectedEmployees() async {
    if (_selectedEmployeeIds.isEmpty) return;

    final numberSelected = _selectedEmployeeIds.length;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return HeaderedAlertDialog(
          title: Text(dialogContext.l10n.employeeManagementDeleteDialogTitle),
          content: Text(
            dialogContext.l10n.employeeManagementDeleteDialogMessage(
              numberSelected.toString(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(dialogContext.l10n.commonCancel.toUpperCase()),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(
                dialogContext.l10n.commonDelete.toUpperCase(),
                style: const TextStyle(color: Colors.red),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    final idsToDelete = _selectedEmployeeIds.toList();

    try {
      for (final employeeId in idsToDelete) {
        await ref.read(employeeProvider.notifier).delete(employeeId);
      }

      if (!mounted) return;

      final remainingEmployees = ref.read(employeeProvider).employees;

      final totalPages = remainingEmployees.isEmpty
          ? 1
          : (remainingEmployees.length / _pageSize).ceil();

      setState(() {
        _selectedEmployeeIds.clear();

        // Move backward when the last page becomes empty.
        if (_currentPage >= totalPages) {
          _currentPage = totalPages - 1;
        }
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.employeeManagementDeleteSuccess(
              idsToDelete.length.toString(),
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.employeeManagementDeleteFailed(e.toString()),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(employeeProvider);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: Scaffold(
          appBar: AppBar(
            title: Text(context.l10n.employeeManagementTitle),
            elevation: 0.5,
            actions: [
              IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: context.l10n.commonRefresh,
                onPressed: _refresh,
              ),
            ],
          ),
          body: SafeArea(child: Builder(builder: (context) {
            // Only take over the whole screen before the very first load
            // ever completes. Every later fetch (search, refresh, clearing
            // the search box) must update the existing card in place instead
            // of tearing the whole screen down for a bare spinner.
            if (!_hasLoadedOnce) {
              if (state.loading) {
                return const AdminListSkeletonBody();
              }

              if (state.error != null) {
                return _buildErrorState(state.error!);
              }
            }

            final isSearching = _searchCtl.text.trim().isNotEmpty;

            if (!state.loading && !isSearching && state.employees.isEmpty) {
              if (state.error != null) {
                return _buildErrorState(state.error!);
              }
              return _buildEmptyState();
            }

            return _buildEmployeeList(state.employees, loading: state.loading);
          }))),
    );
  }

  Widget _buildEmployeeList(
    List<EmployeeResponse> loadedEmployees, {
    required bool loading,
  }) {
    // The server already narrowed loadedEmployees by _statusFilter (see
    // that field's doc comment); the salary sort only re-orders on top of
    // that, client-side — so the count/paging/select-all below all follow
    // it too.
    final storeOptions =
        StoreFilter.storesOf<EmployeeResponse>(loadedEmployees, (e) => e.storeId, (e) => e.storeName);
    final crossStore = _crossStore && storeOptions.length > 1;
    final inStore = crossStore
        ? loadedEmployees.where((e) => StoreFilter.matches(_storeFilter, [if (e.storeId != null) e.storeId!])).toList()
        : loadedEmployees;
    final allEmployees = _salarySort.apply(inStore);
    final totalItems = allEmployees.length;
    final totalPages = math.max(1, (totalItems / _pageSize).ceil());

    // Protect against an invalid page after data changes.
    final safeCurrentPage = math.min(_currentPage, totalPages - 1);

    final startIndex = safeCurrentPage * _pageSize;
    final endIndex = math.min(startIndex + _pageSize, totalItems);

    final pageEmployees = allEmployees.sublist(startIndex, endIndex);

    final pageIds = pageEmployees.map((employee) => employee.id).toSet();

    final allPageItemsSelected =
        pageIds.isNotEmpty && pageIds.every(_selectedEmployeeIds.contains);

    final somePageItemsSelected = pageIds.any(_selectedEmployeeIds.contains);

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(28),
        children: [
          Card(
            color: Colors.white,
            elevation: 3,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(30, 28, 30, 22),
                  child: Row(
                    children: [
                      if (_canAdd)
                      ElevatedButton.icon(
                        key: const ValueKey('employee-add'),
                        onPressed: _openCreateEmployee,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: PosTheme.primaryGreen,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(160, 50),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        icon: const Icon(Icons.add),
                        label: Text(
                          context.l10n.employeeManagementAddEmployee,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),

                      if (_canAdd) const SizedBox(width: 12),

                      // Delete icon near ADD EMPLOYEE.
                      if (_canDelete)
                      IconButton(
                        key: const ValueKey('employee-delete-selected'),
                        tooltip: context
                            .l10n.employeeManagementDeleteSelectedTooltip,
                        onPressed: _selectedEmployeeIds.isEmpty
                            ? null
                            : _deleteSelectedEmployees,
                        style: IconButton.styleFrom(
                          minimumSize: const Size(50, 50),
                          foregroundColor: Colors.red,
                          disabledForegroundColor: Colors.grey.shade400,
                          side: BorderSide(
                            color: _selectedEmployeeIds.isEmpty
                                ? Colors.grey.shade300
                                : Colors.red,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        icon: const Icon(Icons.delete_outline),
                      ),

                      if (_canDelete && _selectedEmployeeIds.isNotEmpty) ...[
                        const SizedBox(width: 12),
                        Text(
                          context.l10n.employeeManagementSelectedCount(
                            _selectedEmployeeIds.length.toString(),
                          ),
                          style: const TextStyle(
                            fontWeight: FontWeight.w500,
                            color: Colors.black54,
                          ),
                        ),
                      ],

                      const SizedBox(width: 12),

                      // Status filter, salary sort, and search box all on
                      // this same toolbar row (rather than a separate row
                      // below, the way item_management_screen.dart's sort
                      // row works) — Wrap so they reflow onto a second
                      // line instead of overflowing on a narrow window.
                      Expanded(
                        child: Wrap(
                          alignment: WrapAlignment.end,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            if (crossStore)
                              StoreFilterDropdown(
                                stores: storeOptions,
                                value: _storeFilter,
                                onChanged: (v) => setState(() {
                                  _storeFilter = v;
                                  _currentPage = 0;
                                }),
                              ),
                            _buildStatusFilter(),
                            if (_canSeeSalary) _buildSalarySortChip(),
                            SizedBox(
                              width: 260,
                              height: 42,
                              child: TextField(
                                controller: _searchCtl,
                                onChanged: _search,
                                decoration: InputDecoration(
                                  hintText:
                                      context.l10n.employeeManagementSearchHint,
                                  prefixIcon:
                                      const Icon(Icons.search, size: 20),
                                  suffixIcon: _searchCtl.text.isNotEmpty
                                      ? IconButton(
                                          icon:
                                              const Icon(Icons.clear, size: 18),
                                          onPressed: () {
                                            _searchCtl.clear();
                                            _search('');
                                          },
                                        )
                                      : null,
                                  filled: true,
                                  fillColor: PosTheme.backgroundPage,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(
                                      PosTheme.radiusMedium,
                                    ),
                                    borderSide: BorderSide.none,
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 0,
                                    horizontal: 12,
                                  ),
                                  isDense: true,
                                ),
                                style: const TextStyle(fontSize: 14),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 28,
                    vertical: 18,
                  ),
                  child: Row(
                    children: [
                      if (_canDelete)
                      SizedBox(
                        width: 42,
                        child: Checkbox(
                          tristate: true,
                          value: allPageItemsSelected
                              ? true
                              : somePageItemsSelected
                                  ? null
                                  : false,
                          onChanged: (_) => _toggleCurrentPage(pageEmployees),
                        ),
                      ),
                      if (_canDelete) const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          context.l10n.employeeManagementEmployeesHeader,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.black54,
                          ),
                        ),
                      ),
                      Text(
                        context.l10n.employeeManagementShowingCount(
                          pageEmployees.length.toString(),
                          totalItems.toString(),
                        ),
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                if (pageEmployees.isEmpty)
                  _buildNoResultsRow(loading: loading)
                else
                  ...pageEmployees.map((e) => _buildEmployeeRow(e, showStore: crossStore)),
                if (pageEmployees.isNotEmpty)
                  _buildPaginationControls(
                    currentPage: safeCurrentPage,
                    totalPages: totalPages,
                    totalItems: totalItems,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNoResultsRow({required bool loading}) {
    if (loading) {
      return const AdminListSkeleton(rowCount: 4);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_off, size: 44, color: Colors.grey.shade400),
            const SizedBox(height: 12),
            Text(
              context.l10n.employeeManagementNoEmployeesFound,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: Colors.black54,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmployeeRow(EmployeeResponse employee, {required bool showStore}) {
    final selected = _selectedEmployeeIds.contains(employee.id);

    final subtitleParts = [
      if (employee.position != null && employee.position!.isNotEmpty)
        employee.position!,
      if (employee.department != null && employee.department!.isNotEmpty)
        employee.department!,
    ];

    final subtitle = subtitleParts.isEmpty
        ? context.l10n.employeeManagementNoPositionSet
        : subtitleParts.join(' • ');

    final isActive = employee.status.toUpperCase() == 'ACTIVE';

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 18),
          child: Row(
            children: [
              if (_canDelete)
              SizedBox(
                width: 42,
                child: Checkbox(
                  value: selected,
                  onChanged: (value) =>
                      _toggleEmployee(employee.id, value ?? false),
                ),
              ),
              if (_canDelete) const SizedBox(width: 12),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: _canEdit ? () => _openEditEmployee(employee) : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 24,
                          backgroundColor: PosTheme.primaryGreen,
                          child: const Icon(Icons.person, color: Colors.white),
                        ),
                        const SizedBox(width: 22),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                employee.fullName,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  color: Colors.black54,
                                ),
                              ),
                              if (showStore) ...[
                                const SizedBox(height: 6),
                                Builder(builder: (context) {
                                  final (label, muted) = _storeBadge(employee);
                                  return StoreBadge(
                                      key: ValueKey('employee-store-badge-${employee.id}'), label: label, muted: muted);
                                }),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: isActive
                      ? PosTheme.successGreen.withOpacity(0.12)
                      : PosTheme.errorRed.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  employee.status,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isActive ? PosTheme.successGreen : PosTheme.errorRed,
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }

  Widget _buildPaginationControls({
    required int currentPage,
    required int totalPages,
    required int totalItems,
  }) {
    final firstItem = totalItems == 0 ? 0 : currentPage * _pageSize + 1;
    final lastItem = math.min((currentPage + 1) * _pageSize, totalItems);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Text(
            context.l10n.employeeManagementRangeOfTotal(
              firstItem.toString(),
              lastItem.toString(),
              totalItems.toString(),
            ),
            style: const TextStyle(color: Colors.black54),
          ),
          const SizedBox(width: 20),
          IconButton(
            tooltip: context.l10n.employeeManagementFirstPage,
            onPressed: currentPage == 0
                ? null
                : () => setState(() => _currentPage = 0),
            icon: const Icon(Icons.first_page),
          ),
          IconButton(
            tooltip: context.l10n.employeeManagementPreviousPage,
            onPressed: currentPage == 0
                ? null
                : () => setState(() => _currentPage = currentPage - 1),
            icon: const Icon(Icons.chevron_left),
          ),
          Container(
            constraints: const BoxConstraints(minWidth: 100),
            alignment: Alignment.center,
            child: Text(
              context.l10n.employeeManagementPageOf(
                (currentPage + 1).toString(),
                totalPages.toString(),
              ),
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
          IconButton(
            tooltip: context.l10n.employeeManagementNextPage,
            onPressed: currentPage >= totalPages - 1
                ? null
                : () => setState(() => _currentPage = currentPage + 1),
            icon: const Icon(Icons.chevron_right),
          ),
          IconButton(
            tooltip: context.l10n.employeeManagementLastPage,
            onPressed: currentPage >= totalPages - 1
                ? null
                : () => setState(() => _currentPage = totalPages - 1),
            icon: const Icon(Icons.last_page),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Align(
          alignment: Alignment.center,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: 650,
            ),
            child: Card(
              color: Colors.white,
              elevation: 3,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 40,
                  vertical: 45,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 105,
                      height: 105,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade200,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.people,
                        size: 52,
                        color: Colors.grey,
                      ),
                    ),
                    const SizedBox(height: 28),
                    Text(
                      context.l10n.employeeManagementEmptyTitle,
                      style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      context.l10n.employeeManagementEmptyDescription,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 18,
                        color: Colors.black54,
                      ),
                    ),
                    if (_canAdd) const SizedBox(height: 28),
                    if (_canAdd)
                    ElevatedButton.icon(
                      onPressed: _openCreateEmployee,
                      style: ElevatedButton.styleFrom(
                        // backgroundColor: primaryGreen,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(165, 54),
                      ),
                      icon: const Icon(Icons.add),
                      label: Text(
                        context.l10n.employeeManagementAddEmployee,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildErrorState(String error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline,
              size: 64,
              color: Colors.red,
            ),
            const SizedBox(height: 16),
            Text(
              error,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: () {},
              child: Text(context.l10n.commonRetry.toUpperCase()),
            ),
          ],
        ),
      ),
    );
  }
}
