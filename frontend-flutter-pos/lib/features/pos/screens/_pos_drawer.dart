import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/config/app_version.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/company_provider.dart';
import '../../../core/providers/connectivity_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/navigation/register_navigation.dart';
import '../../../core/providers/device_register_provider.dart';
import '../../../core/services/printing/brand_print_logo.dart';
import '../../../core/providers/store_context_provider.dart';
import 'drawer_permissions.dart';
import 'drawer_registry.dart';
import '../../../core/utils/l10n_extensions.dart';
import 'drawer_shell.dart';
import '../../../core/widgets/dialog_header.dart';

/// The drawer header's round badge: the company logo from Settings → Company
/// Profile when one is set (a `data:` URI, an absolute URL, or a server-relative
/// path like `/media/logo.png`), otherwise — or if it fails to load — the
/// default register icon.
class _CompanyLogoAvatar extends StatelessWidget {
  const _CompanyLogoAvatar({required this.logoUrl});

  final String? logoUrl;

  @override
  Widget build(BuildContext context) {
    final iconFallback = Icon(
      Icons.point_of_sale,
      color: PosTheme.primaryGreen,
      size: 28,
    );
    final fallback = Image.asset(
      BrandPrintLogo.colorAsset,
      width: 44,
      height: 44,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => iconFallback,
    );
    final image = _image(fallback);
    return CircleAvatar(
      radius: 22,
      backgroundColor: Colors.white,
      child: ClipOval(child: image ?? fallback),
    );
  }

  Widget? _image(Widget fallback) {
    final raw = logoUrl?.trim();
    if (raw == null || raw.isEmpty) return null;
    Widget error(BuildContext _, Object __, StackTrace? ___) => fallback;
    const size = 44.0;
    if (raw.startsWith('data:')) {
      final comma = raw.indexOf(',');
      if (comma == -1) return null;
      try {
        return Image.memory(base64Decode(raw.substring(comma + 1)),
            width: size, height: size, fit: BoxFit.cover, errorBuilder: error);
      } catch (_) {
        return null;
      }
    }
    final url = raw.startsWith('/') ? '${AppConfig.baseUrl}$raw' : raw;
    return Image.network(url,
        width: size, height: size, fit: BoxFit.cover, errorBuilder: error);
  }
}

/// POS navigation drawer. It is opened from the POS app bar or, on every other
/// page, from [DrawerShell]'s menu icon or an edge swipe. Picking an entry
/// shows that page and closes the drawer; group headers only expand.
///
/// The menu itself is data ([DrawerRegistry]): four fixed sections, rendered with progressive disclosure - an entry the user may not open
/// is left out (and a group or section left empty with it), a group left with a single entry shows as that entry, and the group of the page
/// on screen opens by itself.
class PosDrawer extends ConsumerWidget {
  const PosDrawer({super.key});

  /// Show [route] and close the drawer. Inside [DrawerShell] the shell swaps
  /// its page and closes its own drawer. On the POS screen its drawer is closed
  /// and the shell is pushed on top. The Register is popped back to (or opened
  /// over a manager's Dashboard, see [RegisterNavigation]).
  static void _go(BuildContext context, WidgetRef ref, String route) {
    final navigator = Navigator.of(context);
    final shell = DrawerShellScope.maybeOf(context);
    if (route == 'pos') {
      // Selling always works in one store.
      ref.read(storeContextProvider.notifier).leaveAllStores();
    }
    if (shell == null) {
      Scaffold.of(context).closeDrawer();
      if (route != 'pos') navigator.pushNamed('/$route');
    } else if (route == 'pos') {
      final register = RegisterNavigation.backToRegister(navigator);
      // Back on the POS screen (its drawer is already closed).
      if (register?.willHandlePopInternally ?? false) navigator.pop();
    } else {
      shell.show('/$route');
    }
  }

  /// [item] as the user may see it: nothing when they may open none of its entries; a group left with one entry becomes that entry.
  static Widget? _visible(DrawerItem item, bool Function(String route) shows, String current) {
    switch (item) {
      case DrawerEntry():
        return shows(item.route) ? _NavTile(item, key: ValueKey('drawer-entry-${item.route}')) : null;
      case DrawerGroup():
        final entries = item.entries.where((e) => shows(e.route)).toList();
        if (entries.isEmpty) return null;
        return KeyedSubtree(
          key: ValueKey('drawer-group-${item.id}'),
          child: entries.length == 1
              ? _NavTile(entries.single, key: ValueKey('drawer-entry-${entries.single.route}'))
              : _GroupTile(item, entries, active: entries.any((e) => '/${e.route}' == current)),
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Every entry is shown by permission only (see DrawerPermissions): staff never see a tile that would 403, and no role
    // name is looked at.
    final user = ref.watch(currentUserProvider);
    final storeFeatures = ref.watch(activeStoreFeaturesProvider);
    final showDeviceControls = ref.watch(deviceControlPolicyProvider.select((p) => p.showPosDeviceControls));
    bool shows(String route) =>
        DrawerPermissions.canOpen(user, route, showPosDeviceControls: showDeviceControls) &&
        storeFeatures.allowsRoute(route);
    final current = DrawerShellScope.maybeOf(context)?.route ?? RegisterNavigation.registerRoute;

    final sections = <Widget>[];
    for (final section in DrawerRegistry.sections) {
      final items = <Widget>[
        for (final item in section.items)
          if (_visible(item, shows, current) case final Widget tile) tile,
      ];
      if (items.isEmpty) continue;
      sections
        ..add(_SectionHeader(section, key: ValueKey('drawer-section-${section.id}')))
        ..addAll(items);
    }
    final divider = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Divider(color: PosTheme.dividerColorOf(context)),
    );

    return _DrawerActions(
      go: (context, route) => _go(context, ref, route),
      child: PageStorage(
        bucket: drawerStorageBucket,
        child: Drawer(
          child: Column(
            children: [
              const _Header(),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    ...sections,
                    divider,
                    if (shows(DrawerRegistry.myAccount.route))
                      _NavTile(DrawerRegistry.myAccount, key: ValueKey('drawer-entry-${DrawerRegistry.myAccount.route}')),
                    ListTile(
                      key: const ValueKey('drawer-refresh-permissions'),
                      leading: const Icon(Icons.refresh),
                      title: Text(context.l10n.commonRetry),
                      onTap: () async {
                        await ref.read(permissionSyncProvider).refreshNow(force: true);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Permissions and modules refreshed.')),
                          );
                        }
                      },
                    ),
                    const _LogoutTile(),
                  ],
                ),
              ),
              const PosDrawerFooter(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Hands the drawer's navigation down to its tiles (they are plain widgets, the drawer holds the [WidgetRef]).
class _DrawerActions extends InheritedWidget {
  const _DrawerActions({required this.go, required super.child});

  final void Function(BuildContext context, String route) go;

  static void goFrom(BuildContext context, String route) =>
      context.getInheritedWidgetOfExactType<_DrawerActions>()!.go(context, route);

  @override
  bool updateShouldNotify(_DrawerActions oldWidget) => false;
}

/// A section's fixed header (Operations, Inventory & Catalog, ...): a label, never collapsible.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.section, {super.key});

  final DrawerSection section;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        section.label(context.l10n).toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: PosTheme.textHintOf(context),
        ),
      ),
    );
  }
}

// ───────────────── Header / footer ─────────────────

class _Header extends ConsumerWidget {
  const _Header();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 48, 16, 20),
      // Solid color, not a LinearGradient: on some client Windows GPUs/drivers
      // the gradient painted nothing, leaving a white header with invisible
      // white text.
      color: PosTheme.primaryGreen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: const BoxDecoration(
              color: Colors.white24,
              shape: BoxShape.circle,
            ),
            child: _CompanyLogoAvatar(
              logoUrl: ref.watch(companyProfileProvider).valueOrNull?['logoUrl']
                  as String?,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            // Live business name from Settings → Company Profile — see
            // core/providers/company_provider.dart. Falls back to the generic
            // app name while loading/offline/unset.
            watchCompanyName(ref,
                fallback: '${context.l10n.appName} ${context.l10n.navPos}'),
            overflow: TextOverflow.ellipsis,
            maxLines: 1,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  color: Colors.greenAccent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                context.l10n.posDrawerOnlineStatus,
                style: TextStyle(
                  color: Colors.white.withOpacity(0.85),
                  fontSize: 15,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The drawer footer: the store and register THIS device is assigned to (from the backend, via the register it is
/// bound to) and the real app version. Nothing is guessed: while the device context is loading or unknown it shows
/// a dash, and an unassigned device says so.
class PosDrawerFooter extends ConsumerWidget {
  const PosDrawerFooter({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hint = PosTheme.textHintOf(context);
    final device = ref.watch(deviceRegisterProvider).valueOrNull;
    final String place;
    if (device == null) {
      place = '—';
    } else if (device.deviceBound) {
      final store = device.storeName?.trim() ?? '';
      final register = device.registerLabel ?? '';
      place = [if (store.isNotEmpty) store, if (register.isNotEmpty) register].join(' · ');
    } else {
      place = context.l10n.registerDeviceNotAssigned;
    }
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: PosTheme.dividerColorOf(context)),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.store_outlined, size: 18, color: hint),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              place,
              key: const ValueKey('drawer-footer-place'),
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, color: hint),
            ),
          ),
          Text('v$kAppVersionName', key: const ValueKey('drawer-footer-version'), style: TextStyle(fontSize: 13, color: hint)),
        ],
      ),
    );
  }
}

// ───────────────── Tiles ─────────────────

/// The entry for the page being shown. Outside [DrawerShell] that is the POS
/// screen, i.e. Register.
bool _isCurrent(BuildContext context, String route) =>
    (DrawerShellScope.maybeOf(context)?.route ?? RegisterNavigation.registerRoute) == '/$route';

/// Active-entry highlight: the brand green at 80% opacity, with white content.
Color _activeFill() => PosTheme.primaryGreen.withValues(alpha: 0.8);

/// Top-level entry.
class _NavTile extends StatelessWidget {
  const _NavTile(this.entry, {super.key});

  final DrawerEntry entry;

  @override
  Widget build(BuildContext context) {
    final selected = _isCurrent(context, entry.route);
    final color = selected ? Colors.white : PosTheme.textPrimaryOf(context);
    return ListTile(
      leading: Icon(entry.icon, color: color, size: 24),
      title: Text(
        entry.label(context.l10n),
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w500,
          color: color,
        ),
      ),
      trailing: Icon(
        Icons.chevron_right,
        size: 20,
        color: selected ? Colors.white : PosTheme.textHintOf(context),
      ),
      selected: selected,
      selectedTileColor: _activeFill(),
      onTap: () => _DrawerActions.goFrom(context, entry.route),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      horizontalTitleGap: 12,
      dense: true,
    );
  }
}

/// Entry inside a [_GroupTile].
class _SubTile extends StatelessWidget {
  const _SubTile(this.entry);

  final DrawerEntry entry;

  @override
  Widget build(BuildContext context) {
    final selected = _isCurrent(context, entry.route);
    final hint = selected ? Colors.white : PosTheme.textHintOf(context);
    return ListTile(
      leading: Icon(entry.icon, size: 21, color: hint),
      title: Text(
        entry.label(context.l10n),
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w400,
          color: selected ? Colors.white : PosTheme.textPrimaryOf(context),
        ),
      ),
      trailing: Icon(Icons.chevron_right, size: 18, color: hint),
      selected: selected,
      selectedTileColor: _activeFill(),
      onTap: () => _DrawerActions.goFrom(context, entry.route),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      contentPadding: const EdgeInsets.only(left: 20, right: 16),
      horizontalTitleGap: 10,
      dense: true,
    );
  }
}

/// Collapsible group showing [entries] (the ones the user may open). Expanded
/// state is kept by [drawerStorageBucket], so it survives the drawer being
/// rebuilt on another page. The group of the page on screen ([active]) opens
/// by itself: it keeps its open/closed state under its own storage key, so
/// collapsing it by hand still sticks.
class _GroupTile extends StatelessWidget {
  const _GroupTile(this.group, this.entries, {required this.active});

  final DrawerGroup group;
  final List<DrawerEntry> entries;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      key: PageStorageKey<String>('${group.id}-expansion-menu${active ? '-active' : ''}'),
      initiallyExpanded: active,
      leading: Icon(
        group.icon,
        color: PosTheme.textPrimaryOf(context),
        size: 24,
      ),
      title: Text(
        group.label(context.l10n),
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w500,
          color: PosTheme.textPrimaryOf(context),
        ),
      ),
      iconColor: PosTheme.primaryGreen,
      collapsedIconColor: PosTheme.textHintOf(context),
      tilePadding: const EdgeInsets.symmetric(horizontal: 16),
      childrenPadding: const EdgeInsets.only(left: 20, right: 4, bottom: 8),
      // Removes the default borders.
      shape: const Border(),
      collapsedShape: const Border(),
      children: [for (final e in entries) _SubTile(e)],
    );
  }
}

class _LogoutTile extends ConsumerWidget {
  const _LogoutTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      leading: const Icon(
        Icons.logout_rounded,
        color: PosTheme.errorRed,
        size: 24,
      ),
      title: Text(
        context.l10n.authLogout,
        style: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w500,
          color: PosTheme.errorRed,
        ),
      ),
      trailing: Icon(
        Icons.chevron_right,
        size: 20,
        color: PosTheme.textHintOf(context),
      ),
      onTap: () async {
        final authNotifier = ref.read(authProvider.notifier);
        final navigator = Navigator.of(context);
        final conn = ref.read(connectivityStatusProvider);
        final unsyncedCount = conn.pendingCount + conn.conflictCount;

        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => HeaderedAlertDialog(
            title: Text(context.l10n.authLogout),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.l10n.posDrawerLogoutConfirm),
                if (unsyncedCount > 0) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.orange.shade50,
                      border: Border.all(color: Colors.orange.shade300),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '$unsyncedCount offline sale(s) have not uploaded yet. They will remain safely in local SQLite on this terminal until an online login syncs them.',
                      style: TextStyle(color: Colors.orange.shade900, fontSize: 13),
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(context.l10n.commonCancel),
              ),
              ElevatedButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: PosTheme.errorRed,
                  foregroundColor: Colors.white,
                ),
                child: Text(context.l10n.authLogout),
              ),
            ],
          ),
        );
        if (confirmed != true) return;

        await authNotifier.logout();
        if (!navigator.mounted) return;
        navigator.pushNamedAndRemoveUntil('/login', (route) => false);
      },
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      horizontalTitleGap: 12,
      dense: true,
    );
  }
}
