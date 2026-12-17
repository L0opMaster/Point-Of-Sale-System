import 'package:flutter/material.dart';

import '../../../core/config/pos_theme.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Lifecycle of a staff-entered table reservation — mirrors backend
/// `Reservation.status` (see ReservationDtos.java). PENDING exists for API
/// completeness (a possible future online-request flow) but nothing in
/// this app creates or transitions into/out of it today: a reservation
/// staff enters after a phone call is created directly as CONFIRMED.
enum ReservationStatus {
  pending,
  confirmed,
  arrived,
  seated,
  completed,
  cancelled,
  noShow,
  expired;

  static ReservationStatus fromApi(String? value) {
    switch (value?.toUpperCase()) {
      case 'PENDING':
        return ReservationStatus.pending;
      case 'CONFIRMED':
        return ReservationStatus.confirmed;
      case 'ARRIVED':
        return ReservationStatus.arrived;
      case 'SEATED':
        return ReservationStatus.seated;
      case 'COMPLETED':
        return ReservationStatus.completed;
      case 'CANCELLED':
        return ReservationStatus.cancelled;
      case 'NO_SHOW':
        return ReservationStatus.noShow;
      case 'EXPIRED':
        return ReservationStatus.expired;
      default:
        return ReservationStatus.pending;
    }
  }

  String get apiValue {
    switch (this) {
      case ReservationStatus.pending:
        return 'PENDING';
      case ReservationStatus.confirmed:
        return 'CONFIRMED';
      case ReservationStatus.arrived:
        return 'ARRIVED';
      case ReservationStatus.seated:
        return 'SEATED';
      case ReservationStatus.completed:
        return 'COMPLETED';
      case ReservationStatus.cancelled:
        return 'CANCELLED';
      case ReservationStatus.noShow:
        return 'NO_SHOW';
      case ReservationStatus.expired:
        return 'EXPIRED';
    }
  }
}

/// Display label/color for a [ReservationStatus] — same shape as
/// `WaitingTicketStatusExtension` in cart_models.dart.
extension ReservationStatusDisplay on ReservationStatus {
  String label(AppLocalizations l10n) {
    switch (this) {
      case ReservationStatus.pending:
        return l10n.reservationStatusPending;
      case ReservationStatus.confirmed:
        return l10n.reservationStatusConfirmed;
      case ReservationStatus.arrived:
        return l10n.reservationStatusArrived;
      case ReservationStatus.seated:
        return l10n.reservationStatusSeated;
      case ReservationStatus.completed:
        return l10n.reservationStatusCompleted;
      case ReservationStatus.cancelled:
        return l10n.reservationStatusCancelled;
      case ReservationStatus.noShow:
        return l10n.reservationStatusNoShow;
      case ReservationStatus.expired:
        return l10n.reservationStatusExpired;
    }
  }

  Color get color {
    switch (this) {
      case ReservationStatus.pending:
        return PosTheme.warningAmber;
      case ReservationStatus.confirmed:
        return PosTheme.accentBlue;
      case ReservationStatus.arrived:
        return PosTheme.primaryGreen;
      case ReservationStatus.seated:
        return PosTheme.primaryGreen;
      case ReservationStatus.completed:
        return PosTheme.successGreen;
      case ReservationStatus.cancelled:
        return PosTheme.errorRed;
      case ReservationStatus.noShow:
        return PosTheme.errorRed;
      case ReservationStatus.expired:
        return PosTheme.textHint;
    }
  }
}

/// A staff-entered table reservation. Field shape mirrors the backend's
/// `ReservationDtos.ReservationResponse` — see ReservationService.java.
class Reservation {
  const Reservation({
    required this.id,
    required this.tableId,
    this.tableNumber,
    this.tableDisplayName,
    this.customerId,
    required this.customerName,
    required this.customerPhone,
    required this.reservationDate,
    required this.reservationTime,
    required this.guestCount,
    required this.status,
    this.notes,
    this.createdByName,
    this.createdAt,
    this.confirmedAt,
    this.arrivedAt,
    this.seatedAt,
    this.completedAt,
    this.cancelledAt,
    this.noShowAt,
    this.graceExpiresAt,
    this.late = false,
  });

  final int id;
  final int tableId;
  final String? tableNumber;
  final String? tableDisplayName;
  final int? customerId;
  final String customerName;
  final String customerPhone;

  /// ISO-8601 date, e.g. "2026-08-25".
  final String reservationDate;

  /// 24-hour "HH:mm[:ss]".
  final String reservationTime;

  final int guestCount;
  final ReservationStatus status;
  final String? notes;
  final String? createdByName;
  final String? createdAt;
  final String? confirmedAt;
  final String? arrivedAt;
  final String? seatedAt;
  final String? completedAt;
  final String? cancelledAt;
  final String? noShowAt;

  /// ISO instant — the table is held until this moment. Computed
  /// server-side; never derived on-device (see ReservationService.java).
  final String? graceExpiresAt;

  /// True once [graceExpiresAt] has passed while [status] is CONFIRMED —
  /// computed server-side, displayed as-is.
  final bool late;

  /// Display name for the table, e.g. "Table 5" — falls back to the raw
  /// table number if no display name was set.
  String get tableLabel =>
      (tableDisplayName != null && tableDisplayName!.isNotEmpty)
          ? tableDisplayName!
          : (tableNumber ?? '#$tableId');

  DateTime? get graceExpiresAtLocal =>
      graceExpiresAt == null ? null : DateTime.tryParse(graceExpiresAt!)?.toLocal();

  factory Reservation.fromJson(Map<String, dynamic> json) => Reservation(
        id: (json['id'] as num).toInt(),
        tableId: (json['tableId'] as num).toInt(),
        tableNumber: json['tableNumber'] as String?,
        tableDisplayName: json['tableDisplayName'] as String?,
        customerId: (json['customerId'] as num?)?.toInt(),
        customerName: json['customerName'] as String? ?? '',
        customerPhone: json['customerPhone'] as String? ?? '',
        reservationDate: json['reservationDate'] as String? ?? '',
        reservationTime: json['reservationTime'] as String? ?? '',
        guestCount: (json['guestCount'] as num?)?.toInt() ?? 0,
        status: ReservationStatus.fromApi(json['status'] as String?),
        notes: json['notes'] as String?,
        createdByName: json['createdByName'] as String?,
        createdAt: json['createdAt'] as String?,
        confirmedAt: json['confirmedAt'] as String?,
        arrivedAt: json['arrivedAt'] as String?,
        seatedAt: json['seatedAt'] as String?,
        completedAt: json['completedAt'] as String?,
        cancelledAt: json['cancelledAt'] as String?,
        noShowAt: json['noShowAt'] as String?,
        graceExpiresAt: json['graceExpiresAt'] as String?,
        late: json['late'] as bool? ?? false,
      );
}

/// The earliest still-active (CONFIRMED/ARRIVED) reservation for [tableId]
/// among [reservations] — used to badge a table card with "Reserved 7:00
/// PM" wherever staff look at the table list/picker, so they know not to
/// seat a walk-in there even before the reservation's exact time. Once a
/// reservation moves to SEATED/COMPLETED/CANCELLED/NO_SHOW it naturally
/// drops out of this (and the badge), with no separate "is it stale" check
/// needed.
Reservation? findActiveReservationForTable(List<Reservation> reservations, int tableId) {
  Reservation? earliest;
  for (final r in reservations) {
    if (r.tableId != tableId) continue;
    if (r.status != ReservationStatus.confirmed && r.status != ReservationStatus.arrived) {
      continue;
    }
    if (earliest == null || r.reservationTime.compareTo(earliest.reservationTime) < 0) {
      earliest = r;
    }
  }
  return earliest;
}

/// Formats a 24-hour "HH:mm" or "HH:mm:ss" time string (the backend's
/// `reservationTime` shape) as a 12-hour "7:00 PM" — used on compact table
/// badges where a glance needs to be unambiguous; the reservation
/// list/detail screens keep the raw 24-hour value.
String formatReservationTime(String time) {
  final parts = time.split(':');
  if (parts.length < 2) return time;
  final hour = int.tryParse(parts[0]);
  final minute = int.tryParse(parts[1]);
  if (hour == null || minute == null) return time;
  final period = hour >= 12 ? 'PM' : 'AM';
  final displayHour = hour % 12 == 0 ? 12 : hour % 12;
  return '$displayHour:${minute.toString().padLeft(2, '0')} $period';
}
