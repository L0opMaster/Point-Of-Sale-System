import 'modifier_option.dart';

/// Mirrors `QrPublicDtos.ModifierGroupResponse`.
class ModifierGroup {
  const ModifierGroup({
    required this.id,
    required this.nameEn,
    required this.nameKm,
    required this.required,
    required this.multiSelect,
    required this.options,
  });

  factory ModifierGroup.fromJson(Map<String, dynamic> json) => ModifierGroup(
    id: (json['id'] as num).toInt(),
    nameEn: json['nameEn'] as String? ?? '',
    nameKm: json['nameKm'] as String? ?? '',
    required: json['required'] as bool? ?? false,
    multiSelect: json['multiSelect'] as bool? ?? false,
    options: (json['options'] as List<dynamic>? ?? const <dynamic>[])
        .map((dynamic e) => ModifierOption.fromJson(e as Map<String, dynamic>))
        .toList(),
  );

  final int id;
  final String nameEn;
  final String nameKm;
  final bool required;
  final bool multiSelect;
  final List<ModifierOption> options;

  String nameFor({required bool isKhmer}) =>
      isKhmer && nameKm.isNotEmpty ? nameKm : nameEn;
}
