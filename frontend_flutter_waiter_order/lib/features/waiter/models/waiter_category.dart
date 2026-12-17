/// A product category — see `GET /api/categories` /
/// `CategoryDtos.CategoryResponse` on the backend.
class WaiterCategory {
  const WaiterCategory({
    required this.id,
    required this.nameEn,
    required this.nameKm,
  });

  factory WaiterCategory.fromJson(final Map<String, dynamic> json) =>
      WaiterCategory(
        id: (json['id'] as num).toInt(),
        nameEn: json['nameEn'] as String? ?? '',
        nameKm: json['nameKm'] as String?,
      );

  final int id;
  final String nameEn;
  final String? nameKm;
}
