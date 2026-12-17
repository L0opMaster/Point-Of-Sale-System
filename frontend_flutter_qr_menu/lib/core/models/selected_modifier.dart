import 'modifier_option.dart';

/// One chosen option within a modifier group, denormalized at selection time
/// so the cart/UI never needs to re-look-up the product's modifier groups.
class SelectedModifier {
  const SelectedModifier({
    required this.groupId,
    required this.groupNameEn,
    required this.groupNameKm,
    required this.option,
  });

  factory SelectedModifier.from({
    required int groupId,
    required String groupNameEn,
    required String groupNameKm,
    required ModifierOption option,
  }) => SelectedModifier(
    groupId: groupId,
    groupNameEn: groupNameEn,
    groupNameKm: groupNameKm,
    option: option,
  );

  final int groupId;
  final String groupNameEn;
  final String groupNameKm;
  final ModifierOption option;

  String groupNameFor({required bool isKhmer}) =>
      isKhmer && groupNameKm.isNotEmpty ? groupNameKm : groupNameEn;

  Map<String, dynamic> toOrderJson() => <String, dynamic>{
    'groupId': groupId,
    'optionId': option.id,
  };

  Map<String, dynamic> toStorageJson() => <String, dynamic>{
    'groupId': groupId,
    'groupNameEn': groupNameEn,
    'groupNameKm': groupNameKm,
    'optionId': option.id,
    'optionNameEn': option.nameEn,
    'optionNameKm': option.nameKm,
    'priceDelta': option.priceDelta,
  };

  factory SelectedModifier.fromStorageJson(Map<String, dynamic> json) =>
      SelectedModifier(
        groupId: (json['groupId'] as num).toInt(),
        groupNameEn: json['groupNameEn'] as String? ?? '',
        groupNameKm: json['groupNameKm'] as String? ?? '',
        option: ModifierOption(
          id: (json['optionId'] as num).toInt(),
          nameEn: json['optionNameEn'] as String? ?? '',
          nameKm: json['optionNameKm'] as String? ?? '',
          priceDelta: (json['priceDelta'] as num?)?.toDouble() ?? 0.0,
        ),
      );
}
