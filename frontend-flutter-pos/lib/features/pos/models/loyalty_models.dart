// Customer loyalty models — a redeemable reward and one points-ledger row.
// The customer's own point balance lives on Customer.loyaltyPoints
// (customer_models.dart), not here.

import '../../../core/utils/receipt_date_format.dart';

class Reward {
  final int id;
  final String nameEn;
  final String? nameKm;
  final int pointsCost;

  /// 'FIXED' (currency amount) or 'PERCENT' (percentage of the cart's subtotal).
  final String discountType;
  final double discountValue;

  /// Minimum current order/cart subtotal required before this reward is
  /// redeemable, on top of pointsCost — checked against the same subtotal
  /// a PERCENT reward's own discount resolves against. Only enforced while
  /// [minOrderRequired] is true; kept around even when disabled so
  /// switching it back on doesn't lose the configured number.
  final double minOrderAmount;
  final bool minOrderRequired;
  final bool active;

  const Reward({
    required this.id,
    required this.nameEn,
    this.nameKm,
    required this.pointsCost,
    required this.discountType,
    required this.discountValue,
    this.minOrderAmount = 0,
    this.minOrderRequired = false,
    this.active = true,
  });

  /// Resolves this reward's discount into a currency amount for [subtotal] —
  /// PERCENT rewards must be resolved per-cart, mirroring the backend's
  /// LoyaltyService#rewardDiscountAmount exactly so the amount shown before
  /// checkout matches what the backend actually applies.
  double discountAmountFor(double subtotal) {
    if (discountType == 'PERCENT') {
      return subtotal * discountValue / 100;
    }
    return discountValue;
  }

  factory Reward.fromJson(Map<String, dynamic> json) => Reward(
        id: json['id'] as int,
        nameEn: json['nameEn'] as String? ?? '',
        nameKm: json['nameKm'] as String?,
        pointsCost: (json['pointsCost'] as num?)?.toInt() ?? 0,
        discountType: json['discountType'] as String? ?? 'FIXED',
        discountValue: (json['discountValue'] as num?)?.toDouble() ?? 0,
        minOrderAmount: (json['minOrderAmount'] as num?)?.toDouble() ?? 0,
        minOrderRequired: json['minOrderRequired'] as bool? ?? false,
        active: json['active'] as bool? ?? true,
      );
}

class PointsTransaction {
  final int id;
  final String type;
  final int points;
  final int balanceAfter;
  final String? note;
  final int? saleId;
  final DateTime? createdAt;

  const PointsTransaction({
    required this.id,
    required this.type,
    required this.points,
    required this.balanceAfter,
    this.note,
    this.saleId,
    this.createdAt,
  });

  factory PointsTransaction.fromJson(Map<String, dynamic> json) =>
      PointsTransaction(
        id: json['id'] as int,
        type: json['type'] as String? ?? '',
        points: (json['points'] as num?)?.toInt() ?? 0,
        balanceAfter: (json['balanceAfter'] as num?)?.toInt() ?? 0,
        note: json['note'] as String?,
        saleId: json['saleId'] as int?,
        // Backend timestamps are UTC instants — parseBackendTimestamp
        // converts to the device's local time so the history's date/time
        // isn't a day (or seven hours) off around midnight.
        createdAt: parseBackendTimestamp(json['createdAt'] as String?),
      );
}

/// How close a customer's [points] balance is to redeeming one [reward] —
/// what the customer screen's "X points more to reach {reward}" banner
/// renders.
class RewardProgress {
  final Reward reward;
  final int points;

  const RewardProgress({required this.reward, required this.points});

  /// Points still missing; 0 once the reward is redeemable.
  int get remaining =>
      points >= reward.pointsCost ? 0 : reward.pointsCost - points;

  bool get isReady => points >= reward.pointsCost;

  /// 0..1 fill of the progress bar. A free (cost <= 0) reward counts as
  /// complete rather than dividing by zero.
  double get fraction => reward.pointsCost <= 0
      ? 1
      : (points / reward.pointsCost).clamp(0.0, 1.0).toDouble();
}

/// The reward a customer should be shown progress toward: the cheapest one
/// they can't afford yet. When they can already afford every reward, the
/// most expensive one (shown as ready to redeem) instead. Null when there
/// are no rewards at all.
///
/// [rewards] needn't be sorted or filtered — inactive ones are ignored,
/// since the customer can't redeem those.
RewardProgress? nextRewardProgress(List<Reward> rewards, int points) {
  final active = rewards.where((r) => r.active).toList()
    ..sort((a, b) => a.pointsCost.compareTo(b.pointsCost));
  if (active.isEmpty) return null;
  final target = active.firstWhere(
    (r) => r.pointsCost > points,
    orElse: () => active.last,
  );
  return RewardProgress(reward: target, points: points);
}
