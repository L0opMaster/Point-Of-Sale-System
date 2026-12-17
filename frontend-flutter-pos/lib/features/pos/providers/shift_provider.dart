import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/store_scoped_reads.dart';
import '../models/shift_model.dart';
import '../services/shift_service.dart';

class ShiftNotifier extends StateNotifier<ShiftState> {
  static const String _cachedShiftKeyPrefix = 'cached_active_shift_v1';

  final ShiftService service;
  final int? _userId;
  final int? Function()? _storeIdReader;
  final bool Function()? _isOfflineSession;
  ShiftNotifier(
    this.service, {
    int? userId,
    int? Function()? storeIdReader,
    bool Function()? isOfflineSession,
  })  : _userId = userId,
        _storeIdReader = storeIdReader,
        _isOfflineSession = isOfflineSession,
        super(ShiftState(isShiftOpen: false)) {
    loadCurrentShift();
  }

  int? get _currentStoreId =>
      _storeIdReader?.call() ?? StoreScopedReads.currentStoreId;

  String _cachedShiftKeyFor(final int? storeId) =>
      '${_cachedShiftKeyPrefix}_${_userId ?? 0}_${storeId ?? 0}';

  Future<void> _saveCachedShift(final Shift? shift) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final storeId = shift?.storeId ?? _currentStoreId;
      final key = _cachedShiftKeyFor(storeId);
      if (shift == null || !shift.isOpen) {
        await prefs.remove(key);
        if (storeId == null) {
          await prefs.remove('${_cachedShiftKeyPrefix}_${_userId ?? 0}');
        }
      } else {
        await prefs.setString(key, jsonEncode(shift.toJson()));
      }
    } catch (_) {}
  }

  Future<Shift?> _loadCachedShift() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final storeId = _currentStoreId;
      final raw = prefs.getString(_cachedShiftKeyFor(storeId));
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final shift = Shift.fromJson(Map<String, dynamic>.from(decoded));
      if (!shift.isOpen) return null;
      if (storeId != null && shift.storeId != null && shift.storeId != storeId) {
        return null;
      }
      return shift;
    } catch (_) {
      return null;
    }
  }

  Future<void> loadCurrentShift() async {
    if (_isOfflineSession?.call() ?? false) {
      final cached = await _loadCachedShift();
      state = ShiftState(
        isShiftOpen: cached != null && cached.status.toUpperCase() == 'OPEN',
        currentShift: cached,
      );
      return;
    }
    try {
      // The open shift, or the register's shift waiting for a manager.
      final current = await service.getActiveShift();
      state = ShiftState(
        isShiftOpen: current != null && current.status.toUpperCase() == 'OPEN',
        currentShift: current,
      );
      unawaited(_saveCachedShift(current));
    } on NetworkUnavailableException {
      final cached = await _loadCachedShift();
      state = ShiftState(
        isShiftOpen: cached != null && cached.status.toUpperCase() == 'OPEN',
        currentShift: cached,
      );
    } on ApiException catch (e) {
      if (e.statusCode == 401 && (_isOfflineSession?.call() ?? false)) {
        final cached = await _loadCachedShift();
        state = ShiftState(
          isShiftOpen: cached != null && cached.status.toUpperCase() == 'OPEN',
          currentShift: cached,
        );
      } else {
        state = ShiftState(isShiftOpen: false, currentShift: null);
      }
    } catch (_) {
      state = ShiftState(isShiftOpen: false, currentShift: null);
    }
  }

  /// Open a new shift with optional opening float.
  Future<void> openShift({double openingFloat = 0.0, int? storeId}) async {
    final newShift = await service.openShiftInStore(openingFloat, storeId: storeId);
    state = ShiftState(isShiftOpen: true, currentShift: newShift);
    unawaited(_saveCachedShift(newShift));
  }

  /// Close the current shift with the cash the cashier counted. The count is
  /// always explicit - there is no default - and the server decides whether the
  /// result is CLOSED or PENDING_APPROVAL (the returned shift says which).
  Future<Shift?> closeShift({required double closingCash}) async {
    final current = state.currentShift;
    if (current == null) return null;
    final closed = await service.closeShift(current.id, closingCash);
    state = ShiftState(
      isShiftOpen: closed.status.toUpperCase() == 'OPEN',
      currentShift: closed,
    );
    unawaited(_saveCachedShift(closed));
    return closed;
  }

  /// Manager force-close of the shown shift. Sent exactly once: on any failure nothing is retried - the shift is
  /// re-read so the screen shows what it really is now (closed meanwhile, pending, still open), then the error
  /// is rethrown for the screen to explain. The credentials are passed through, never stored.
  Future<Shift?> forceCloseShift({
    required double closingCash,
    required String managerEmail,
    required String managerPassword,
    required String reason,
  }) async {
    final current = state.currentShift;
    if (current == null) return null;
    try {
      final closed = await service.forceCloseShift(current.id, closingCash,
          managerEmail: managerEmail, managerPassword: managerPassword, reason: reason);
      state = ShiftState(
        isShiftOpen: closed.status.toUpperCase() == 'OPEN',
        currentShift: closed,
      );
      unawaited(_saveCachedShift(closed));
      return closed;
    } catch (_) {
      try {
        final now = await service.getActiveShift();
        state = ShiftState(
          isShiftOpen: now != null && now.status.toUpperCase() == 'OPEN',
          currentShift: now,
        );
        unawaited(_saveCachedShift(now));
      } catch (_) {/* keep what is shown; the pull-to-refresh button re-reads */}
      rethrow;
    }
  }

  /// Server-side preview of a count (expected, variance, needs approval).
  Future<Map<String, dynamic>> previewClose(double closingCash) async {
    final current = state.currentShift;
    if (current == null) return const {};
    return service.previewClose(current.id, closingCash);
  }

  Future<Map<String, dynamic>> getClosePrecheck() async {
    final current = state.currentShift;
    if (current == null) return const {};
    return service.getClosePrecheck(current.id);
  }
}

final StateNotifierProvider<ShiftNotifier, ShiftState> shiftProvider =
    StateNotifierProvider<ShiftNotifier, ShiftState>((final ref) {
  final userId = ref.watch(sessionUserIdProvider);
  final ShiftService service = ref.watch(shiftServiceProvider);
  final notifier = ShiftNotifier(
    service,
    userId: userId,
    storeIdReader: () => ref.read(activeStoreIdProvider),
    isOfflineSession: () => ref.read(authProvider.notifier).isOfflineSession,
  );
  ref.listen<int?>(activeStoreIdProvider, (prev, next) {
    if (next != null && prev != next) {
      unawaited(notifier.loadCurrentShift());
    }
  });
  return notifier;
});

/// State for the Shift History screen.
class ShiftHistoryState {
  final bool loading;
  final String? error;
  final List<Shift> shifts;

  ShiftHistoryState({
    required this.loading,
    this.error,
    required this.shifts,
  });

  factory ShiftHistoryState.initial() =>
      ShiftHistoryState(loading: false, shifts: const []);

  ShiftHistoryState copyWith({
    bool? loading,
    String? error,
    List<Shift>? shifts,
    bool clearError = false,
  }) {
    return ShiftHistoryState(
      loading: loading ?? this.loading,
      error: clearError ? null : error ?? this.error,
      shifts: shifts ?? this.shifts,
    );
  }
}

class ShiftHistoryNotifier extends StateNotifier<ShiftHistoryState> {
  final ShiftService service;
  ShiftHistoryNotifier(this.service) : super(ShiftHistoryState.initial());

  Future<void> loadHistory() async {
    state = state.copyWith(loading: true, clearError: true);
    try {
      // Sorts a copy — the list `service.getShiftHistory()` returns isn't
      // guaranteed to be growable/mutable.
      final shifts = [...await service.getShiftHistory()]
        ..sort((a, b) => b.startTime.compareTo(a.startTime));
      state = state.copyWith(loading: false, shifts: shifts, clearError: true);
    } catch (e) {
      state = state.copyWith(loading: false, error: e.toString());
    }
  }
}

final StateNotifierProvider<ShiftHistoryNotifier, ShiftHistoryState>
    shiftHistoryProvider =
    StateNotifierProvider<ShiftHistoryNotifier, ShiftHistoryState>(
        (final ref) {
  ref.watch(sessionUserIdProvider);
  final ShiftService service = ref.watch(shiftServiceProvider);
  return ShiftHistoryNotifier(service);
});


/// State of the manager's "waiting for approval" list.
class PendingApprovalState {
  const PendingApprovalState({
    this.shifts = const <Shift>[],
    this.loading = false,
    this.busyShiftId,
    this.error,
  });

  final List<Shift> shifts;
  final bool loading;

  /// The shift a decision is being sent for: its buttons are disabled meanwhile.
  final int? busyShiftId;
  final String? error;

  PendingApprovalState copyWith({
    List<Shift>? shifts,
    bool? loading,
    int? busyShiftId,
    bool clearBusy = false,
    String? error,
    bool clearError = false,
  }) =>
      PendingApprovalState(
        shifts: shifts ?? this.shifts,
        loading: loading ?? this.loading,
        busyShiftId: clearBusy ? null : (busyShiftId ?? this.busyShiftId),
        error: clearError ? null : (error ?? this.error),
      );
}

class PendingApprovalNotifier extends StateNotifier<PendingApprovalState> {
  PendingApprovalNotifier(this.service) : super(const PendingApprovalState());
  final ShiftService service;

  Future<void> load() async {
    state = state.copyWith(loading: true, clearError: true);
    try {
      final list = await service.getPendingApproval();
      if (!mounted) return;
      state = state.copyWith(shifts: list, loading: false);
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(loading: false, error: e.toString());
    }
  }

  /// Approve, then reload what is still waiting. Returns null on success, else the backend's message.
  Future<String?> approve(int shiftId,
      {required String managerEmail, required String password, String? note}) =>
      _decide(shiftId, () => service.approveShift(shiftId,
          managerEmail: managerEmail, password: password, note: note));

  Future<String?> reject(int shiftId,
      {required String managerEmail, required String password, required String reason}) =>
      _decide(shiftId, () => service.rejectShift(shiftId,
          managerEmail: managerEmail, password: password, reason: reason));

  Future<String?> _decide(int shiftId, Future<Shift> Function() call) async {
    if (state.busyShiftId != null) return 'busy'; // one decision at a time
    state = state.copyWith(busyShiftId: shiftId, clearError: true);
    try {
      await call();
      if (!mounted) return null;
      state = state.copyWith(clearBusy: true);
      await load();
      return null;
    } catch (e) {
      if (!mounted) return e.toString();
      state = state.copyWith(clearBusy: true);
      // The shift may have been decided elsewhere meanwhile: show what is really waiting.
      await load();
      return e.toString();
    }
  }
}

final StateNotifierProvider<PendingApprovalNotifier, PendingApprovalState>
    pendingApprovalProvider =
    StateNotifierProvider<PendingApprovalNotifier, PendingApprovalState>((final ref) {
  ref.watch(sessionUserIdProvider);
  return PendingApprovalNotifier(ref.watch(shiftServiceProvider));
});
