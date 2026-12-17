/// Mirrors `QrPublicDtos.CategoryResponse`.
class Category {
  const Category({
    required this.id,
    required this.nameEn,
    required this.nameKm,
  });

  factory Category.fromJson(Map<String, dynamic> json) => Category(
    id: (json['id'] as num).toInt(),
    nameEn: json['nameEn'] as String? ?? '',
    nameKm: json['nameKm'] as String? ?? '',
  );

  final int id;
  final String nameEn;
  final String nameKm;

  String nameFor({required bool isKhmer}) =>
      isKhmer && nameKm.isNotEmpty ? nameKm : nameEn;
}
