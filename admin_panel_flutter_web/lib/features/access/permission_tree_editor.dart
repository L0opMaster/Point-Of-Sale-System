import 'package:flutter/material.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import 'permission_tree.dart';

/// One row of the editor: a permission with its title and the other screens it opens. A screen row carries its nested actions.
class PermissionRow {
  const PermissionRow(this.permission, this.title, {this.opens = const [], this.actions = const []});

  final String permission;
  final String title;
  final List<String> opens;
  final List<PermissionRow> actions;
}

/// One group of the editor (a menu of [PermissionTree], or "Other permissions").
class PermissionGroupView {
  const PermissionGroupView(this.id, this.icon, this.title, this.recommendation, this.rows);

  final String id;
  final IconData icon;
  final String title;
  final String recommendation;
  final List<PermissionRow> rows;

  /// Every row of the group, screens and their nested actions (what the group checkbox and the n/m count cover).
  List<PermissionRow> get all => [for (final r in rows) ...[r, ...r.actions]];
}

/// The tree restricted to [offered] (normalized name -> fallback title), as the POS's permission dialog builds it: the menus in the drawer's
/// order, each with only the offered permissions; a screen row carries its offered actions; an offered action whose screen is not offered
/// stands on its own; whatever the tree does not place lands in "Other permissions"; the legacy rows nothing checks are never offered.
List<PermissionGroupView> buildPermissionGroups(final Map<String, String> offered) {
  final List<PermissionGroupView> out = [];
  for (final PermissionGroupNode g in PermissionTree.groups) {
    final List<PermissionRow> rows = [];
    for (final PermissionNode c in g.children) {
      final actions = [
        for (final PermissionNode a in c.actions)
          if (offered.containsKey(a.permission)) PermissionRow(a.permission, a.title),
      ];
      if (offered.containsKey(c.permission)) {
        rows.add(PermissionRow(c.permission, c.title, opens: c.opens, actions: actions));
      } else {
        rows.addAll(actions);
      }
    }
    if (rows.isNotEmpty) out.add(PermissionGroupView(g.id, g.icon, g.title, PermissionTree.recommendation(g.audience), rows));
  }
  final Set<String> placed = PermissionTree.placed;
  final others = [
    for (final MapEntry<String, String> e in offered.entries)
      if (!placed.contains(e.key) && !PermissionTree.isHidden(e.key)) PermissionRow(e.key, e.value),
  ]..sort((a, b) => a.permission.compareTo(b.permission));
  if (others.isNotEmpty) out.add(PermissionGroupView('other', Icons.more_horiz, 'Other permissions', '', others));
  return out;
}

/// The offered map from a list of permission names and descriptions: normalized name -> description (or the name), legacy rows dropped.
Map<String, String> offeredPermissions(final Iterable<(String name, String? description)> permissions) => {
      for (final (String name, String? description) in permissions)
        if (!PermissionTree.isHidden(name))
          PermissionNames.normalize(name): (description == null || description.trim().isEmpty) ? PermissionNames.normalize(name) : description,
    };

/// The selection rules of the tree (the POS's): ticking an action also ticks its screen (an action is useless without the screen it lives
/// on); clearing a screen clears its actions. [locked] permissions (what a user's role already gives) are never changed.
Set<String> togglePermission(
  final Set<String> selected,
  final String permission,
  final bool on, {
  required final Set<String> offered,
  final Set<String> locked = const {},
}) {
  final Set<String> next = {...selected};
  if (on) {
    next.add(permission);
    final String? screen = PermissionTree.screenOf(permission);
    if (screen != null && offered.contains(screen) && !locked.contains(screen)) next.add(screen);
  } else {
    next.remove(permission);
    for (final String a in PermissionTree.actionsOf(permission)) {
      if (!locked.contains(a)) next.remove(a);
    }
  }
  return next;
}

/// Edits a set of permissions as the POS's tree, laid out for a desktop monitor: each menu is a card (a three-state checkbox ticks or
/// clears the whole menu, with an n/m count), and inside an open card the screens - each with its sensitive actions under it - wrap into
/// two or three columns instead of one long list.
class PermissionTreeEditor extends StatefulWidget {
  const PermissionTreeEditor({
    super.key,
    required this.offered,
    required this.selected,
    required this.onChanged,
    this.locked = const {},
    this.lockedLabel = 'From role',
    this.restricted = const {},
    this.restrictedLabel = 'Only a platform administrator (Super Admin) can change this',
    this.readOnly = false,
  });

  /// What may be ticked here (normalized name -> fallback title).
  final Map<String, String> offered;

  /// The ticked permissions (normalized), not counting [locked].
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;

  /// Shown ticked and disabled (normalized): what a user's role already gives.
  final Set<String> locked;
  final String lockedLabel;

  /// Shown disabled in whatever state [selected] has them (normalized): what the caller may not change, ticked or not. Nothing here moves them,
  /// so a role keeps exactly what it held.
  final Set<String> restricted;
  final String restrictedLabel;
  final bool readOnly;

  /// Screen blocks across [width]: three on a 1080p monitor, two on a laptop, one in a narrow window.
  static int columnsFor(final double width) => width >= 1100 ? 3 : (width >= 700 ? 2 : 1);

  @override
  State<PermissionTreeEditor> createState() => _PermissionTreeEditorState();
}

class _PermissionTreeEditorState extends State<PermissionTreeEditor> {
  final TextEditingController _search = TextEditingController();
  Set<String>? _expanded;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _isOn(final String p) => widget.locked.contains(p) || widget.selected.contains(p);

  /// Neither the group checkbox nor a screen's cascade may change these.
  bool _fixed(final String p) => widget.locked.contains(p) || widget.restricted.contains(p);

  void _set(final String permission, final bool on) => widget.onChanged(
        togglePermission(widget.selected, permission, on, offered: widget.offered.keys.toSet(), locked: {...widget.locked, ...widget.restricted}),
      );

  void _toggleGroup(final PermissionGroupView g) {
    final selectable = g.all.map((r) => r.permission).where((p) => !_fixed(p)).toList();
    if (selectable.isEmpty) return;
    final bool allOn = selectable.every(widget.selected.contains);
    widget.onChanged(allOn ? ({...widget.selected}..removeAll(selectable)) : {...widget.selected, ...selectable});
  }

  /// [groups] narrowed to the rows matching the search (title or permission name); a screen stays when one of its actions matches.
  List<PermissionGroupView> _filtered(final List<PermissionGroupView> groups, final String needle) {
    if (needle.isEmpty) return groups;
    bool hit(final PermissionRow r) => r.title.toLowerCase().contains(needle) || r.permission.toLowerCase().contains(needle);
    return [
      for (final g in groups)
        if ([
          for (final r in g.rows)
            if (hit(r) || r.actions.any(hit)) PermissionRow(r.permission, r.title, opens: r.opens, actions: hit(r) ? r.actions : r.actions.where(hit).toList()),
        ]
            case final rows when rows.isNotEmpty)
          PermissionGroupView(g.id, g.icon, g.title, g.recommendation, rows),
    ];
  }

  @override
  Widget build(final BuildContext context) {
    final List<PermissionGroupView> all = buildPermissionGroups(widget.offered);
    // groups holding something open at first, the rest stay folded
    _expanded ??= {for (final g in all) if (g.all.any((r) => _isOn(r.permission))) g.id};
    final String needle = _search.text.trim().toLowerCase();
    final List<PermissionGroupView> groups = _filtered(all, needle);
    final int onCount = widget.offered.keys.where(_isOn).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 320,
              child: TextField(
                key: const ValueKey('perm-search'),
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  isDense: true,
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search permissions...',
                ),
              ),
            ),
            TextButton.icon(
              key: const ValueKey('perm-expand-all'),
              onPressed: () => setState(() => _expanded = {for (final g in all) g.id}),
              icon: const Icon(Icons.unfold_more),
              label: const Text('Expand all'),
            ),
            TextButton.icon(
              key: const ValueKey('perm-collapse-all'),
              onPressed: () => setState(() => _expanded = {}),
              icon: const Icon(Icons.unfold_less),
              label: const Text('Collapse all'),
            ),
            Text('$onCount of ${widget.offered.length} permissions on', key: const ValueKey('perm-total')),
          ],
        ),
        const SizedBox(height: 12),
        if (groups.isEmpty)
          const Padding(padding: EdgeInsets.all(24), child: Text('No permission matches.', textAlign: TextAlign.center)),
        for (final g in groups) ...[
          _groupCard(g, expanded: needle.isNotEmpty || _expanded!.contains(g.id)),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _groupCard(final PermissionGroupView g, {required bool expanded}) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final int on = g.all.where((r) => _isOn(r.permission)).length;
    final bool? master = on == g.all.length ? true : (on == 0 ? false : null);
    final bool selectable = g.all.any((r) => !_fixed(r.permission));
    return Card(
      key: ValueKey('perm-group-${g.id}'),
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: scheme.outlineVariant)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => expanded ? _expanded!.remove(g.id) : _expanded!.add(g.id)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  Checkbox(
                    key: ValueKey('perm-group-check-${g.id}'),
                    tristate: true,
                    value: master,
                    onChanged: widget.readOnly || !selectable ? null : (_) => _toggleGroup(g),
                  ),
                  Icon(g.icon, size: 20, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(g.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(
                          [if (g.recommendation.isNotEmpty) g.recommendation, '$on/${g.all.length}'].join(' · '),
                          key: ValueKey('perm-group-sub-${g.id}'),
                          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  Icon(expanded ? Icons.expand_less : Icons.expand_more),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  const double gap = 12;
                  final int columns = PermissionTreeEditor.columnsFor(constraints.maxWidth);
                  final double width = (constraints.maxWidth - gap * (columns - 1)) / columns;
                  return Wrap(
                    spacing: gap,
                    runSpacing: 4,
                    children: [for (final r in g.rows) SizedBox(width: width, child: _block(r))],
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// A screen with its actions indented under it (or a lone permission).
  Widget _block(final PermissionRow r) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _row(r, bold: r.actions.isNotEmpty),
          for (final a in r.actions) _row(a, nested: true),
        ],
      );

  Widget _row(final PermissionRow r, {bool nested = false, bool bold = false}) {
    final bool inRole = widget.locked.contains(r.permission);
    final bool restricted = widget.restricted.contains(r.permission);
    final String? subtitle =
        restricted ? widget.restrictedLabel : (inRole ? widget.lockedLabel : (r.opens.isEmpty ? null : 'Opens: ${r.opens.join(', ')}'));
    return CheckboxListTile(
      key: ValueKey('perm-${r.permission}'),
      dense: true,
      visualDensity: VisualDensity.compact,
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: EdgeInsets.only(left: nested ? 28 : 0),
      title: Text(r.title, style: bold ? const TextStyle(fontWeight: FontWeight.w600) : null),
      subtitle: subtitle == null ? null : Text(subtitle, style: const TextStyle(fontSize: 11)),
      value: _isOn(r.permission),
      onChanged: widget.readOnly || _fixed(r.permission) ? null : (v) => _set(r.permission, v == true),
    );
  }
}
