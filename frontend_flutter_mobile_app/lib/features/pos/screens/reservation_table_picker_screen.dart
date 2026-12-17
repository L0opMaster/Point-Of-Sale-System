import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/widgets/grid_tile_skeleton.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/reservation_models.dart';
import '../models/table_models.dart';
import '../providers/reservation_provider.dart';
import '../providers/table_provider.dart';
import '../widgets/table_reservation_badge.dart';

/// Table picker for [CreateReservationScreen] — visually the same
/// grid-plus-section-filter picker as [TableSelectionScreen] (the cart's
/// table picker), but deliberately a separate widget rather than a reuse:
/// [TableSelectionScreen] blocks tapping any table whose *current*
/// `status` isn't AVAILABLE (it's about seating someone right now) and
/// writes straight into `tableSelectionProvider`/`cartProvider`. Neither
/// makes sense for booking a table for a *future* date/time — a table
/// that's OCCUPIED right now may be free again well before a 7pm
/// reservation, and a reservation form has no cart to write into. Every
/// table stays tappable here; the only per-table signal shown is today's
/// [TableReservationBadge], purely informational (staff still get the
/// authoritative conflict check from the backend on submit).
class ReservationTablePickerScreen extends ConsumerStatefulWidget {
  const ReservationTablePickerScreen({super.key});

  @override
  ConsumerState<ReservationTablePickerScreen> createState() =>
      _ReservationTablePickerScreenState();
}

class _ReservationTablePickerScreenState
    extends ConsumerState<ReservationTablePickerScreen> {
  String? _sectionFilter;

  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref.read(tableProvider.notifier).search(isActive: true, size: 1000),
    );
    Future.microtask(
      () => ref.read(reservationProvider.notifier).load(scope: 'today'),
    );
  }

  List<String> _sections(List<RestaurantTable> tables) {
    final set = <String>{};
    for (final table in tables) {
      final section = table.section?.trim();
      if (section != null && section.isNotEmpty) set.add(section);
    }
    final list = set.toList()..sort();
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(tableProvider);
    final reservations = ref.watch(reservationProvider).reservations;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.reservationTable)),
      body: SafeArea(
        child: state.when(
          data: (page) {
            final sections = _sections(page.content);
            final visible = _sectionFilter == null
                ? page.content
                : page.content
                      .where((t) => t.section == _sectionFilter)
                      .toList();

            return Column(
              children: [
                _buildSectionFilters(sections),
                const SizedBox(height: PosTheme.spacingSm),
                Expanded(
                  child: visible.isEmpty
                      ? Center(child: Text(l10n.tableSelectorEmpty))
                      : GridView.builder(
                          padding: const EdgeInsets.fromLTRB(
                            PosTheme.spacingLg,
                            PosTheme.spacingSm,
                            PosTheme.spacingLg,
                            PosTheme.spacingLg,
                          ),
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 160,
                                mainAxisSpacing: PosTheme.spacingSm,
                                crossAxisSpacing: PosTheme.spacingSm,
                                childAspectRatio: 0.95,
                              ),
                          itemCount: visible.length,
                          itemBuilder: (context, index) {
                            final table = visible[index];
                            return _PickableTableTile(
                              table: table,
                              reservation: findActiveReservationForTable(
                                reservations,
                                table.id,
                              ),
                              onTap: () => Navigator.of(context).pop(table),
                            );
                          },
                        ),
                ),
              ],
            );
          },
          loading: () => const GridTileSkeleton(),
          error: (e, st) => Center(
            child: Text(
              '${l10n.commonError}: $e',
              style: TextStyle(color: PosTheme.errorRed),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionFilters(List<String> sections) {
    final chips = <String?>[null, ...sections];
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        PosTheme.spacingLg,
        PosTheme.spacingMd,
        PosTheme.spacingLg,
        0,
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: chips.map((section) {
            final selected = _sectionFilter == section;
            return Padding(
              padding: const EdgeInsets.only(right: PosTheme.spacingSm),
              child: FilterChip(
                label: Text(
                  section ?? context.l10n.commonAll,
                  style: TextStyle(
                    fontSize: 12,
                    color: selected ? Colors.white : Colors.black,
                  ),
                ),
                selected: selected,
                onSelected: (_) => setState(() => _sectionFilter = section),
                selectedColor: PosTheme.primaryGreen,
                checkmarkColor: Colors.white,
                visualDensity: VisualDensity.compact,
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

/// A table tile always tappable regardless of live status — see class doc
/// on [ReservationTablePickerScreen] for why this can't reuse
/// `TableSelectionScreen`'s `_TableGridTile`.
class _PickableTableTile extends StatelessWidget {
  const _PickableTableTile({
    required this.table,
    required this.onTap,
    this.reservation,
  });

  final RestaurantTable table;
  final VoidCallback onTap;
  final Reservation? reservation;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: PosTheme.backgroundCardOf(context),
      borderRadius: BorderRadius.circular(PosTheme.radiusLarge),
      child: InkWell(
        borderRadius: BorderRadius.circular(PosTheme.radiusLarge),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(PosTheme.spacingMd),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(PosTheme.radiusLarge),
            border: Border.all(color: PosTheme.borderColorOf(context)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.table_restaurant_rounded,
                color: PosTheme.primaryGreen,
                size: 26,
              ),
              const SizedBox(height: PosTheme.spacingSm),
              Text(
                table.displayText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  color: PosTheme.textPrimaryOf(context),
                ),
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  Icon(
                    Icons.people_outline,
                    size: 12,
                    color: PosTheme.textHintOf(context),
                  ),
                  const SizedBox(width: 2),
                  Text(
                    '${table.capacity}',
                    style: TextStyle(
                      fontSize: 11,
                      color: PosTheme.textHintOf(context),
                    ),
                  ),
                ],
              ),
              if (reservation != null) ...[
                const SizedBox(height: 4),
                TableReservationBadge(reservation: reservation!, dense: true),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
