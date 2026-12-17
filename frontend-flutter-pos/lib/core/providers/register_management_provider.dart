import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/register_option.dart';
import '../services/device_register_service.dart';
import '../services/register_binding_errors.dart';
import 'device_register_provider.dart';

enum RegisterOperation { none, loadingOptions, assigning, changing, removing, forceUnbinding }

class RegisterManagementState {
  const RegisterManagementState({
    this.options = const <RegisterOption>[],
    this.operation = RegisterOperation.none,
    this.failure,
    this.failureDetail,
    this.optionsLoaded = false,
    this.conflictRegisterId,
  });

  final List<RegisterOption> options;
  final RegisterOperation operation;
  final RegisterBindingFailure? failure;

  /// The backend's own message, shown only for failures nobody classified.
  final String? failureDetail;
  final bool optionsLoaded;

  /// The register that was refused as "already assigned to another device" - what a Force Unbind would free.
  final int? conflictRegisterId;

  /// One operation at a time: while true every action is disabled.
  bool get busy => operation != RegisterOperation.none;

  RegisterManagementState copyWith({
    List<RegisterOption>? options,
    RegisterOperation? operation,
    RegisterBindingFailure? failure,
    String? failureDetail,
    bool clearFailure = false,
    bool? optionsLoaded,
    int? conflictRegisterId,
  }) =>
      RegisterManagementState(
        options: options ?? this.options,
        operation: operation ?? this.operation,
        failure: clearFailure ? null : (failure ?? this.failure),
        failureDetail: clearFailure ? null : (failureDetail ?? this.failureDetail),
        optionsLoaded: optionsLoaded ?? this.optionsLoaded,
        conflictRegisterId: clearFailure ? null : (conflictRegisterId ?? this.conflictRegisterId),
      );
}

/// Explicit, authorized register assignment for this POS device.
///
/// Never binds on its own: every change starts from a user action. All rules
/// (permission, store, active shift, one device per register) are the
/// backend's; this only calls it, refreshes the device context on success and
/// classifies failures for the screen.
class RegisterManagementNotifier extends StateNotifier<RegisterManagementState> {
  RegisterManagementNotifier(this._service, this._deviceNotifier)
      : super(const RegisterManagementState());

  final DeviceRegisterService _service;
  final DeviceRegisterNotifier _deviceNotifier;

  /// The last assign / change the user confirmed, kept so a Force Unbind can retry exactly that.
  ({int deviceId, int registerId, bool rebind})? _lastAssign;

  void clearFailure() {
    if (state.failure != null) state = state.copyWith(clearFailure: true);
  }

  Future<void> loadOptions() async {
    if (state.busy) return;
    state = state.copyWith(operation: RegisterOperation.loadingOptions, clearFailure: true);
    try {
      final all = await _service.listRegisters();
      if (!mounted) return;
      state = state.copyWith(
        options: all.where((r) => r.active).toList(),
        operation: RegisterOperation.none,
        optionsLoaded: true,
      );
    } catch (e) {
      if (!mounted) return;
      _fail(e, RegisterOperation.none);
    }
  }

  /// First assignment (`rebind: false`) or a change (`rebind: true`). Returns true on success.
  Future<bool> assign(final int deviceId, final int registerId, {required final bool rebind}) {
    _lastAssign = (deviceId: deviceId, registerId: registerId, rebind: rebind);
    return _run(
      rebind ? RegisterOperation.changing : RegisterOperation.assigning,
      () => _service.bind(deviceId, registerId),
    );
  }

  /// Self-register & bind THIS device (`POST /api/devices/current/bind`) for users holding `DEVICE_SELF_REGISTER`.
  Future<bool> assignCurrent(final int registerId) {
    return _run(
      RegisterOperation.assigning,
      () => _service.bindCurrent(registerId),
    );
  }

  /// After "already assigned to another device": free that register (backend checks DEVICE_TERMINATE and the store) and then
  /// retry the same assignment once. A refused unbind (permission, active shift, ...) is shown and nothing is retried.
  Future<bool> forceUnbindAndRetry() async {
    final attempt = _lastAssign;
    if (attempt == null || state.busy) return false;
    state = state.copyWith(operation: RegisterOperation.forceUnbinding, clearFailure: true);
    try {
      await _service.forceUnbindRegister(attempt.registerId);
    } catch (e) {
      if (!mounted) return false;
      _fail(e, RegisterOperation.none);
      return false;
    }
    if (!mounted) return false;
    state = state.copyWith(operation: RegisterOperation.none);
    return assign(attempt.deviceId, attempt.registerId, rebind: attempt.rebind);
  }

  Future<bool> remove(final int deviceId) =>
      _run(RegisterOperation.removing, () => _service.unbind(deviceId));

  Future<bool> _run(final RegisterOperation op, final Future<void> Function() call) async {
    if (state.busy) return false; // a second tap while one is running does nothing
    state = state.copyWith(operation: op, clearFailure: true);
    try {
      await call();
      // Success: reload what the backend now says. No logout, restart or new terminal id.
      await _deviceNotifier.refresh();
      if (!mounted) return true;
      state = state.copyWith(operation: RegisterOperation.none);
      return true;
    } catch (e) {
      if (!mounted) return false;
      _fail(e, RegisterOperation.none);
      // The backend may have changed under us (stale context): look again - never retry the action.
      if (classifyRegisterBindingError(e) == RegisterBindingFailure.mismatch) {
        await _deviceNotifier.refresh();
      }
      return false;
    }
  }

  void _fail(final Object error, final RegisterOperation next) {
    final failure = classifyRegisterBindingError(error);
    state = state.copyWith(
      operation: next,
      failure: failure,
      failureDetail: error.toString(),
      conflictRegisterId:
          failure == RegisterBindingFailure.alreadyAssigned ? _lastAssign?.registerId : null,
    );
  }
}

final StateNotifierProvider<RegisterManagementNotifier, RegisterManagementState>
    registerManagementProvider =
    StateNotifierProvider<RegisterManagementNotifier, RegisterManagementState>(
  (final ref) => RegisterManagementNotifier(
    ref.watch(deviceRegisterServiceProvider),
    ref.read(deviceRegisterProvider.notifier),
  ),
);
