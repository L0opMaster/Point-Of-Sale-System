/// One device from `GET /api/devices`: a POS register, a waiter phone or a kitchen screen - anything that signs in with a terminal id.
///
/// Information for the people who manage devices - never authority. The backend decides who may see, rename or terminate which device
/// (a branch manager only those bound to a register of their own store; top management all of them).
class ManagedDevice {
  const ManagedDevice({
    required this.deviceId,
    required this.terminalId,
    this.name,
    this.active = true,
    this.inUse = false,
    this.lastUserName,
    this.lastSeenAt,
    this.registerCode,
    this.registerName,
    this.storeId,
    this.storeName,
    this.enrolled = false,
  });

  /// True once the device holds a device secret (it was enrolled with a manager's code): its terminal id alone no longer signs in.
  final bool enrolled;

  final int deviceId;
  final String terminalId;

  /// The name a manager gave it ("Front counter"); the backend also stores a default ("Terminal POS-...") for devices nobody named.
  final String? name;

  /// False once a manager terminated it: it can no longer sign in or call the API.
  final bool active;

  /// The register it holds has an open shift (or one waiting for approval).
  final bool inUse;
  final String? lastUserName;

  /// The last SIGN-IN on this device, not its last request.
  final DateTime? lastSeenAt;
  final String? registerCode;
  final String? registerName;
  final int? storeId;
  final String? storeName;

  bool get isTerminated => !active;

  /// Belongs to a store: through its register, or because top management assigned it one.
  bool get hasStore => storeId != null;

  /// What the list calls it: the given name, else the terminal id.
  String get displayName {
    final n = name?.trim();
    return (n != null && n.isNotEmpty) ? n : terminalId;
  }

  /// The register as the list shows it: its code, else its name.
  String? get registerLabel {
    final code = registerCode?.trim();
    if (code != null && code.isNotEmpty) return code;
    final n = registerName?.trim();
    return (n != null && n.isNotEmpty) ? n : null;
  }

  /// Parses the backend's `DeviceResponse`:
  /// `{deviceId, terminalId, name, active, status, inUse, lastUserName, lastSeenAt, storeId, storeName, register: {id, code, name, storeId, storeName}}`.
  factory ManagedDevice.fromJson(Map<String, dynamic> json) {
    final register = json['register'];
    final hasRegister = register is Map;
    final lastSeen = json['lastSeenAt'] as String?;
    return ManagedDevice(
      deviceId: (json['deviceId'] as num).toInt(),
      terminalId: json['terminalId'] as String? ?? '',
      name: json['name'] as String?,
      active: json['active'] as bool? ?? true,
      inUse: json['inUse'] as bool? ?? false,
      lastUserName: json['lastUserName'] as String?,
      lastSeenAt: lastSeen == null ? null : DateTime.tryParse(lastSeen)?.toLocal(),
      registerCode: hasRegister ? register['code'] as String? : null,
      registerName: hasRegister ? register['name'] as String? : null,
      // the device's own store: its register's while it holds one, else the store assigned to it (a phone, a screen, a terminated device)
      storeId: (json['storeId'] as num?)?.toInt() ?? (hasRegister ? (register['storeId'] as num?)?.toInt() : null),
      storeName: json['storeName'] as String? ?? (hasRegister ? register['storeName'] as String? : null),
      enrolled: json['enrolled'] == true,
    );
  }
}
