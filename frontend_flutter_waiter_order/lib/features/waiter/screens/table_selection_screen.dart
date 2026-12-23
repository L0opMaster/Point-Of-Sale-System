import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/waiter_theme.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/active_table_session.dart';
import '../models/waiter_table.dart';
import '../providers/categories_provider.dart';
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
class TableSelectionScreen extends ConsumerStatefulWidget {
  const TableSelectionScreen({super.key});

  @override
  ConsumerState<TableSelectionScreen> createState() =>
      _TableSelectionScreenState();
}

class _TableSelectionScreenState extends ConsumerState<TableSelectionScreen> {
  bool _tapping = false;

  Future<void> _handleTap(final WaiterTable table) async {
    if (_tapping) return;
    if (table.status.toUpperCase() == 'OUT_OF_ORDER') return;
    _tapping = true;
    try {
      if (table.status.toUpperCase() == 'OCCUPIED') {
        ActiveTableSession? session;
        try {
          session = await ref
              .read(diningSessionServiceProvider)
              .getActive(table.id);
        } catch (_) {
          session = null;
        }
        if (!mounted) return;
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
          if (proceed != true || !mounted) return;
        }
      }

      // Fresh cart + filters for this table — see WaiterCartNotifier's doc comment.
      ref.read(waiterCartProvider.notifier).clear();
      ref.read(searchQueryProvider.notifier).state = '';
      ref.read(selectedCategoryIdProvider.notifier).state = null;
      final prevTableId = ref.read(selectedTableIdProvider);
      ref.read(selectedTableIdProvider.notifier).state = table.id;
      if (prevTableId == table.id) {
        unawaited(ref.read(productsProvider.notifier).refresh());
      }
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (final _) => ProductSelectionScreen(table: table),
        ),
      );
    } finally {
      _tapping = false;
    }
  }

  @override
  Widget build(final BuildContext context) {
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
                  final isOutOfOrder =
                      table.status.toUpperCase() == 'OUT_OF_ORDER';
                  return _TableTile(
                    table: table,
                    onTap: isOutOfOrder ? null : () => _handleTap(table),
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
  final VoidCallback? onTap;

  @override
  Widget build(final BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final color = _statusColor(table.status);
    final disabled = onTap == null;
    return Opacity(
      opacity: disabled ? 0.55 : 1.0,
      child: Card(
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
      ),
    );
  }
}
