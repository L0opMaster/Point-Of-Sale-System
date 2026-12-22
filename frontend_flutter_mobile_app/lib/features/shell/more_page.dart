import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/config/pos_theme.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/providers/company_provider.dart';
import '../../core/providers/connectivity_provider.dart';
import '../../core/providers/language_provider.dart';
import '../../core/providers/me_provider.dart';
import '../../core/providers/store_context_provider.dart';
import '../../core/providers/theme_provider.dart';
import '../../core/services/terminal_id_service.dart';
import '../../core/utils/l10n_extensions.dart';
import '../../core/widgets/store_switcher.dart';
import '../auth/widgets/server_address_sheet.dart';
import '../pos/screens/drawer_permissions.dart';
import '../pos/screens/offline_sync_screen.dart';
import '../pos/screens/printer_settings_page.dart';
import '../pos/screens/audit_log_screen.dart';
import '../pos/widgets/change_password_dialog.dart';
import '../pos/widgets/change_username_dialog.dart';
import 'company_logo_avatar.dart';
import 'more_registry.dart';

/// The route of the page last opened from More: its group opens by itself when the page is built again (the phone's version of the POS
/// drawer opening the group of the page on screen).
final StateProvider<String?> moreLastRouteProvider = StateProvider<String?>((ref) {
  ref.watch(currentUserProvider.select((u) => u?.id)); // a new session starts with every group closed
  return null;
});

/// "More" tab: the account header, language, server address, every
/// management area ([MoreRegistry]: four sections, grouped), and logout.
///
/// Like the desktop drawer, every entry is shown by permission (see DrawerPermissions) with progressive disclosure: an entry the
/// user may not open is left out (and a group or section left empty with it), and a group left with one entry shows as that
/// entry. The backend still checks every request, and a refused request shows its error on the screen.
class MorePage extends ConsumerWidget {
  const MorePage({super.key});

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final conn = ref.read(connectivityStatusProvider);
    final unsyncedTotal = conn.pendingCount + conn.conflictCount;
    final message = unsyncedTotal > 0
        ? '${l10n.mobileLogoutConfirm}\n\n${l10n.offlineLogoutUnsyncedWarning(unsyncedTotal, conn.pendingCount, conn.conflictCount)}'
        : l10n.mobileLogoutConfirm;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.authLogout),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.authLogout),
          ),
        ],
      ),
    );
    if (ok == true) await ref.read(authProvider.notifier).logout();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final user = ref.watch(authProvider).valueOrNull;
    final lang = ref.watch(appLanguageProvider);
    final profile = ref.watch(companyProfileProvider).valueOrNull;
    final company = watchCompanyName(ref, fallback: l10n.appName);
    final roles = user?.roles ?? const <String>[];
    final storeFeatures = ref.watch(selectedStoreFeaturesProvider);
    final showDeviceControls = ref.watch(deviceControlPolicyProvider.select((p) => p.showPosDeviceControls));
    bool shows(String route) =>
        DrawerPermissions.canOpen(user, route, showPosDeviceControls: showDeviceControls) &&
        storeFeatures.allowsRoute(route);

    final lastRoute = ref.watch(moreLastRouteProvider);

    void open(MoreEntry e) {
      ref.read(moreLastRouteProvider.notifier).state = e.route;
      Navigator.of(context).push(MaterialPageRoute<void>(builder: e.page));
    }

    Widget sub(String title, Widget page) => ListTile(
      contentPadding: const EdgeInsets.only(left: 72, right: 16),
      title: Text(title),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page)),
    );

    Widget entryTile(MoreEntry e, {bool nested = false}) => ListTile(
      key: ValueKey('more-entry-${e.route}'),
      contentPadding: nested ? const EdgeInsets.only(left: 72, right: 16) : null,
      leading: nested ? null : Icon(e.icon),
      title: Text(e.label(l10n)),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => open(e),
    );

    // [item] as this user may see it: nothing when they may open none of its entries; a group left with one entry is that entry.
    Widget? visible(MoreItem item) {
      switch (item) {
        case MoreEntry():
          return shows(item.route) ? entryTile(item) : null;
        case MoreGroup():
          final entries = item.entries.where((e) => shows(e.route)).toList();
          if (entries.isEmpty) return null;
          return KeyedSubtree(
            key: ValueKey('more-group-${item.id}'),
            child: entries.length == 1
                ? entryTile(entries.single)
                : ExpansionTile(
                    leading: Icon(item.icon),
                    title: Text(item.label(l10n)),
                    initiallyExpanded: entries.any((e) => e.route == lastRoute),
                    children: [for (final e in entries) entryTile(e, nested: true)],
                  ),
          );
      }
    }

    final sections = <Widget>[];
    for (final section in MoreRegistry.sections) {
      final items = <Widget>[
        for (final item in section.items)
          if (visible(item) case final Widget tile) tile,
      ];
      if (items.isEmpty) continue;
      sections
        ..add(Padding(
          key: ValueKey('more-section-${section.id}'),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            section.label(l10n).toUpperCase(),
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: PosTheme.textHintOf(context)),
          ),
        ))
        ..addAll(items);
    }

    return Scaffold(
      appBar: AppBar(title: Text(l10n.mobileNavMore), actions: const [StoreSwitcher(), SizedBox(width: 8)]),
      body: ListView(
        children: [
          ListTile(
            contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            leading: CompanyLogoAvatar(
              logoUrl: profile?['logoUrl'] as String?,
              radius: 26,
            ),
            title: Text(company, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              [
                user?.fullName ?? '',
                if (roles.isNotEmpty) roles.join(', '),
              ].where((t) => t.isNotEmpty).join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          // StoreSwitcher already lives in the AppBar above — avoid rendering a duplicate.
          const Divider(),
          ListTile(
            leading: const Icon(Icons.language),
            title: Text(l10n.settingsLanguage),
            trailing: SegmentedButton<AppLanguage>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: AppLanguage.en, label: Text('EN')),
                ButtonSegment(value: AppLanguage.km, label: Text('ខ្មែរ')),
              ],
              selected: {lang},
              onSelectionChanged: (s) =>
                  ref.read(appLanguageProvider.notifier).setLanguage(s.first),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.dns_outlined),
            title: Text(l10n.mobileServerAddress),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showServerAddressSheet(context),
          ),
          const Divider(),
          // Every entry is shown by permission only (see DrawerPermissions): staff never see a tile that would 403, and no
          // role name is looked at. A section or menu with no usable entry is hidden.
          ...sections,
          const Divider(),
          // Every signed-in user: their own account and password, appearance, and this device's printer. Company, store,
          // limits, roles and modules stay behind SETTINGS_MANAGE in the Settings menu above.
          if (shows('my-account'))
            ExpansionTile(
              key: const ValueKey('my-account-device'),
              leading: const Icon(Icons.manage_accounts_outlined),
              title: Text(l10n.myAccountDeviceTitle),
              children: [
                sub(l10n.mobilePrinterTitle, const PrinterSettingsPage()),
                if (!kIsWeb) sub(l10n.offlineSyncTitle, const OfflineSyncScreen()),
                FutureBuilder<String>(
                  future: TerminalIdService.getOrCreate(),
                  builder: (context, snapshot) {
                    final tid = snapshot.data ?? '…';
                    return ListTile(
                      contentPadding: const EdgeInsets.only(left: 72, right: 16),
                      title: Text(l10n.moreDeviceId),
                      subtitle: Text(
                        tid,
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                      ),
                      trailing: IconButton(
                        tooltip: l10n.moreCopyDeviceId,
                        icon: const Icon(Icons.copy, size: 18),
                        onPressed: snapshot.hasData
                            ? () {
                                Clipboard.setData(ClipboardData(text: tid));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(l10n.moreDeviceIdCopied)),
                                );
                              }
                            : null,
                      ),
                    );
                  },
                ),
                ListTile(
                  contentPadding: const EdgeInsets.only(left: 72, right: 16),
                  title: Text(l10n.moreChangeUsername),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showChangeUsernameDialog(context, ref),
                ),
                ListTile(
                  contentPadding: const EdgeInsets.only(left: 72, right: 16),
                  title: Text(l10n.myAccountChangePasswordButton),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showChangePasswordDialog(context, ref),
                ),
                if ((ref.watch(currentUserProvider)?.hasModule(ModuleKeys.auditLogs) ?? false) &&
                    PermissionNames.holds(ref.watch(currentUserProvider)?.permissions ?? const [], 'AUDIT_LOGS_VIEW'))
                  ListTile(
                    contentPadding: const EdgeInsets.only(left: 72, right: 16),
                    title: Text(l10n.moreActivityAuditLog),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const AuditLogScreen()),
                    ),
                  ),
                SwitchListTile(
                  contentPadding: const EdgeInsets.only(left: 72, right: 16),
                  title: Text(l10n.settingsDarkMode),
                  value: ref.watch(themeModeProvider).value == ThemeMode.dark,
                  onChanged: (_) => ref.read(themeModeProvider.notifier).toggle(),
                ),
              ],
            ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout, color: Colors.red),
            title: Text(
              l10n.authLogout,
              style: const TextStyle(color: Colors.red),
            ),
            onTap: () => _confirmLogout(context, ref),
          ),
        ],
      ),
    );
  }
}
