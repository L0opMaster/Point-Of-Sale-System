import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/config/waiter_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/widgets/language_switch.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../providers/catalog_refresh_provider.dart';
import '../providers/kitchen_status_events_provider.dart';
import 'account_settings_screen.dart';
import 'order_ticket_list_screen.dart';
import 'table_selection_screen.dart';

/// Main screen for the Waiter Order app — quick access to the four core
/// waiter actions. Each tile navigates to a real screen (no placeholders):
/// "Create New Order" and "Tables" both start from the table grid (picking
/// a table either to start a fresh order or just to check its status is
/// the same first step); "Order Tickets" and "Orders by Status" both open
/// the same ticket-list screen (`OrderTicketListScreen`), the latter
/// simply landing with a status filter already in view — one screen, one
/// backend-truth source (see that screen's doc comment), not two
/// competing implementations of "list my orders."
class WaiterHomeScreen extends ConsumerWidget {
  const WaiterHomeScreen({super.key});

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final l10n = AppLocalizations.of(context);
    // Zero-execution gate: when SUPER_ADMIN disables DINING_WAITER, do not open WebSockets or fetch orders.
    if (!(user?.hasModule(ModuleKeys.diningWaiter) ?? true)) {
      return Scaffold(
        appBar: AppBar(
          title: Text(l10n.homeTitle),
          actions: [
            IconButton(
              icon: const Icon(Icons.logout),
              tooltip: l10n.homeLogout,
              onPressed: () => ref.read(authProvider.notifier).logout(),
            ),
          ],
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.extension_off_outlined, size: 56),
                const SizedBox(height: 16),
                Text(
                  l10n.waiterModuleDisabledTitle,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.waiterModuleDisabledBody,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: () => ref.read(authProvider.notifier).refreshMe(),
                  icon: const Icon(Icons.refresh),
                  label: Text(l10n.waiterRefreshStatus),
                ),
              ],
            ),
          ),
        ),
      );
    }
    // Waiter needs /ws/qr-orders whenever DINING_WAITER is enabled, even when
    // KDS (KITCHEN_DISPLAY) is off — otherwise ORDER_ACCEPTED, ORDER_REJECTED,
    // HELD_TICKETS_UPDATED, and CATALOG_UPDATED never reach this screen.
    ref.watch(kitchenStatusEventsProvider);
    ref.watch(catalogRefreshProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.homeTitle),
        actions: [
          const LanguageSwitch(),
          if (user != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Center(child: Text(user.fullName)),
            ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: l10n.homeAccountSettings,
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const AccountSettingsScreen(),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: l10n.homeLogout,
            onPressed: () => ref.read(authProvider.notifier).logout(),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (final context, final constraints) {
            final tiles = [
              _HomeTile(
                icon: Icons.add_circle_outline,
                label: l10n.homeCreateNewOrder,
                subtitle: l10n.homeCreateNewOrderSubtitle,
                color: WaiterTheme.primaryGreen,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (final _) => const TableSelectionScreen(),
                  ),
                ),
              ),
              _HomeTile(
                icon: Icons.table_bar,
                label: l10n.homeTables,
                subtitle: l10n.homeTablesSubtitle,
                color: WaiterTheme.accentBlue,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (final _) => const TableSelectionScreen(),
                  ),
                ),
              ),
              _HomeTile(
                icon: Icons.receipt_long,
                label: l10n.homeOrderTickets,
                subtitle: l10n.homeOrderTicketsSubtitle,
                color: WaiterTheme.statusCooking,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (final _) => const OrderTicketListScreen(),
                  ),
                ),
              ),
              _HomeTile(
                icon: Icons.filter_list,
                label: l10n.homeOrdersByStatus,
                subtitle: l10n.homeOrdersByStatusSubtitle,
                color: WaiterTheme.statusFinished,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (final _) =>
                        const OrderTicketListScreen(openStatusFilter: true),
                  ),
                ),
              ),
            ];

            // Phone: 2 columns. Tablet-width (>= 600) and wider: more
            // columns so tiles don't stretch awkwardly on a large screen.
            final width = constraints.maxWidth;
            final crossAxisCount = width >= 900
                ? 4
                : width >= 600
                ? 3
                : 2;

            return Center(
              child: ConstrainedBox(
                // Caps tile width on very wide tablets/landscape so cards
                // stay a sensible touch-target size instead of stretching
                // edge-to-edge.
                constraints: const BoxConstraints(maxWidth: 1000),
                child: Padding(
                  padding: const EdgeInsets.all(WaiterTheme.spacingLg),
                  child: GridView.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      mainAxisSpacing: WaiterTheme.spacingLg,
                      crossAxisSpacing: WaiterTheme.spacingLg,
                      // A fixed height (rather than childAspectRatio, which
                      // ties row height to column width) is what actually
                      // fixes the overflow: on a narrow phone column the
                      // subtitle wraps to 2 lines, and an aspect-ratio-based
                      // height was too short to fit that — a flat height
                      // has room regardless of how many columns fit.
                      mainAxisExtent: 220,
                    ),
                    itemCount: tiles.length,
                    itemBuilder: (final context, final index) => tiles[index],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _HomeTile extends StatelessWidget {
  const _HomeTile({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(final BuildContext context) {
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(WaiterTheme.radiusMedium),
        child: Padding(
          padding: const EdgeInsets.all(WaiterTheme.spacingLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(WaiterTheme.spacingMd),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(WaiterTheme.radiusMedium),
                ),
                child: Icon(icon, color: color, size: 28),
              ),
              const SizedBox(height: WaiterTheme.spacingMd),
              Text(
                label,
                style: TextStyle(
                  fontSize: WaiterTheme.fontSizeLg,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: WaiterTheme.spacingXs),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: WaiterTheme.fontSizeSm,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
