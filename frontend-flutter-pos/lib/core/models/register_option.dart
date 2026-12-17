/// One register from `GET /api/registers` (a cash drawer inside a store).
class RegisterOption {
  const RegisterOption({
    required this.id,
    required this.storeId,
    required this.code,
    required this.name,
    this.storeName,
    this.active = true,
    this.inUse = false,
  });

  final int id;
  final int storeId;
  final String? storeName;
  final String code;
  final String name;
  final bool active;

  /// A shift (open or waiting for approval) currently holds this register.
  final bool inUse;

  factory RegisterOption.fromJson(Map<String, dynamic> json) => RegisterOption(
        id: (json['id'] as num).toInt(),
        storeId: (json['storeId'] as num).toInt(),
        storeName: json['storeName'] as String?,
        code: json['code'] as String? ?? '',
        name: json['name'] as String? ?? '',
        active: json['active'] as bool? ?? true,
        inUse: json['inUse'] as bool? ?? false,
      );

  /// "POS-01 - Front Counter".
  String get label => name.isEmpty || name == code ? code : '$code — $name';
}
