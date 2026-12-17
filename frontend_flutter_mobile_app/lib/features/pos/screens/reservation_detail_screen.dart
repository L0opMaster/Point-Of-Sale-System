import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skeletonizer/skeletonizer.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/reservation_models.dart';
import '../providers/reservation_provider.dart';
import '../services/reservation_service.dart';
import '../widgets/reservation_status_badge.dart';

/// Reservation detail + staff actions. Which actions are offered is driven
/// entirely by the reservation's current status (no client-side state
/// machine) — the backend re-validates every transition anyway
/// (ReservationService.requireStatus), this just avoids offering an action
/// that would obviously be rejected.
class ReservationDetailScreen extends ConsumerStatefulWidget {
  const ReservationDetailScreen({super.key, required this.reservationId});

  final int reservationId;

  @override
  ConsumerState<ReservationDetailScreen> createState() =>
      _ReservationDetailScreenState();
}

class _ReservationDetailScreenState
    extends ConsumerState<ReservationDetailScreen> {
  Reservation? _reservation;
  bool _loading = true;
  bool _acting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final reservation = await ref
          .read(reservationServiceProvider)
          .getById(widget.reservationId);
      if (!mounted) return;
      setState(() {
        _reservation = reservation;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _runAction(Future<bool> Function(int) action) async {
    if (_reservation == null) return;
    setState(() => _acting = true);
    final ok = await action(_reservation!.id);
    if (!mounted) return;
    if (ok) {
      await _load();
      if (!mounted) return;
      setState(() => _acting = false);
    } else {
      final err = ref.read(reservationProvider).error;
      setState(() {
        _acting = false;
        _error = err;
      });
    }
  }

  Future<void> _confirmCancel() async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.reservationCancelConfirmTitle),
        content: Text(
          l10n.reservationCancelConfirmMessage(
            _reservation!.tableLabel,
            _reservation!.reservationTime,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.reservationKeepReservation),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              l10n.reservationCancel,
              style: const TextStyle(color: PosTheme.errorRed),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _runAction(
        (id) => ref.read(reservationProvider.notifier).cancel(id),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.reservationDetailTitle)),
      body: _loading
          ? const _ReservationDetailSkeleton()
          : _reservation == null
          ? Center(child: Text(_error ?? l10n.reservationNotFound))
          : SafeArea(
              child: ListView(
                padding: const EdgeInsets.all(PosTheme.spacingLg),
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(
                        bottom: PosTheme.spacingMd,
                      ),
                      child: Text(
                        _error!,
                        style: const TextStyle(color: PosTheme.errorRed),
                      ),
                    ),
                  Row(
                    children: [
                      Text(
                        _reservation!.customerName,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: PosTheme.spacingSm),
                      ReservationStatusBadge(status: _reservation!.status),
                    ],
                  ),
                  const SizedBox(height: PosTheme.spacingLg),
                  _row(l10n.reservationPhone, _reservation!.customerPhone),
                  _row(l10n.reservationDate, _reservation!.reservationDate),
                  _row(l10n.reservationTime, _reservation!.reservationTime),
                  _row(l10n.reservationGuests, '${_reservation!.guestCount}'),
                  _row(l10n.reservationTable, _reservation!.tableLabel),
                  if (_reservation!.notes != null &&
                      _reservation!.notes!.isNotEmpty)
                    _row(l10n.reservationNotes, _reservation!.notes!),
                  if (_reservation!.createdByName != null)
                    _row(
                      l10n.reservationCreatedBy,
                      _reservation!.createdByName!,
                    ),
                  if (_reservation!.createdAt != null)
                    _row(l10n.reservationCreatedAt, _reservation!.createdAt!),
                  if (_reservation!.status == ReservationStatus.confirmed) ...[
                    const SizedBox(height: PosTheme.spacingLg),
                    _graceBanner(l10n),
                  ],
                  const SizedBox(height: PosTheme.spacingXl),
                  ..._actions(l10n),
                ],
              ),
            ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: const TextStyle(color: PosTheme.textSecondary),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _graceBanner(dynamic l10n) {
    final reservation = _reservation!;
    final isLate = reservation.late;
    return Container(
      padding: const EdgeInsets.all(PosTheme.spacingMd),
      decoration: BoxDecoration(
        color: (isLate ? PosTheme.errorRed : PosTheme.warningAmber).withValues(
          alpha: 0.1,
        ),
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        border: Border.all(
          color: isLate ? PosTheme.errorRed : PosTheme.warningAmber,
        ),
      ),
      child: Row(
        children: [
          Icon(
            isLate ? Icons.warning_amber_rounded : Icons.timer_outlined,
            color: isLate ? PosTheme.errorRed : PosTheme.warningAmber,
          ),
          const SizedBox(width: PosTheme.spacingSm),
          Expanded(
            child: Text(
              isLate
                  ? l10n.reservationGracePeriodExpired
                  : l10n.reservationArriveBefore(reservation.reservationTime),
              style: TextStyle(
                color: isLate ? PosTheme.errorRed : PosTheme.warningAmber,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _actions(dynamic l10n) {
    if (_acting) {
      return [const Center(child: CircularProgressIndicator())];
    }
    final status = _reservation!.status;
    final buttons = <Widget>[];

    if (status == ReservationStatus.confirmed) {
      if (_reservation!.late) {
        buttons.add(
          _actionButton(
            l10n.reservationMarkNoShow,
            Icons.person_off_outlined,
            () => _runAction(
              (id) => ref.read(reservationProvider.notifier).markNoShow(id),
            ),
            color: PosTheme.errorRed,
          ),
        );
      } else {
        buttons.add(
          _actionButton(
            l10n.reservationMarkArrived,
            Icons.directions_walk,
            () => _runAction(
              (id) => ref.read(reservationProvider.notifier).arrive(id),
            ),
          ),
        );
      }
      buttons.add(
        _actionButton(
          l10n.reservationCancel,
          Icons.cancel_outlined,
          _confirmCancel,
          color: PosTheme.errorRed,
          outlined: true,
        ),
      );
    } else if (status == ReservationStatus.arrived) {
      buttons.add(
        _actionButton(
          l10n.reservationSeatCustomer,
          Icons.table_restaurant_outlined,
          () => _runAction(
            (id) => ref.read(reservationProvider.notifier).seat(id),
          ),
        ),
      );
    } else if (status == ReservationStatus.seated) {
      buttons.add(
        _actionButton(
          l10n.reservationComplete,
          Icons.check_circle_outline,
          () => _runAction(
            (id) => ref.read(reservationProvider.notifier).complete(id),
          ),
        ),
      );
    }

    return [
      for (final b in buttons) ...[
        b,
        const SizedBox(height: PosTheme.spacingSm),
      ],
    ];
  }

  Widget _actionButton(
    String label,
    IconData icon,
    VoidCallback onPressed, {
    Color? color,
    bool outlined = false,
  }) {
    if (outlined) {
      return SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, color: color),
          label: Text(label, style: TextStyle(color: color)),
          style: OutlinedButton.styleFrom(
            side: BorderSide(color: color ?? PosTheme.borderColor),
          ),
        ),
      );
    }
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, color: Colors.white),
        label: Text(label),
        style: color != null
            ? ElevatedButton.styleFrom(backgroundColor: color)
            : null,
      ),
    );
  }
}

/// Bone-shaped stand-in for the loaded detail view's title/badge + label:
/// value rows (see [_ReservationDetailScreenState.build] and `_row`) —
/// shown while the single reservation record is being fetched.
class _ReservationDetailSkeleton extends StatelessWidget {
  const _ReservationDetailSkeleton();

  @override
  Widget build(BuildContext context) {
    return Skeletonizer(
      enabled: true,
      child: ListView(
        padding: const EdgeInsets.all(PosTheme.spacingLg),
        children: const [
          Row(
            children: [
              Bone.text(width: 160, fontSize: 20),
              SizedBox(width: PosTheme.spacingSm),
              Bone(
                width: 70,
                height: 22,
                borderRadius: BorderRadius.all(Radius.circular(20)),
              ),
            ],
          ),
          SizedBox(height: PosTheme.spacingLg),
          _SkeletonDetailRow(),
          _SkeletonDetailRow(),
          _SkeletonDetailRow(),
          _SkeletonDetailRow(),
          _SkeletonDetailRow(),
        ],
      ),
    );
  }
}

class _SkeletonDetailRow extends StatelessWidget {
  const _SkeletonDetailRow();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 120, child: Bone.text(width: 80)),
          Expanded(child: Bone.text(width: 140)),
        ],
      ),
    );
  }
}
