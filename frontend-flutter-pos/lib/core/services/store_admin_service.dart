import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/register_option.dart';
import '../models/store_type.dart';
import 'api_service.dart';

/// One store from `GET /api/stores`.
class StoreRecord {
  const StoreRecord({
    required this.id,
    required this.name,
    this.address,
    this.phone,
    this.storeType = StoreType.restaurant,
  });

  final int id;
  final String name;
  final String? address;
  final String? phone;
  final StoreType storeType;

  factory StoreRecord.fromJson(Map<String, dynamic> json) => StoreRecord(
        id: (json['id'] as num).toInt(),
        name: json['name'] as String? ?? '',
        address: json['address'] as String?,
        phone: json['phone'] as String?,
        storeType: StoreType.parse(json['storeType']),
      );
}

/// Stores and registers: the setup an owner or manager does once (Settings -> Stores & Registers).
/// The backend is the authority on who may do what (`/api/stores`: PERM_STORE_MANAGE; `/api/registers`:
/// PERM_SHIFTS_REGISTERS_VIEW / _MANAGE / _BIND_DEVICE); a refused call comes back as an [ApiException].
class StoreAdminService {
  StoreAdminService(this._api);
  final ApiService _api;

  Future<List<StoreRecord>> listStores() async {
    final json = await _api.get<List<dynamic>>('/api/stores');
    return json.map((e) => StoreRecord.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<StoreRecord> createStore({
    required String name,
    String? address,
    String? phone,
    StoreType storeType = StoreType.restaurant,
  }) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/api/stores',
      data: _storeBody(name, address, phone, storeType),
    );
    return StoreRecord.fromJson(json);
  }

  Future<StoreRecord> updateStore(
    int id, {
    required String name,
    String? address,
    String? phone,
    StoreType? storeType,
  }) async {
    final json = await _api.put<Map<String, dynamic>>(
      '/api/stores/$id',
      data: _storeBody(name, address, phone, storeType),
    );
    return StoreRecord.fromJson(json);
  }

  Future<List<RegisterOption>> listRegisters() async {
    final json = await _api.get<List<dynamic>>('/api/registers');
    return json.map((e) => RegisterOption.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<RegisterOption> createRegister({required int storeId, required String code, required String name}) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/api/registers',
      data: <String, dynamic>{'storeId': storeId, 'code': code, 'name': name},
    );
    return RegisterOption.fromJson(json);
  }

  /// Renames and/or (de)activates a register; a field left null is not changed.
  Future<RegisterOption> updateRegister(int id, {String? name, bool? active}) async {
    final json = await _api.put<Map<String, dynamic>>(
      '/api/registers/$id',
      data: <String, dynamic>{if (name != null) 'name': name, if (active != null) 'active': active},
    );
    return RegisterOption.fromJson(json);
  }

  Future<void> deleteRegister(int id) async {
    await _api.delete<dynamic>('/api/registers/$id');
  }

  /// `POST /api/stores/{id}/unbind-all-devices` - frees every device of the store (all or nothing: the server refuses while
  /// a register of the store has an open or pending shift). Returns how many devices were unbound.
  Future<int> unbindAllDevices(int storeId) async {
    final json = await _api.post<Map<String, dynamic>>('/api/stores/$storeId/unbind-all-devices');
    return (json['unboundCount'] as num?)?.toInt() ?? 0;
  }

  static Map<String, dynamic> _storeBody(String name, String? address, String? phone, StoreType? storeType) =>
      <String, dynamic>{
        'name': name,
        if (address != null && address.isNotEmpty) 'address': address,
        if (phone != null && phone.isNotEmpty) 'phone': phone,
        if (storeType != null) 'storeType': storeType.apiValue,
      };
}

final Provider<StoreAdminService> storeAdminServiceProvider =
    Provider<StoreAdminService>((final Ref ref) => StoreAdminService(ref.watch(apiServiceProvider)));
