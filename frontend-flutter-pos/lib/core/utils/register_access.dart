import '../models/auth_models.dart';
import 'permissions.dart';
import 'shift_access.dart';

/// Who may see / create / edit registers and assign / change / remove this POS device's register.
///
/// Mirrors the backend's rules (`SHIFTS_REGISTERS_*`, see [ShiftAccess]) so a
/// cashier is never shown an action the server would refuse. The backend stays the authority: this only decides what is offered. Permissions only.
class RegisterAccess {
  const RegisterAccess._();

  /// Who may create or edit a STORE (`POST/PUT /api/stores`): `STORE_MANAGE`.
  static bool canManageStores(User? user) => Permissions.has(user, 'STORE_MANAGE');

  /// Bind a device to a register, change it or unbind it (`PUT/DELETE /api/devices/{id}/register`): `SHIFTS_REGISTERS_BIND_DEVICE`.
  static bool canManageDeviceRegister(User? user) => ShiftAccess.can(user, ShiftAccess.registersBindDevice);

  /// Self-register & bind ONLY this user's own current device (`POST /api/devices/current/bind`):
  /// `DEVICE_SELF_REGISTER` (toggleable per role/user by Super Admin, Owner, or System Admin) or `SHIFTS_REGISTERS_BIND_DEVICE`.
  static bool canSelfRegisterDevice(User? user) =>
      Permissions.has(user, 'DEVICE_SELF_REGISTER') || canManageDeviceRegister(user);

  /// Create or edit a register, switch it active / inactive (`POST/PUT /api/registers`): `SHIFTS_REGISTERS_MANAGE`.
  static bool canManageRegisters(User? user) => ShiftAccess.can(user, ShiftAccess.registersManage);

  /// See the registers and stores list: the registers `_VIEW`, or any right that works on them (the server lists registers to all of those).
  static bool canViewRegisters(User? user) =>
      Permissions.hasAny(user, ShiftAccess.registers) || canManageRegisters(user) || canManageDeviceRegister(user);

  /// Who may unbind every device of a store at once (`POST /api/stores/{id}/unbind-all-devices`): `DEVICE_TERMINATE_ALL` only.
  static bool canUnbindAllDevices(User? user) => Permissions.has(user, 'DEVICE_TERMINATE_ALL');

  /// Rename a device (`PUT /api/devices/{id}/name`): `SHIFTS_REGISTERS_MANAGE` or `SHIFTS_REGISTERS_BIND_DEVICE`.
  static bool canRenameDevices(User? user) => canManageRegisters(user) || canManageDeviceRegister(user);

  /// Create a device (`POST /api/devices`): `SHIFTS_REGISTERS_MANAGE` or `SHIFTS_REGISTERS_BIND_DEVICE`.
  static bool canCreateDevices(User? user) => canManageRegisters(user) || canManageDeviceRegister(user);

  /// Delete a device (`DELETE /api/devices/{id}`): `SHIFTS_REGISTERS_MANAGE`, `DEVICE_TERMINATE`, or `DEVICE_TERMINATE_ALL`.
  static bool canDeleteDevices(User? user) => canManageRegisters(user) || canTerminateDevices(user);

  /// Terminate (revoke) a device (`POST /api/devices/{id}/terminate`): `DEVICE_TERMINATE` or `DEVICE_TERMINATE_ALL`, the same pair as freeing a register.
  static bool canTerminateDevices(User? user) => canForceUnbindDevice(user);

  /// Reinstate a terminated device (`POST /api/devices/{id}/reinstate`): `DEVICE_TERMINATE_ALL` (the owner and system admin); the server also
  /// requires all-stores access.
  static bool canReinstateDevices(User? user) => canUnbindAllDevices(user);

  /// Who may force another device off a register (`POST /api/registers/{id}/unbind`): `DEVICE_TERMINATE` or `DEVICE_TERMINATE_ALL`.
  static bool canForceUnbindDevice(User? user) =>
      Permissions.hasAny(user, const ['DEVICE_TERMINATE', 'DEVICE_TERMINATE_ALL']);
}
