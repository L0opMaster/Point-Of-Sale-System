/// What the backend says about THIS POS device (`GET /api/devices/current`):
/// whether it is a known device and which register (and store) it is bound to.
///
/// This is information for the cashier and for request headers - never
/// financial authority. The backend re-validates device, register, store and
/// shift on every money-moving request.
class DeviceRegisterContext {
  const DeviceRegisterContext({
    this.terminalId,
    this.deviceId,
    this.deviceKnown = false,
    this.deviceBound = false,
    this.requireRegisterBinding = true,
    this.registerId,
    this.registerCode,
    this.registerName,
    this.registerActive = true,
    this.storeId,
    this.storeName,
  });

  final String? terminalId;

  /// The backend's id for this device (needed to bind it); null when the device is not known yet.
  final int? deviceId;
  final bool deviceKnown;
  final bool deviceBound;
  final bool requireRegisterBinding;
  final int? registerId;
  final String? registerCode;
  final String? registerName;
  final bool registerActive;
  final int? storeId;
  final String? storeName;

  /// Known device, no register assigned: nothing is guessed on its behalf.
  bool get isUnassigned => !deviceBound;

  /// Short text for the screen: the register code, else its name.
  String? get registerLabel {
    final code = registerCode?.trim();
    if (code != null && code.isNotEmpty) return code;
    final name = registerName?.trim();
    return (name != null && name.isNotEmpty) ? name : null;
  }

  /// Parses the backend's CurrentDeviceResponse:
  /// `{terminalId, knownDevice, bound, device: {register: {id, code, name, storeId, storeName, active}}}`.
  factory DeviceRegisterContext.fromJson(Map<String, dynamic> json) {
    final device = json['device'];
    final register = device is Map ? device['register'] : null;
    final hasRegister = register is Map && register['id'] != null;
    final bound = (json['bound'] as bool? ?? false) && hasRegister;
    return DeviceRegisterContext(
      terminalId: json['terminalId'] as String?,
      deviceId: device is Map ? (device['deviceId'] as num?)?.toInt() : null,
      deviceKnown: json['knownDevice'] as bool? ?? false,
      deviceBound: bound,
      requireRegisterBinding: json['requireRegisterBinding'] as bool? ?? true,
      registerId: bound ? (register['id'] as num).toInt() : null,
      registerCode: bound ? register['code'] as String? : null,
      registerName: bound ? register['name'] as String? : null,
      registerActive: bound ? (register['active'] as bool? ?? true) : true,
      storeId: bound ? (register['storeId'] as num?)?.toInt() : null,
      storeName: bound ? register['storeName'] as String? : null,
    );
  }

  Map<String, dynamic> toCacheJson() => <String, dynamic>{
        'terminalId': terminalId,
        'knownDevice': deviceKnown,
        'bound': deviceBound,
        'requireRegisterBinding': requireRegisterBinding,
        'device': <String, dynamic>{
          'deviceId': deviceId,
          if (registerId != null)
            'register': <String, dynamic>{
              'id': registerId,
              'code': registerCode,
              'name': registerName,
              'active': registerActive,
              'storeId': storeId,
              'storeName': storeName,
            },
        },
      };
}
