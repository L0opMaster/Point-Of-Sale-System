import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/features/pos/models/user_account_model.dart';
import 'package:frontend_flutter_pos/features/pos/providers/role_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/user_account_provider.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/my_stores_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/utils/api_error_text.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/services/store_admin_service.dart';
import '../../../core/utils/user_access.dart';
import '../services/user_account_service.dart';
import '../services/user_store_service.dart';
import '../utils/role_limits.dart';
import '../widgets/store_assignment_field.dart';
import '../../../core/widgets/store_filter_dropdown.dart';
import '../widgets/user_permissions_dialog.dart';
import '../../../core/widgets/dialog_header.dart';

class UserAccountScreen extends ConsumerStatefulWidget {
  const UserAccountScreen({super.key});

  @override
  ConsumerState<UserAccountScreen> createState() => _UserAccountScreenState();
}

class _UserAccountScreenState extends ConsumerState<UserAccountScreen> {
  static const int _pageSize = 6;

  final TextEditingController _searchCtl = TextEditingController();
  int _currentPage = 0;
  bool _hasLoadedOnce = false;

  // Each user's store(s) (memberships). Not available when the caller may not read them (needs USERS_STORES_MANAGE): then no badge and
  // no store section are shown.
  List<StoreRecord> _stores = const [];
  Map<int, Set<int>> _memberships = const {};
  bool _storesAvailable = false;

  /// Top management's store filter (see [StoreFilter]), applied on the client: a user passes when they are a member of the store, or
  /// when the server flags the account `allStoresAccess`. Null = every store.
  int? _storeFilter;

  /// The Store column and the store filter: top management only, when memberships could be read, and only when the company has > 1 store.
  /// A single-store shop or branch manager's list is already only one store.
  bool get _crossStore => ref.watch(canSwitchStoreProvider) && _storesAvailable && _stores.length > 1;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      await ref.read(userAccountProvider.notifier).load();
      await ref.read(roleProvider.notifier).load();
      if (mounted) setState(() => _hasLoadedOnce = true);
    });
  }

  /// Loads the stores and every listed user's active store ids (a few requests at a time).
  Future<void> _loadStores(List<UserAccountResponse> users) async {
    final service = ref.read(userStoreServiceProvider);
    try {
      final stores = await service.listStores();
      final memberships = await service.activeStoreIdsFor(users.map((u) => u.id));
      if (!mounted) return;
      setState(() {
        _stores = stores;
        _memberships = memberships;
        _storesAvailable = users.isEmpty || memberships.isNotEmpty;
      });
    } catch (_) {
      if (mounted) setState(() => _storesAvailable = false);
    }
  }

  /// A general's store: the store the app is working in, else their only store (null when neither is known).
  int? _lockedStoreId() {
    final mine = ref.read(myStoresProvider).valueOrNull;
    return ref.read(activeStoreIdProvider) ?? (mine != null && mine.length == 1 ? mine.single.id : null);
  }

  String _lockedStoreName(int? id) =>
      _stores.where((s) => s.id == id).map((s) => s.name).firstOrNull ??
      ref.read(myStoresProvider).valueOrNull?.where((s) => s.id == id).map((s) => s.name).firstOrNull ??
      '—';

  /// The store text for a user's badge: "All stores" only when the server flags THIS account `allStoresAccess`, otherwise their memberships.
  (String label, bool muted) _storeBadge(UserAccountResponse user) {
    final l10n = context.l10n;
    if (user.allStoresAccess) return (l10n.storeSwitcherAllStores, false);
    final label = UserStoreService.label(_memberships[user.id] ?? const {}, _stores, l10n.storeSwitcherAllStores);
    return (label ?? l10n.storeAssignmentNone, label == null);
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  void _search(String value) {
    setState(() => _currentPage = 0);
  }

  List<UserAccountResponse> _filtered(List<UserAccountResponse> all) {
    final users = _crossStore
        ? all
            .where((u) => StoreFilter.matches(_storeFilter, _memberships[u.id] ?? const <int>{}, everyStore: u.allStoresAccess))
            .toList()
        : all;
    final needle = _searchCtl.text.trim().toLowerCase();
    if (needle.isEmpty) return users;
    return users
        .where((u) =>
            u.fullName.toLowerCase().contains(needle) ||
            u.email.toLowerCase().contains(needle) ||
            (u.username?.toLowerCase().contains(needle) ?? false) ||
            u.roles.any((r) => r.toLowerCase().contains(needle)))
        .toList();
  }

  // Level 3: each control needs its own right (V198; a role change needs USERS_ROLE_ASSIGN); the server enforces them too.
  bool get _canAdd => UserAccess.canAddUser(ref.watch(currentUserProvider));
  bool get _canSetStatus => UserAccess.canSetUserStatus(ref.watch(currentUserProvider));

  Future<void> _openCreateUserDialog() async {
    // Every role the caller may give, without OWNER / SYSTEM_ADMIN unless they are one themselves. A branch manager cannot read the role
    // catalogue, so the names then come from the user-management endpoint (see assignableRoleNames).
    final roleNames = await assignableRoleNames(
      roleState: ref.read(roleProvider),
      caller: ref.read(currentUserProvider),
      service: ref.read(userAccountServiceProvider),
    );
    if (!mounted) return;
    final fullNameCtl = TextEditingController();
    final emailCtl = TextEditingController();
    final usernameCtl = TextEditingController();
    final passwordCtl = TextEditingController();
    String? selectedRole = roleNames.isNotEmpty ? roleNames.first : null;
    bool saving = false;
    String? error;
    // A king picks the store; a general (branch manager) is locked to their own: no dropdown, the store is forced.
    final king = ref.read(canAssignUserStoresProvider);
    final lockedStoreId = king ? null : _lockedStoreId();
    int? storeSelection = lockedStoreId;
    if (_stores.isEmpty) {
      try {
        _stores = await ref.read(userStoreServiceProvider).listStores();
      } catch (_) {
        // no store picker then (and no store is required)
      }
    }
    if (!mounted) return;
    final askStore = _stores.isNotEmpty;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            Future<void> save() async {
              if (fullNameCtl.text.trim().isEmpty ||
                  emailCtl.text.trim().isEmpty ||
                  passwordCtl.text.trim().isEmpty ||
                  selectedRole == null) {
                setDialogState(
                    () => error = context.l10n.userAccountAllFieldsRequired);
                return;
              }
              if (askStore && storeSelection == null) {
                setDialogState(() => error = context.l10n.storeAssignmentChoose);
                return;
              }

              setDialogState(() {
                saving = true;
                error = null;
              });

              try {
                // One store is sent with the create call itself (a branch manager may not call the membership endpoints); "All stores"
                // is a king-only choice with no single id, so it is still granted store by store afterwards.
                final boundOnCreate = askStore && storeSelection != null && storeSelection != kAllStores;
                final created = await ref.read(userAccountProvider.notifier).create(
                      UserAccountCreateRequest(
                        email: emailCtl.text.trim(),
                        username: usernameCtl.text.trim().isEmpty ? null : usernameCtl.text.trim(),
                        fullName: fullNameCtl.text.trim(),
                        password: passwordCtl.text.trim(),
                        roles: [selectedRole!],
                        storeId: boundOnCreate ? storeSelection : null,
                      ),
                    );
                if (boundOnCreate) {
                  if (mounted) _loadStores(ref.read(userAccountProvider).users);
                } else if (askStore && storeSelection != null) {
                  // The login exists now; the extra stores are separate calls, so a failure here is reported, not hidden.
                  try {
                    await ref.read(userStoreServiceProvider).assign(created.id, storeSelection!, _stores);
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(this.context).showSnackBar(SnackBar(
                        content: Text(this.context.l10n.storeAssignmentSaveFailed('$e')),
                        backgroundColor: PosTheme.errorRed,
                      ));
                    }
                  }
                  if (mounted) _loadStores(ref.read(userAccountProvider).users);
                }
                if (context.mounted) Navigator.of(dialogContext).pop();
              } catch (e) {
                setDialogState(() {
                  saving = false;
                  error = context.l10n.userAccountCreateFailed('$e');
                });
              }
            }

            return HeaderedAlertDialog(
              closeEnabled: !saving,
              title: Text(context.l10n.userAccountAddTitle),
              content: SizedBox(
                width: 380,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: fullNameCtl,
                        decoration: InputDecoration(
                          labelText: context.l10n.userAccountFullNameLabel,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: emailCtl,
                        decoration: InputDecoration(
                          labelText: context.l10n.userAccountEmailLabel,
                          border: const OutlineInputBorder(),
                        ),
                        keyboardType: TextInputType.emailAddress,
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: usernameCtl,
                        decoration: const InputDecoration(
                          labelText: 'Username (optional)',
                          hintText: 'e.g. cashier1',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: passwordCtl,
                        decoration: InputDecoration(
                          labelText: context.l10n.userAccountPasswordLabel,
                          border: const OutlineInputBorder(),
                        ),
                        obscureText: true,
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: selectedRole,
                        decoration: InputDecoration(
                          labelText: context.l10n.userAccountRoleLabel,
                          border: const OutlineInputBorder(),
                        ),
                        items: roleNames.map((name) => DropdownMenuItem(value: name, child: Text(name))).toList(),
                        onChanged: (value) {
                          setDialogState(() {
                            selectedRole = value;
                          });
                        },
                      ),
                      if (askStore) ...[
                        const SizedBox(height: 12),
                        if (king)
                          StoreAssignmentField(
                            stores: _stores,
                            value: storeSelection,
                            allowAll: true,
                            onChanged: (v) => setDialogState(() {
                              storeSelection = v;
                              error = null;
                            }),
                          )
                        else
                          InputDecorator(
                            key: const ValueKey('store-assignment-locked'),
                            decoration: InputDecoration(
                              labelText: context.l10n.storeAssignmentLabel,
                              border: const OutlineInputBorder(),
                              prefixIcon: const Icon(Icons.lock_outline, size: 18),
                            ),
                            child: Text(context.l10n.employeeAssignedStore(_lockedStoreName(lockedStoreId))),
                          ),
                      ],
                      if (error != null) ...[
                        const SizedBox(height: 12),
                        Text(error!,
                            style: const TextStyle(color: PosTheme.errorRed)),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed:
                      saving ? null : () => Navigator.of(dialogContext).pop(),
                  child: Text(context.l10n.commonCancel.toUpperCase()),
                ),
                ElevatedButton(
                  onPressed: saving ? null : save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: PosTheme.primaryGreen,
                    foregroundColor: Colors.white,
                  ),
                  child: saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : Text(context.l10n.userAccountCreateButton.toUpperCase()),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// The roles the server lets this user hand out (GET /api/roles/access); a user holding a role outside that list
  /// (an OWNER or SYSTEM_ADMIN account, for a system administrator) cannot be changed from here.
  bool _mayChange(UserAccountResponse user) {
    final access = ref.read(roleProvider).access;
    final me = ref.read(currentUserProvider);
    return me != null &&
        (UserAccess.canAssignRoles(me) || ref.read(canAssignUserStoresProvider)) &&
        user.roles.every(access.canAssign) &&
        user.email.toLowerCase() != (ref.read(currentUserProvider)?.email ?? '').toLowerCase();
  }

  Future<void> _openChangeRoleDialog(UserAccountResponse user) async {
    final roleState = ref.read(roleProvider);
    final me = ref.read(currentUserProvider);
    // The dialog changes the role (USERS_ROLE_ASSIGN) and the stores (USERS_STORES_MANAGE); each half is offered only to who holds its right (the store half also needs the all-stores scope).
    final mayRole = UserAccess.canAssignRoles(me);
    final mayStores = ref.read(canAssignUserStoresProvider); // allStoresAccess AND USERS_STORES_MANAGE: Top Management
    final choices = mayRole
        ? await assignableRoleNames(roleState: roleState, caller: me, service: ref.read(userAccountServiceProvider))
        : <String>[];
    if (!mounted) return;
    String? selected = user.roles.isNotEmpty && choices.contains(user.roles.first) ? user.roles.first : (choices.isNotEmpty ? choices.first : null);
    final reasonCtl = TextEditingController();
    bool confirming = false;
    bool saving = false;
    String? error;
    // The store section only exists when the stores and this user's memberships could be read.
    final initialStore = _storesAvailable && mayStores ? UserStoreService.selectionFrom(_memberships[user.id] ?? const {}, _stores) : null;
    int? storeSelection = initialStore;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final current = user.roles.isEmpty ? '-' : user.roles.join(', ');
          final roleChanged = mayRole && !(selected != null && user.roles.length == 1 && user.roles.first == selected);
          final storeChanged = mayStores && _storesAvailable && storeSelection != null && storeSelection != initialStore;
          Future<void> apply() async {
            setDialogState(() {
              saving = true;
              error = null;
            });
            try {
              if (roleChanged) {
                await ref.read(userAccountProvider.notifier).assignRole(user.id, selected!, reason: reasonCtl.text);
                unawaited(ref.read(permissionSyncProvider).refreshNow(force: true));
              }
              if (storeChanged) {
                final service = ref.read(userStoreServiceProvider);
                await service.assign(user.id, storeSelection!, _stores);
                final ids = await service.activeStoreIds(user.id);
                if (mounted) setState(() => _memberships = {..._memberships, user.id: ids});
              }
              if (context.mounted) Navigator.of(dialogContext).pop();
              if (mounted) {
                ScaffoldMessenger.of(this.context).showSnackBar(SnackBar(content: Text(this.context.l10n.roleChangeDone)));
              }
            } catch (e) {
              // last-owner protection, "only an owner can ...", and the rest: the server's words
              setDialogState(() {
                saving = false;
                confirming = false;
                error = apiErrorText(context, e);
              });
            }
          }

          return HeaderedAlertDialog(
            closeEnabled: !saving,
            key: const ValueKey('change-role-dialog'),
            title: Text(context.l10n.roleChangeTitle(user.fullName)),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!confirming) ...[
                    if (mayRole)
                    DropdownButtonFormField<String>(
                      key: const ValueKey('change-role-dropdown'),
                      initialValue: selected,
                      decoration: InputDecoration(
                        labelText: context.l10n.userAccountRoleLabel,
                        border: const OutlineInputBorder(),
                      ),
                      items: choices.map((r) => DropdownMenuItem(value: r, child: Text(r))).toList(),
                      onChanged: (v) => setDialogState(() {
                        selected = v;
                      }),
                    ),
                    if (_storesAvailable && mayStores) ...[
                      if (mayRole) const SizedBox(height: 12),
                      StoreAssignmentField(
                        stores: _stores,
                        value: storeSelection,
                        allowAll: true,
                        onChanged: (v) => setDialogState(() => storeSelection = v),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: reasonCtl,
                      decoration: InputDecoration(labelText: context.l10n.approvalReasonOptional, isDense: true),
                    ),
                  ] else
                    Text(context.l10n.roleChangeConfirm(user.fullName, current, selected ?? '-'),
                        key: const ValueKey('change-role-confirm-text')),
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(error!, key: const ValueKey('change-role-error'), style: const TextStyle(color: PosTheme.errorRed)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.of(dialogContext).pop(),
                child: Text(context.l10n.commonCancel),
              ),
              ElevatedButton(
                key: const ValueKey('change-role-submit'),
                onPressed: saving || (roleChanged && selected == null) || (!roleChanged && !storeChanged)
                    ? null
                    : () {
                        // a role change asks for confirmation first; a store-only change saves straight away
                        if (roleChanged && !confirming) {
                          setDialogState(() => confirming = true);
                        } else {
                          apply();
                        }
                      },
                style: ElevatedButton.styleFrom(backgroundColor: PosTheme.primaryGreen, foregroundColor: Colors.white),
                child: Text(confirming ? context.l10n.roleChangeConfirmButton : (roleChanged ? context.l10n.roleChangeAction : context.l10n.commonSave)),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _toggleActive(UserAccountResponse user, bool active) async {
    try {
      await ref.read(userAccountProvider.notifier).setStatus(user.id, active);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.userAccountUpdateStatusFailed('$e')),
          backgroundColor: PosTheme.errorRed,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(userAccountProvider);
    // (Re)load each user's store whenever the list of users changes.
    ref.listen<List<UserAccountResponse>>(userAccountProvider.select((s) => s.users), (_, users) => _loadStores(users));

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.userAccountScreenTitle),
        elevation: 0.5,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: context.l10n.commonRefresh,
            onPressed: () => ref.read(userAccountProvider.notifier).load(),
          ),
        ],
      ),
      body: SafeArea(
        child: Builder(builder: (context) {
          if (!_hasLoadedOnce && state.loading) {
            return const Center(child: CircularProgressIndicator());
          }

          if (state.error != null && state.users.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(state.error!, textAlign: TextAlign.center),
              ),
            );
          }

          return _buildList(state.users, loading: state.loading);
        }),
      ),
    );
  }

  Widget _buildList(List<UserAccountResponse> allUsers, {required bool loading}) {
    final filtered = _filtered(allUsers);
    final totalItems = filtered.length;
    final totalPages = math.max(1, (totalItems / _pageSize).ceil());
    final safeCurrentPage = math.min(_currentPage, totalPages - 1);
    final startIndex = safeCurrentPage * _pageSize;
    final endIndex = math.min(startIndex + _pageSize, totalItems);
    final pageUsers = filtered.sublist(startIndex, endIndex);

    return RefreshIndicator(
      onRefresh: () => ref.read(userAccountProvider.notifier).load(),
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
                        key: const ValueKey('user-add'),
                        onPressed: _openCreateUserDialog,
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
                          context.l10n.userAccountAddButton.toUpperCase(),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      const Spacer(),
                      if (_crossStore) ...[
                        StoreFilterDropdown(
                          stores: {for (final s in _stores) s.id: s.name},
                          value: _storeFilter,
                          onChanged: (v) => setState(() {
                            _storeFilter = v;
                            _currentPage = 0;
                          }),
                        ),
                        const SizedBox(width: 12),
                      ],
                      SizedBox(
                        width: 260,
                        height: 42,
                        child: TextField(
                          controller: _searchCtl,
                          onChanged: _search,
                          decoration: InputDecoration(
                            hintText: context.l10n.userAccountSearchHint,
                            prefixIcon: const Icon(Icons.search, size: 20),
                            suffixIcon: _searchCtl.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear, size: 18),
                                    onPressed: () {
                                      _searchCtl.clear();
                                      _search('');
                                    },
                                  )
                                : null,
                            filled: true,
                            fillColor: PosTheme.backgroundPage,
                            border: OutlineInputBorder(
                              borderRadius:
                                  BorderRadius.circular(PosTheme.radiusMedium),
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
                const Divider(height: 1),
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.l10n.userAccountScreenTitle,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.black54,
                          ),
                        ),
                      ),
                      Text(
                        context.l10n.paginationShowingOfTotal(
                            '${pageUsers.length}', '$totalItems'),
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                if (pageUsers.isEmpty)
                  _buildNoResults(loading: loading)
                else
                  ...pageUsers.map(_buildUserRow),
                if (pageUsers.isNotEmpty)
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

  Widget _buildNoResults({required bool loading}) {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(
          child: SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.account_box, size: 44, color: Colors.grey.shade400),
            const SizedBox(height: 12),
            Text(
              _searchCtl.text.trim().isEmpty
                  ? context.l10n.userAccountEmptyMessage
                  : context.l10n.userAccountNoResultsMessage,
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

  Future<void> _unlockUser(UserAccountResponse user) async {
    try {
      await ref.read(userAccountProvider.notifier).unlock(user.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${user.fullName} unlocked and ready to sign in')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  Future<void> _showChangeCredentialsDialog(UserAccountResponse user) async {
    final usernameCtl = TextEditingController(text: user.username ?? '');
    final passwordCtl = TextEditingController();
    final confirmCtl = TextEditingController();
    final reasonCtl = TextEditingController();
    String? error;
    bool saving = false;

    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => HeaderedAlertDialog(
          closeEnabled: !saving,
          title: Text('Credentials · ${user.fullName}'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${user.email} (${user.roles.join(', ')})',
                    style: const TextStyle(fontSize: 13, color: Colors.black54),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: usernameCtl,
                    enabled: !saving,
                    decoration: const InputDecoration(
                      labelText: 'Username',
                      helperText: '3-50 chars: lowercase letters, numbers, . _ -',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: passwordCtl,
                    enabled: !saving,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'New Password (leave blank to keep current)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: confirmCtl,
                    enabled: !saving,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Confirm New Password',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: reasonCtl,
                    enabled: !saving,
                    decoration: const InputDecoration(
                      labelText: 'Reason (optional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(error!, style: const TextStyle(color: PosTheme.errorRed)),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      final u = usernameCtl.text.trim();
                      final pw = passwordCtl.text;
                      final usernameChanged = u.isNotEmpty && u.toLowerCase() != (user.username ?? '').toLowerCase();
                      final hasPassword = pw.isNotEmpty;
                      if (!usernameChanged && !hasPassword) {
                        setDialogState(() => error = 'Enter a new username, a new password, or both.');
                        return;
                      }
                      if (hasPassword && pw.length < 6) {
                        setDialogState(() => error = 'Password must be at least 6 characters.');
                        return;
                      }
                      if (hasPassword && pw != confirmCtl.text) {
                        setDialogState(() => error = 'Passwords do not match.');
                        return;
                      }
                      setDialogState(() {
                        saving = true;
                        error = null;
                      });
                      try {
                        await ref.read(userAccountProvider.notifier).updateCredentials(
                              user.id,
                              username: usernameChanged ? u : null,
                              newPassword: hasPassword ? pw : null,
                              reason: reasonCtl.text,
                            );
                        if (ctx.mounted) Navigator.of(ctx).pop(true);
                      } catch (e) {
                        if (ctx.mounted) {
                          setDialogState(() {
                            saving = false;
                            error = e.toString();
                          });
                        }
                      }
                    },
              child: saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Save'),
            ),
          ],
        ),
      ),
    );
    usernameCtl.dispose();
    passwordCtl.dispose();
    confirmCtl.dispose();
    reasonCtl.dispose();
    if (ok == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Credentials updated for ${user.fullName}')),
      );
    }
  }

  Widget _buildUserRow(UserAccountResponse user) {
    final me = ref.watch(currentUserProvider);
    final bool isSelf = user.email.toLowerCase() == (me?.email ?? '').toLowerCase();
    final bool hierarchyAllows = !isSelf &&
        (!user.roles.contains('SUPER_ADMIN') || (me?.roles.contains('SUPER_ADMIN') ?? false)) &&
        (!user.roles.contains('OWNER') || (me?.roles.contains('OWNER') ?? false) || (me?.roles.contains('SUPER_ADMIN') ?? false)) &&
        (!user.roles.contains('SYSTEM_ADMIN') || (me?.roles.contains('OWNER') ?? false) || (me?.roles.contains('SUPER_ADMIN') ?? false));
    final bool canUnlockTarget = user.locked &&
        hierarchyAllows &&
        (me?.permissions?.any((p) => p == 'USERS_UNLOCK' || p == 'PERM_USERS_UNLOCK') ?? false);
    final bool canManageCredsTarget = hierarchyAllows &&
        (me?.permissions?.any((p) => p == 'USERS_CREDENTIALS_MANAGE' || p == 'PERM_USERS_CREDENTIALS_MANAGE') ?? false);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: PosTheme.primaryGreen,
                child: const Icon(Icons.person, color: Colors.white),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            user.fullName,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        if (user.locked) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: PosTheme.errorRed.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'Locked',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: PosTheme.errorRed),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      user.username != null && user.username!.isNotEmpty
                          ? '@${user.username} · ${user.email}'
                          : user.email,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Colors.black54,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (_crossStore)
                          Builder(builder: (context) {
                            final (label, muted) = _storeBadge(user);
                            return StoreBadge(key: ValueKey('store-badge-${user.id}'), label: label, muted: muted);
                          }),
                        ...user.roles
                          .map((r) => Chip(
                                label: Text(
                                  r,
                                  style: const TextStyle(fontSize: 11),
                                ),
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                backgroundColor: PosTheme.primaryGreen
                                    .withValues(alpha: 0.12),
                              )),
                      ],
                    ),
                  ],
                ),
              ),
              if (canUnlockTarget)
                IconButton(
                  key: ValueKey('user-unlock-${user.id}'),
                  icon: const Icon(Icons.lock_open_outlined, color: PosTheme.errorRed),
                  tooltip: 'Unlock account & reset login limit',
                  onPressed: () => _unlockUser(user),
                ),
              if (canManageCredsTarget)
                IconButton(
                  key: ValueKey('user-credentials-${user.id}'),
                  icon: const Icon(Icons.password_outlined),
                  tooltip: 'Change username / password',
                  onPressed: () => _showChangeCredentialsDialog(user),
                ),
              // role change and store assignment share one dialog: the icon is there for whoever holds either right
              if (UserAccess.canAssignRoles(ref.watch(currentUserProvider)) || ref.watch(canAssignUserStoresProvider))
                IconButton(
                  key: ValueKey('change-role-${user.id}'),
                  icon: const Icon(Icons.manage_accounts_outlined),
                  tooltip: _mayChange(user) ? context.l10n.roleChangeAction : context.l10n.roleChangeNotAllowed,
                  onPressed: _mayChange(user) ? () => _openChangeRoleDialog(user) : null,
                ),
              if (UserAccess.canManageUserPermissions(ref.watch(currentUserProvider)) &&
                  user.email.toLowerCase() != (ref.watch(currentUserProvider)?.email ?? '').toLowerCase() &&
                  (!user.roles.contains('SUPER_ADMIN') ||
                      (ref.watch(currentUserProvider)?.roles.contains('SUPER_ADMIN') ?? false)) &&
                  (!user.roles.contains('SYSTEM_ADMIN') ||
                      (ref.watch(currentUserProvider)?.roles.contains('OWNER') ?? false) ||
                      (ref.watch(currentUserProvider)?.roles.contains('SUPER_ADMIN') ?? false)))
                IconButton(
                  key: ValueKey('user-permissions-${user.id}'),
                  icon: const Icon(Icons.tune),
                  tooltip: context.l10n.userPermissionsButtonTooltip,
                  onPressed: () => showUserPermissionsDialog(context, ref, user),
                ),
              Switch(
                value: user.active,
                activeThumbColor: PosTheme.primaryGreen,
                onChanged: (_canSetStatus &&
                        user.email.toLowerCase() !=
                            (ref.watch(currentUserProvider)?.email ?? '')
                                .toLowerCase() &&
                        (!user.roles.contains('SUPER_ADMIN') ||
                            (ref.watch(currentUserProvider)?.roles
                                    .contains('SUPER_ADMIN') ??
                                false)) &&
                        (!user.roles.contains('SYSTEM_ADMIN') ||
                            (ref.watch(currentUserProvider)?.roles
                                    .contains('OWNER') ??
                                false) ||
                            (ref.watch(currentUserProvider)?.roles
                                    .contains('SUPER_ADMIN') ??
                                false)))
                    ? (value) => _toggleActive(user, value)
                    : null,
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
            context.l10n.paginationRangeOfTotal(
                '$firstItem', '$lastItem', '$totalItems'),
            style: const TextStyle(color: Colors.black54),
          ),
          const SizedBox(width: 20),
          IconButton(
            tooltip: context.l10n.paginationFirstPage,
            onPressed: currentPage == 0
                ? null
                : () => setState(() => _currentPage = 0),
            icon: const Icon(Icons.first_page),
          ),
          IconButton(
            tooltip: context.l10n.paginationPreviousPage,
            onPressed: currentPage == 0
                ? null
                : () => setState(() => _currentPage = currentPage - 1),
            icon: const Icon(Icons.chevron_left),
          ),
          Container(
            constraints: const BoxConstraints(minWidth: 100),
            alignment: Alignment.center,
            child: Text(
              context.l10n
                  .paginationPageOfTotal('${currentPage + 1}', '$totalPages'),
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
          IconButton(
            tooltip: context.l10n.paginationNextPage,
            onPressed: currentPage >= totalPages - 1
                ? null
                : () => setState(() => _currentPage = currentPage + 1),
            icon: const Icon(Icons.chevron_right),
          ),
          IconButton(
            tooltip: context.l10n.paginationLastPage,
            onPressed: currentPage >= totalPages - 1
                ? null
                : () => setState(() => _currentPage = totalPages - 1),
            icon: const Icon(Icons.last_page),
          ),
        ],
      ),
    );
  }
}
