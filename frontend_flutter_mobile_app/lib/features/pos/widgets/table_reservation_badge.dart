import 'package:flutter/material.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/reservation_models.dart';

/// "Reserved 7:00 PM" chip shown on a table card wherever staff look at
/// tables (management list, cart/seating picker) — informational only,
/// deliberately independent of `RestaurantTable.status` (see
/// `reservation_models.dart`'s `findActiveReservationForTable`). Shown
/// regardless of the current time of day, so staff know not to seat a
/// walk-in at a table booked for later even if the guest hasn't arrived
/// yet.
class TableReservationBadge extends StatelessWidget {
  const TableReservationBadge({
    super.key,
    required this.reservation,
    this.dense = false,
  });

  final Reservation reservation;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 6 : 8,
        vertical: dense ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: PosTheme.warningAmber.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(PosTheme.radiusPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.event_seat,
            size: dense ? 10 : 11,
            color: PosTheme.warningAmber,
          ),
          const SizedBox(width: 3),
          Flexible(
            child: Text(
              context.l10n.reservationBadgeLabel(
                formatReservationTime(reservation.reservationTime),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: dense ? 9 : 10,
                fontWeight: FontWeight.w700,
                color: PosTheme.warningAmber,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
