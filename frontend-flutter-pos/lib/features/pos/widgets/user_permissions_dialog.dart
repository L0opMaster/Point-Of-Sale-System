import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend_flutter_pos/core/config/pos_theme.dart';

import '../../../core/utils/api_error_text.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/permissions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/permission_tree.dart';
import '../models/user_account_model.dart';
import '../services/user_account_service.dart';
import '../../../core/widgets/dialog_header.dart';

/// The extra-permission list to send back to the server.
///
/// The dialog only shows the permissions the caller may hand out ([UserPermissionsResponse.grantable]). Extra permissions the
/// user already holds that the caller does NOT hold are hidden, so they are sent back unchanged: the server refuses (403) any
/// list that adds or drops a permission the caller lacks, and dropping them silently would do exactly that.
List<String> extraPermissionsToSend(final UserPermissionsResponse info, final Set<String> checked) {
  // what the dialog offers: the caller's grantable permissions, minus the legacy rows it never shows
  final Set<String> offered = info.grantable
      .map((final PermissionOption o) => Permissions.normalize(o.name))
      .where((final String n) => !PermissionTree.isHidden(n))
      .toSet();
  return <String>[
    ...checked,
    ...info.extraPermissions.where((final String p) => !offered.contains(Permissions.normalize(p)) && !checked.contains(Permissions.normalize(p))),
  ];
}

/// Lets a manager give one staff member extra permissions on top of their role. Only the permissions the manager holds are
/// offered (the server enforces the same subset rule); permissions the role already gives are shown ticked and locked.
Future<void> showUserPermissionsDialog(final BuildContext context, final WidgetRef ref, final UserAccountResponse user) async {
  final UserAccountService service = ref.read(userAccountServiceProvider);
  await showDialog<void>(
    context: context,
    builder: (final BuildContext dialogContext) => _UserPermissionsDialog(user: user, service: service),
  );
}

class _UserPermissionsDialog extends StatefulWidget {
  const _UserPermissionsDialog({required this.user, required this.service});

  final UserAccountResponse user;
  final UserAccountService service;

  @override
  State<_UserPermissionsDialog> createState() => _UserPermissionsDialogState();
}

class _UserPermissionsDialogState extends State<_UserPermissionsDialog> {
  UserPermissionsResponse? _info;
  Set<String> _checked = <String>{};
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final UserPermissionsResponse info = await widget.service.getPermissions(widget.user.id);
      if (!mounted) return;
      setState(() {
        _info = info;
        _checked = info.extraPermissions.map(Permissions.normalize).toSet();
      });
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorText(context, e));
    }
  }

  Future<void> _save() async {
    final UserPermissionsResponse info = _info!;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.service.setPermissions(widget.user.id, extraPermissionsToSend(info, _checked));
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      // 403 "You cannot grant permissions you do not possess" and the rest: the server's words
      if (mounted) {
        setState(() {
          _saving = false;
          _error = apiErrorText(context, e);
        });
      }
    }
  }

  /// The tree as the user sees it: the drawer's menus in the drawer's order, each with only the permissions the caller may hand out
  /// (anything else is not offered). A screen row carries its sensitive actions nested under it (menu -> screen -> actions). A permission
  /// the tree does not place lands in "Other permissions", so nothing grantable is hidden; the legacy rows nothing checks any more are
  /// never offered.
  List<_VisibleGroup> _visibleGroups(final UserPermissionsResponse info, final AppLocalizations l10n) {
    final Map<String, PermissionOption> grantable = {
      for (final o in info.grantable)
        if (!PermissionTree.isHidden(o.name)) Permissions.normalize(o.name): o,
    };
    final List<_VisibleGroup> out = <_VisibleGroup>[];
    for (final g in PermissionTree.groups) {
      final rows = <_VisibleRow>[];
      for (final c in g.children) {
        final actions = <_VisibleRow>[
          for (final a in c.actions)
            if (grantable.containsKey(a.permission)) _VisibleRow(a.permission, a.title(l10n), const <String>[]),
        ];
        if (grantable.containsKey(c.permission)) {
          rows.add(_VisibleRow(c.permission, c.title(l10n), c.opens.map((o) => o(l10n)).toList(), actions: actions));
        } else {
          // the caller may hand out the actions but not the screen itself: there is no screen row to nest them under
          rows.addAll(actions);
        }
      }
      if (rows.isNotEmpty) out.add(_VisibleGroup(g.id, g.icon, g.title(l10n), PermissionTree.recommendation(l10n, g.audience), rows));
    }
    final placed = PermissionTree.placed;
    final others = <_VisibleRow>[
      for (final e in grantable.entries)
        if (!placed.contains(e.key)) _VisibleRow(e.key, (e.value.description ?? '').isEmpty ? e.key : e.value.description!, const <String>[]),
    ];
    if (others.isNotEmpty) out.add(_VisibleGroup('other', Icons.more_horiz, l10n.permGroupOther, '', others));
    return out;
  }

  /// The permissions this caller may hand out, as the dialog offers them (normalized, without the never-offered legacy rows).
  Set<String> _offered(final UserPermissionsResponse info) => <String>{
        for (final o in info.grantable)
          if (!PermissionTree.isHidden(o.name)) Permissions.normalize(o.name),
      };

  /// Ticks or clears one row. Ticking an action also ticks its screen (an action is useless without the screen it lives on, and the screen
  /// is what shows the menu entry); clearing a screen clears its actions. What the role already gives is never touched.
  void _setRow(final String permission, final bool on, final Set<String> fromRole) {
    final Set<String> offered = _offered(_info!);
    setState(() {
      if (on) {
        _checked.add(permission);
        final String? screen = PermissionTree.screenOf(permission);
        if (screen != null && offered.contains(screen) && !fromRole.contains(screen)) _checked.add(screen);
      } else {
        _checked.remove(permission);
        for (final String a in PermissionTree.actionsOf(permission)) {
          if (!fromRole.contains(a)) _checked.remove(a);
        }
      }
    });
  }

  /// Ticks or clears every permission of [group] (screens and their actions) that can be changed here (the ones the role already gives
  /// stay as they are).
  void _toggleGroup(final _VisibleGroup group, final Set<String> fromRole) {
    final selectable = group.all.map((r) => r.permission).where((p) => !fromRole.contains(p)).toList();
    if (selectable.isEmpty) return;
    final allOn = selectable.every(_checked.contains);
    setState(() => allOn ? _checked.removeAll(selectable) : _checked.addAll(selectable));
  }

  Widget _groupTile(final _VisibleGroup g, final Set<String> fromRole, final AppLocalizations l10n) {
    final selectable = g.all.where((r) => !fromRole.contains(r.permission)).map((r) => r.permission).toList();
    final onCount = g.all.where((r) => fromRole.contains(r.permission) || _checked.contains(r.permission)).length;
    // master checkbox: all on / none on / some on (the role's own permissions count as on)
    final bool? master = onCount == g.all.length ? true : (onCount == 0 ? false : null);
    final hasExtra = g.all.any((r) => _checked.contains(r.permission));
    return ExpansionTile(
      key: PageStorageKey<String>('perm-group-${g.id}'),
      initiallyExpanded: hasExtra,
      tilePadding: const EdgeInsets.symmetric(horizontal: 4),
      childrenPadding: const EdgeInsets.only(left: 36),
      leading: Checkbox(
        key: ValueKey('perm-group-check-${g.id}'),
        tristate: true,
        value: master,
        onChanged: _saving || selectable.isEmpty ? null : (_) => _toggleGroup(g, fromRole),
      ),
      title: Row(
        children: [
          Icon(g.icon, size: 18, color: Colors.black54),
          const SizedBox(width: 8),
          Expanded(child: Text(g.title, key: ValueKey('perm-group-${g.id}'), style: const TextStyle(fontWeight: FontWeight.w600))),
        ],
      ),
      subtitle: Text(
        [if (g.recommendation.isNotEmpty) g.recommendation, '$onCount/${g.all.length}'].join(' · '),
        key: ValueKey('perm-group-sub-${g.id}'),
        style: const TextStyle(fontSize: 12),
      ),
      children: [
        for (final r in g.rows) ...[
          _rowTile(r, fromRole, l10n),
          // level 3: the screen's sensitive actions, indented under it
          for (final a in r.actions) _rowTile(a, fromRole, l10n, nested: true),
        ],
      ],
    );
  }

  Widget _rowTile(final _VisibleRow r, final Set<String> fromRole, final AppLocalizations l10n, {final bool nested = false}) {
    final inRole = fromRole.contains(r.permission);
    return CheckboxListTile(
      key: ValueKey('perm-${r.permission}'),
      dense: true,
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: EdgeInsets.only(left: nested ? 32 : 0),
      title: Text(r.title),
      subtitle: inRole
          ? Text(l10n.userPermissionsFromRole)
          : (r.opens.isEmpty ? null : Text(l10n.permOpens(r.opens.join(', ')), style: const TextStyle(fontSize: 12))),
      value: inRole || _checked.contains(r.permission),
      onChanged: _saving || inRole ? null : (final bool? v) => _setRow(r.permission, v == true, fromRole),
    );
  }

  @override
  Widget build(final BuildContext context) {
    final UserPermissionsResponse? info = _info;
    final AppLocalizations l10n = context.l10n;
    final Set<String> fromRole = info?.rolePermissions.map(Permissions.normalize).toSet() ?? <String>{};
    final List<_VisibleGroup> groups = info == null ? const <_VisibleGroup>[] : _visibleGroups(info, l10n);
    return HeaderedAlertDialog(
      closeEnabled: !_saving,
      key: const ValueKey('user-permissions-dialog'),
      title: Text(l10n.userPermissionsDialogTitle(widget.user.fullName)),
      content: SizedBox(
        width: 520,
        child: info == null && _error == null
            ? const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()))
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (info != null) ...<Widget>[
                      Text(l10n.userPermissionsRoleHint(info.roles.join(', ')), style: const TextStyle(color: Colors.black54, fontSize: 12)),
                      if (groups.isEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(l10n.userPermissionsNoneToGive)),
                      for (final g in groups) _groupTile(g, fromRole, l10n),
                    ],
                    if (_error != null) ...<Widget>[
                      const SizedBox(height: 12),
                      Text(_error!, key: const ValueKey('user-permissions-error'), style: const TextStyle(color: PosTheme.errorRed)),
                    ],
                  ],
                ),
              ),
      ),
      actions: <Widget>[
        TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: Text(l10n.commonCancel)),
        ElevatedButton(
          key: const ValueKey('user-permissions-save'),
          onPressed: _saving || info == null ? null : _save,
          style: ElevatedButton.styleFrom(backgroundColor: PosTheme.primaryGreen, foregroundColor: Colors.white),
          child: Text(l10n.commonSave),
        ),
      ],
    );
  }
}

/// One row the dialog shows: a permission the caller may grant, with its title and the other screens it opens. A screen row also
/// carries the sensitive actions nested under it.
class _VisibleRow {
  const _VisibleRow(this.permission, this.title, this.opens, {this.actions = const <_VisibleRow>[]});
  final String permission;
  final String title;
  final List<String> opens;
  final List<_VisibleRow> actions;
}

class _VisibleGroup {
  const _VisibleGroup(this.id, this.icon, this.title, this.recommendation, this.rows);
  final String id;
  final IconData icon;
  final String title;
  final String recommendation;
  final List<_VisibleRow> rows;

  /// Every row of the menu, screens and their nested actions (what the master checkbox and the n/m count cover).
  List<_VisibleRow> get all => <_VisibleRow>[for (final r in rows) ...[r, ...r.actions]];
}
