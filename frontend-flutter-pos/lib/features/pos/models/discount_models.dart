// The named discount catalog — a reusable list of FIXED/PERCENT discounts,
// managed by OWNER/MANAGER and picked by a cashier from the cart's discount
// dialog (the picked name is recorded on the sale as CartState.discountReason).

class Discount {
  final int id;
  final String nameEn;
  final String? nameKm;

  /// 'FIXED' (currency amount) or 'PERCENT' (percentage).
  final String discountType;
  final double discountValue;
  final bool active;

  const Discount({
    required this.id,
    required this.nameEn,
    this.nameKm,
    required this.discountType,
    required this.discountValue,
    this.active = true,
  });

  factory Discount.fromJson(Map<String, dynamic> json) => Discount(
        id: json['id'] as int,
        nameEn: json['nameEn'] as String? ?? '',
        nameKm: json['nameKm'] as String?,
        discountType: json['discountType'] as String? ?? 'FIXED',
        discountValue: (json['discountValue'] as num?)?.toDouble() ?? 0,
        active: json['active'] as bool? ?? true,
      );
}
