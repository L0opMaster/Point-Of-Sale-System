import 'package:flutter/material.dart';

import 'nav_registry.dart';

/// The permanent left-side menu of the web shell, built from [NavRegistry] (already filtered for the user).
///
/// * [compact] false (a desktop window): a 272 px menu with the section headers, top-level entries and collapsible groups; the group of the
///   page on screen opens by itself.
/// * [compact] true (a narrow window): an icon rail - one icon per top-level item, a group opens a pop-up list of its entries. It stays on
///   screen either way: the back office never hides its menu behind a hamburger.
class SideMenu extends StatefulWidget {
  const SideMenu({super.key, required this.sections, required this.current, required this.onSelect, this.compact = false, this.onToggleCompact});

  final List<NavSection> sections;
  final String? current;
  final ValueChanged<String> onSelect;
  final bool compact;
  final VoidCallback? onToggleCompact;

  static const double width = 272;
  static const double compactWidth = 76;

  @override
  State<SideMenu> createState() => _SideMenuState();
}

class _SideMenuState extends State<SideMenu> {
  final Map<String, ExpansionTileController> _controllers = {};

  ExpansionTileController _controllerFor(final String id) => _controllers.putIfAbsent(id, ExpansionTileController.new);

  @override
  void didUpdateWidget(covariant final SideMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.current != oldWidget.current && !widget.compact) {
      for (final NavSection s in widget.sections) {
        for (final NavItem i in s.items) {
          if (i is NavGroup && i.routes.contains(widget.current)) {
            final c = _controllers[i.id];
            if (c != null && !c.isExpanded) c.expand();
          }
        }
      }
    }
  }

  @override
  Widget build(final BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      child: SizedBox(
        width: widget.compact ? SideMenu.compactWidth : SideMenu.width,
        child: Column(
          children: [
            _BrandHeader(compact: widget.compact, scheme: scheme),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                key: const ValueKey('side-menu'),
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  for (final NavSection s in widget.sections) ...[
                    if (widget.compact)
                      const Divider(indent: 16, endIndent: 16)
                    else
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                        child: Text(
                          s.label.toUpperCase(),
                          key: ValueKey('side-menu-section-${s.id}'),
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.8, color: scheme.onSurfaceVariant),
                        ),
                      ),
                    for (final NavItem i in s.items)
                      switch (i) {
                        NavEntry() => widget.compact ? _railEntry(context, i) : _entry(context, i, indent: false),
                        NavGroup() => widget.compact ? _railGroup(context, i) : _group(context, i),
                      },
                  ],
                ],
              ),
            ),
            if (widget.onToggleCompact != null) ...[
              const Divider(height: 1),
              Align(
                alignment: widget.compact ? Alignment.center : Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: IconButton(
                    key: const ValueKey('side-menu-toggle'),
                    tooltip: widget.compact ? 'Expand sidebar' : 'Collapse sidebar',
                    onPressed: widget.onToggleCompact,
                    icon: Icon(widget.compact ? Icons.keyboard_double_arrow_right : Icons.keyboard_double_arrow_left, size: 20),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Behind the selected entry, whose icon and text are the theme's primary colour.
  static Color _selectedFill(final BuildContext context) => Theme.of(context).colorScheme.primary.withValues(alpha: 0.12);

  Widget _posBadge(final ColorScheme scheme) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text('POS', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: scheme.onSurfaceVariant)),
      );

  Widget _entry(final BuildContext context, final NavEntry e, {required bool indent}) {
    final bool ported = NavRegistry.isPorted(e.route);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: ListTile(
        key: ValueKey('nav-${e.route}'),
        dense: true,
        selected: e.route == widget.current,
        selectedTileColor: _selectedFill(context),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        contentPadding: EdgeInsets.only(left: indent ? 40 : 12, right: 12),
        leading: Icon(e.icon, size: 20, color: ported ? null : scheme.onSurfaceVariant),
        title: Text(e.label, style: ported ? null : TextStyle(color: scheme.onSurfaceVariant)),
        trailing: ported ? null : _posBadge(scheme),
        onTap: () => widget.onSelect(e.route),
      ),
    );
  }

  Widget _group(final BuildContext context, final NavGroup g) => Theme(
        // no divider lines above and below an open group
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: ValueKey('nav-group-${g.id}'),
          controller: _controllerFor(g.id),
          initiallyExpanded: g.routes.contains(widget.current),
          dense: true,
          tilePadding: const EdgeInsets.symmetric(horizontal: 20),
          leading: Icon(g.icon, size: 20),
          title: Text(g.label),
          childrenPadding: EdgeInsets.zero,
          children: [for (final NavEntry e in g.entries) _entry(context, e, indent: true)],
        ),
      );

  Widget _railEntry(final BuildContext context, final NavEntry e) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: IconButton(
          key: ValueKey('nav-${e.route}'),
          tooltip: NavRegistry.isPorted(e.route) ? e.label : '${e.label} (POS only)',
          isSelected: e.route == widget.current,
          style: IconButton.styleFrom(
            backgroundColor: e.route == widget.current ? _selectedFill(context) : null,
          ),
          icon: Icon(e.icon),
          onPressed: () => widget.onSelect(e.route),
        ),
      );

  Widget _railGroup(final BuildContext context, final NavGroup g) {
    final bool active = g.routes.contains(widget.current);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: PopupMenuButton<String>(
        key: ValueKey('nav-group-${g.id}'),
        tooltip: g.label,
        position: PopupMenuPosition.over,
        offset: const Offset(SideMenu.compactWidth - 8, 0),
        onSelected: widget.onSelect,
        itemBuilder: (_) => [
          PopupMenuItem<String>(enabled: false, child: Text(g.label, style: TextStyle(fontWeight: FontWeight.w600, color: scheme.onSurface))),
          for (final NavEntry e in g.entries)
            PopupMenuItem<String>(
              value: e.route,
              child: ListTile(
                dense: true,
                leading: Icon(e.icon, size: 20, color: NavRegistry.isPorted(e.route) ? null : scheme.onSurfaceVariant),
                title: Text(e.label, style: NavRegistry.isPorted(e.route) ? null : TextStyle(color: scheme.onSurfaceVariant)),
                trailing: NavRegistry.isPorted(e.route) ? null : _posBadge(scheme),
                selected: e.route == widget.current,
              ),
            ),
        ],
        child: Center(
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: active ? _selectedFill(context) : null,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Icon(g.icon, color: active ? scheme.primary : null),
          ),
        ),
      ),
    );
  }
}

class _BrandHeader extends StatelessWidget {
  const _BrandHeader({required this.compact, required this.scheme});

  final bool compact;
  final ColorScheme scheme;

  @override
  Widget build(final BuildContext context) {
    final Widget mark = ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.asset(
        'assets/icons/app_icon.png',
        key: const ValueKey('side-menu-logo'),
        width: 34,
        height: 34,
        fit: BoxFit.cover,
      ),
    );
    if (compact) {
      return SizedBox(
        height: kToolbarHeight,
        child: Center(
          child: Tooltip(
            message: 'KAKNNEA Admin',
            child: mark,
          ),
        ),
      );
    }
    return Container(
      height: kToolbarHeight,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          mark,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'KAKNNEA Admin',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: scheme.onSurface),
                ),
                Text(
                  'Back Office',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
