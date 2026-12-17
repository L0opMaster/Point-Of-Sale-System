import 'package:flutter/material.dart';
import '../../../core/widgets/current_store_line.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/dining_session_models.dart';
import '../models/table_models.dart';
import '../providers/cart_provider.dart';
import '../providers/held_ticket_provider.dart';
import '../providers/table_provider.dart';
import '../providers/table_selection_provider.dart';
import '../services/dining_session_service.dart';
import '../widgets/session_card.dart';

/// Phone table picker: a grid of tables with section filter chips. Tapping a
/// free table selects it for the cart; tapping an occupied table opens its
/// active session (resume an order, move table, send to kitchen...).
class TablePickerPage extends ConsumerStatefulWidget {
  const TablePickerPage({super.key});

  @override
  ConsumerState<TablePickerPage> createState() => _TablePickerPageState();
}

class _TablePickerPageState extends ConsumerState<TablePickerPage> {
  String? _section;

  @override
  void initState() {
    super.initState();
    // The table provider is a shared singleton, so a cached page could show
    // tables as AVAILABLE after another device occupied them.
    Future.microtask(
      () => ref.read(tableProvider.notifier).search(isActive: true, size: 1000),
    );
  }

  Future<void> _select(RestaurantTable? table) async {
    final cartState = ref.read(cartProvider);
    // A ticket resumed from a different table would be stranded in progress
    // if the table changes under it: put it back on hold first.
    if (cartState.heldTicketId != null && cartState.tableId != table?.id) {
      await ref.read(heldTicketProvider.notifier).cancelResume();
    }
    if (!mounted) return;
    if (table == null) {
      ref.read(tableSelectionProvider.notifier).select(null);
      ref.read(cartProvider.notifier).clearTable();
    } else {
      ref.read(tableSelectionProvider.notifier).select(table);
      ref.read(cartProvider.notifier).setTable(table.id);
    }
    Navigator.of(context).pop();
  }

  Future<void> _showActiveSession(RestaurantTable table) async {
    final l10n = context.l10n;
    DiningSession? session;
    try {
      session = await ref
          .read(diningSessionServiceProvider)
          .getActive(table.id);
    } catch (_) {
      session = null;
    }
    if (!mounted) return;
    if (session == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.tableSelectorInUse(table.displayText)),
          backgroundColor: PosTheme.errorBannerFill,
        ),
      );
      return;
    }
    await ref.read(heldTicketProvider.notifier).loadHeldTickets();
    if (!mounted) return;
    final tickets = ref.read(heldTicketProvider).tickets;
    final active = session;
    final pageNavigator = Navigator.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          MediaQuery.of(sheetContext).viewInsets.bottom + 16,
        ),
        child: SingleChildScrollView(
          child: SessionCard(
            session: active,
            tickets: tickets,
            onMoved: () {
              Navigator.of(sheetContext).pop();
              ref
                  .read(tableProvider.notifier)
                  .search(isActive: true, size: 1000);
            },
            onOrderResumed: () {
              Navigator.of(sheetContext).pop();
              pageNavigator.pop();
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final selected = ref.watch(tableSelectionProvider);
    final tablesState = ref.watch(tableProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.tableSelectorTitle)),
      body: Column(children: [const CurrentStoreLine(), Expanded(child: tablesState.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(e.toString())),
        data: (page) {
          final all = page.content.where((t) => t.isActive).toList();
          final sections = <String>{
            for (final t in all)
              if ((t.section ?? '').trim().isNotEmpty) t.section!.trim(),
          }.toList()..sort();
          final tables = _section == null
              ? all
              : all.where((t) => t.section?.trim() == _section).toList();
          return Column(
            children: [
              ListTile(
                leading: const Icon(Icons.not_interested),
                title: Text(l10n.tableSelectorNoTable),
                subtitle: Text(
                  selected == null
                      ? l10n.tableSelectorNoneSelected
                      : l10n.tableSelectorSelectedLabel(selected.displayText),
                ),
                onTap: () => _select(null),
              ),
              if (sections.isNotEmpty)
                SizedBox(
                  height: 48,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: [
                      for (final s in <String?>[null, ...sections])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(s ?? l10n.commonAll),
                            selected: _section == s,
                            onSelected: (_) => setState(() => _section = s),
                          ),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: tables.isEmpty
                    ? Center(child: Text(l10n.tableSelectorEmpty))
                    : GridView.builder(
                        padding: const EdgeInsets.all(12),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 140,
                              mainAxisSpacing: 10,
                              crossAxisSpacing: 10,
                              childAspectRatio: 1.05,
                            ),
                        itemCount: tables.length,
                        itemBuilder: (_, i) => _TableTile(
                          table: tables[i],
                          selected: selected?.id == tables[i].id,
                          onTap: () =>
                              tables[i].status.toUpperCase() == 'OCCUPIED'
                              ? _showActiveSession(tables[i])
                              : tables[i].status.toUpperCase() == 'AVAILABLE'
                              ? _select(tables[i])
                              : ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      l10n.tableSelectorInUse(
                                        tables[i].displayText,
                                      ),
                                    ),
                                    backgroundColor: PosTheme.errorBannerFill,
                                  ),
                                ),
                        ),
                      ),
              ),
            ],
          );
        },
      ))]),
    );
  }
}

class _TableTile extends StatelessWidget {
  const _TableTile({
    required this.table,
    required this.selected,
    required this.onTap,
  });

  final RestaurantTable table;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final status = table.status.toUpperCase();
    final color = selected
        ? PosTheme.primaryGreen
        : status == 'AVAILABLE'
        ? PosTheme.primaryGreen
        : status == 'OCCUPIED'
        ? PosTheme.errorRed
        : PosTheme.textHintOf(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
      child: Container(
        decoration: BoxDecoration(
          color: color.withValues(alpha: selected ? 0.15 : 0.06),
          border: Border.all(
            color: color.withValues(alpha: selected ? 1 : 0.4),
          ),
          borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        ),
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.table_restaurant, color: color, size: 28),
            const SizedBox(height: 4),
            Text(
              table.displayText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            if (status == 'OCCUPIED')
              Text(
                context.l10n.tableSelectorInUseBadge,
                style: TextStyle(
                  fontSize: 10,
                  color: color,
                  fontWeight: FontWeight.w800,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
