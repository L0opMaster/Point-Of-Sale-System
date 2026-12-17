/// Mirrors `QrPublicDtos.ModifierOptionResponse`.
class ModifierOption {
  const ModifierOption({
    required this.id,
    required this.nameEn,
    required this.nameKm,
    required this.priceDelta,
  });

  factory ModifierOption.fromJson(Map<String, dynamic> json) => ModifierOption(
    id: (json['id'] as num).toInt(),
    nameEn: json['nameEn'] as String? ?? '',
    nameKm: json['nameKm'] as String? ?? '',
    priceDelta: (json['priceDelta'] as num?)?.toDouble() ?? 0.0,
  );

  final int id;
  final String nameEn;
  final String nameKm;
  final double priceDelta;

  String nameFor({required bool isKhmer}) =>
      isKhmer && nameKm.isNotEmpty ? nameKm : nameEn;
}
