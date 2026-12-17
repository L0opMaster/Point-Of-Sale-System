import 'package:flutter/material.dart';
import '../../inventory/widgets/current_store_line.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/widgets/admin_list_skeleton.dart';
import '../../../core/widgets/pos_filter_chip.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/utils/dining_access.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/reservation_models.dart';
import '../providers/reservation_provider.dart';
import '../widgets/reservation_status_badge.dart';
import 'create_reservation_screen.dart';
import 'reservation_detail_screen.dart';

/// "Reservations" screen — staff enter these after a phone call and manage
/// them here. Reached from the drawer, mirrors [OpenTicketPage]'s
/// structure/visuals (see open_ticket_page.dart's `_TicketCard`).
class ReservationListScreen extends ConsumerStatefulWidget {
  const ReservationListScreen({super.key});

  @override
  ConsumerState<ReservationListScreen> createState() =>
      _ReservationListScreenState();
}

enum _ScopeFilter { today, upcoming, all }

class _ReservationListScreenState extends ConsumerState<ReservationListScreen> {
  _ScopeFilter _scope = _ScopeFilter.today;
  ReservationStatus? _statusFilter;
  final TextEditingController _searchCtl = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future.microtask(_reload);
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  Future<void> _reload() {
    return ref.read(reservationProvider.notifier).load(
          scope: _scope == _ScopeFilter.all ? null : _scope.name,
          status: _statusFilter?.apiValue,
          search:
              _searchCtl.text.trim().isEmpty ? null : _searchCtl.text.trim(),
        );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(reservationProvider);
    final l10n = context.l10n;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.reservationsTitle),
        actions: [
          if (DiningAccess.canCreateReservation(ref.watch(currentUserProvider)))
          IconButton(
            key: const ValueKey('reservation-new-button'),
            icon: const Icon(Icons.add),
            tooltip: l10n.reservationNew,
            onPressed: () async {
              final created = await Navigator.of(context).push<bool>(
                MaterialPageRoute(
                    builder: (_) => const CreateReservationScreen()),
              );
              if (created == true) await _reload();
            },
          ),
        ],
      ),
      body: Column(children: [const CurrentStoreLine(), Expanded(child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(PosTheme.spacingMd),
            child: TextField(
              controller: _searchCtl,
              decoration: InputDecoration(
                hintText: l10n.reservationSearchHint,
                prefixIcon: const Icon(Icons.search),
                isDense: true,
              ),
              onSubmitted: (_) => _reload(),
            ),
          ),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding:
                  const EdgeInsets.symmetric(horizontal: PosTheme.spacingMd),
              children: [
                _scopeChip(_ScopeFilter.today, l10n.reservationFilterToday),
                _scopeChip(
                    _ScopeFilter.upcoming, l10n.reservationFilterUpcoming),
                _scopeChip(_ScopeFilter.all, l10n.reservationFilterAll),
                const SizedBox(width: PosTheme.spacingSm),
                Container(width: 1, color: PosTheme.dividerColor),
                const SizedBox(width: PosTheme.spacingSm),
                _statusChip(null, l10n.reservationFilterAll),
                for (final status in ReservationStatus.values)
                  _statusChip(status, status.label(l10n)),
              ],
            ),
          ),
          const SizedBox(height: PosTheme.spacingSm),
          if (state.error != null)
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: PosTheme.spacingMd),
              child: Text(state.error!,
                  style: const TextStyle(color: PosTheme.errorRed)),
            ),
          Expanded(
            child: state.loading
                ? const SingleChildScrollView(
                    child: AdminListSkeleton(rowCount: 5))
                : state.reservations.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.event_seat_outlined,
                                size: 64, color: PosTheme.textHint),
                            const SizedBox(height: PosTheme.spacingSm),
                            Text(l10n.reservationsEmpty,
                                style: const TextStyle(
                                    color: PosTheme.textSecondary)),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _reload,
                        child: ListView.builder(
                          padding: const EdgeInsets.all(PosTheme.spacingMd),
                          itemCount: state.reservations.length,
                          itemBuilder: (context, index) {
                            final reservation = state.reservations[index];
                            return _ReservationCard(
                              reservation: reservation,
                              onTap: () async {
                                await Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => ReservationDetailScreen(
                                        reservationId: reservation.id),
                                  ),
                                );
                                await _reload();
                              },
                            );
                          },
                        ),
                      ),
          ),
        ],
      ))]),
    );
  }

  Widget _scopeChip(_ScopeFilter scope, String label) {
    return Padding(
      padding: const EdgeInsets.only(right: PosTheme.spacingXs),
      child: PosFilterChip(
        label: label,
        selected: _scope == scope,
        onTap: () {
          setState(() => _scope = scope);
          _reload();
        },
      ),
    );
  }

  Widget _statusChip(ReservationStatus? status, String label) {
    return Padding(
      padding: const EdgeInsets.only(right: PosTheme.spacingXs),
      child: PosFilterChip(
        label: label,
        selected: _statusFilter == status,
        onTap: () {
          setState(() => _statusFilter = status);
          _reload();
        },
      ),
    );
  }
}

class _ReservationCard extends StatelessWidget {
  const _ReservationCard({required this.reservation, required this.onTap});

  final Reservation reservation;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: PosTheme.spacingSm),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        side: const BorderSide(color: PosTheme.borderColor),
      ),
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: PosTheme.spacingLg,
          vertical: PosTheme.spacingSm,
        ),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: PosTheme.primaryGreenLight,
            borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
          ),
          child: Icon(Icons.event_seat, color: PosTheme.primaryGreen, size: 22),
        ),
        title: Row(
          children: [
            Text(reservation.customerName,
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(width: PosTheme.spacingSm),
            ReservationStatusBadge(status: reservation.status),
            if (reservation.late) ...[
              const SizedBox(width: PosTheme.spacingXs),
              Icon(Icons.warning_amber_rounded,
                  size: 16, color: PosTheme.errorRed),
            ],
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '${reservation.tableLabel} · ${reservation.reservationDate} ${reservation.reservationTime} · '
            '${l10n.reservationGuestsCount(reservation.guestCount)} · ${reservation.customerPhone}',
            style: const TextStyle(fontSize: 12, color: PosTheme.textSecondary),
          ),
        ),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}
