import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/waiter_theme.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/active_table_session.dart';
import '../models/waiter_table.dart';
import '../providers/products_provider.dart';
import '../providers/tables_provider.dart';
import '../providers/waiter_cart_provider.dart';
import '../services/dining_session_service.dart';
import 'product_selection_screen.dart';

/// Step 1 of the ordering flow: pick which table this order is for.
///
/// Every table is selectable, including an already-OCCUPIED one — a
/// waiter placing a second order for a table that already has one open is
/// exactly the "support multiple orders for the same table" case (each
/// submission becomes its own `Sale`, sharing the table's dining session —
/// see the backend's `WaiterOrderService`), so this screen doesn't filter
/// by status, just shows it as a badge.
class TableSelectionScreen extends ConsumerWidget {
  const TableSelectionScreen({super.key});

  /// For an OCCUPIED table, checks whether it actually has an active
  /// session with orders on it and, if so, warns the waiter before they
  /// start a new cart — "this table already has N order(s) on ticket
  /// TK-xxx, your order will join it" — since the backend attaches every
  /// new order to the table's existing session regardless (see
  /// `WaiterOrderService.getOrOpenActiveSession`), the waiter should know
  /// that up front rather than assume they're starting a fresh tab. Falls
  /// through to the normal flow (no dialog) if the lookup fails, the table
  /// turns out to have no active session, or the waiter confirms — only an
  /// explicit Cancel stops the table from being selected.
  Future<void> _handleTap(
    final BuildContext context,
    final WidgetRef ref,
    final WaiterTable table,
  ) async {
    if (table.status.toUpperCase() == 'OCCUPIED') {
      ActiveTableSession? session;
      try {
        session = await ref
            .read(diningSessionServiceProvider)
            .getActive(table.id);
      } catch (_) {
        session = null;
      }
      if (!context.mounted) return;
      if (session != null && session.orderCount > 0) {
        final l10n = AppLocalizations.of(context);
        final total = formatAmount(session.grandTotal, session.currency);
        final proceed = await showDialog<bool>(
          context: context,
          builder: (final dialogContext) => AlertDialog(
            title: Text(l10n.tableActiveSessionTitle),
            content: Text(
              l10n.tableActiveSessionMessage(
                table.label,
                session!.orderCount,
                session.ticketNumber ?? '#${session.id}',
                total,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(l10n.commonCancel),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(l10n.tableActiveSessionContinue),
              ),
            ],
          ),
        );
        if (proceed != true || !context.mounted) return;
      }
    }

    // Fresh cart for this attempt at ordering for this table — see
    // WaiterCartNotifier's doc comment.
    ref.read(waiterCartProvider.notifier).clear();
    ref.read(selectedTableIdProvider.notifier).state = table.id;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (final _) => ProductSelectionScreen(table: table),
      ),
    );
  }

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final tablesState = ref.watch(tablesProvider);
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.tableSelectionTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: l10n.commonRetry,
            onPressed: () => ref.read(tablesProvider.notifier).load(),
          ),
        ],
      ),
      body: tablesState.when(
        data: (final tables) => tables.isEmpty
            ? Center(child: Text(l10n.tableSelectionEmpty))
            : GridView.builder(
                padding: const EdgeInsets.all(WaiterTheme.spacingLg),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: WaiterTheme.spacingMd,
                  crossAxisSpacing: WaiterTheme.spacingMd,
                  // Was 1.1 — too short once a table's name wraps to 2
                  // lines ("QR Test Table"), overflowing the tile. Taller
                  // cells give icon + a 2-line name + status room to fit.
                  childAspectRatio: 0.85,
                ),
                itemCount: tables.length,
                itemBuilder: (final context, final index) {
                  final table = tables[index];
                  return _TableTile(
                    table: table,
                    onTap: () => _handleTap(context, ref, table),
                  );
                },
              ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (final error, final _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$error'),
              const SizedBox(height: WaiterTheme.spacingSm),
              OutlinedButton(
                onPressed: () => ref.read(tablesProvider.notifier).load(),
                child: Text(l10n.commonRetry),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _statusLabel(final AppLocalizations l10n, final String status) {
  switch (status) {
    case 'AVAILABLE':
      return l10n.tableStatusAvailable;
    case 'OCCUPIED':
      return l10n.tableStatusOccupied;
    case 'RESERVED':
      return l10n.tableStatusReserved;
    default:
      return l10n.tableStatusOutOfOrder;
  }
}

Color _statusColor(final String status) {
  switch (status) {
    case 'AVAILABLE':
      return WaiterTheme.successGreen;
    case 'OCCUPIED':
      return WaiterTheme.warningAmber;
    case 'RESERVED':
      return WaiterTheme.accentBlue;
    default:
      return WaiterTheme.textHint;
  }
}

class _TableTile extends StatelessWidget {
  const _TableTile({required this.table, required this.onTap});

  final WaiterTable table;
  final VoidCallback onTap;

  @override
  Widget build(final BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final color = _statusColor(table.status);
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(WaiterTheme.radiusMedium),
        child: Padding(
          padding: const EdgeInsets.all(WaiterTheme.spacingSm),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.table_bar, color: color, size: 28),
              const SizedBox(height: WaiterTheme.spacingSm),
              Text(
                table.label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: WaiterTheme.spacingXs),
              Text(
                _statusLabel(l10n, table.status),
                style: TextStyle(
                  fontSize: WaiterTheme.fontSizeXs,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
