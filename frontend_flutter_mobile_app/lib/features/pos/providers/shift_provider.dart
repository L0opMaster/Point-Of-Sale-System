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
  }) : _userId = userId,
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
      final isOpen = shift != null && shift.status.toUpperCase() == 'OPEN';
      final storeId = shift?.storeId ?? _currentStoreId;
      final key = _cachedShiftKeyFor(storeId);
      if (!isOpen) {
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
      if (shift.status.toUpperCase() != 'OPEN') return null;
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
      state = cached != null
          ? ShiftState(isShiftOpen: true, currentShift: cached)
          : ShiftState(isShiftOpen: false, currentShift: null);
      return;
    }
    try {
      final current = await service.getCurrentShift();
      state = ShiftState(
        isShiftOpen: current != null && current.status.toUpperCase() == 'OPEN',
        currentShift: current,
      );
      unawaited(_saveCachedShift(current));
    } on NetworkUnavailableException {
      final cached = await _loadCachedShift();
      if (cached != null) {
        state = ShiftState(isShiftOpen: true, currentShift: cached);
      } else {
        state = ShiftState(isShiftOpen: false, currentShift: null);
      }
    } on ApiException catch (e) {
      if (e.statusCode == 401 && (_isOfflineSession?.call() ?? false)) {
        final cached = await _loadCachedShift();
        state = cached != null
            ? ShiftState(isShiftOpen: true, currentShift: cached)
            : ShiftState(isShiftOpen: false, currentShift: null);
      } else {
        state = ShiftState(isShiftOpen: false, currentShift: null);
      }
    } catch (_) {
      state = ShiftState(isShiftOpen: false, currentShift: null);
    }
  }

  /// Open a new shift with optional opening float.
  Future<void> openShift({
    double openingFloat = 0.0,
    required int storeId,
  }) async {
    final newShift = await service.openShift(openingFloat, storeId: storeId);
    state = ShiftState(isShiftOpen: true, currentShift: newShift);
    unawaited(_saveCachedShift(newShift));
  }

  /// Close the current shift.
  Future<void> closeShift({double? closingCash}) async {
    if (state.currentShift != null) {
      final closed = await service.closeShift(
        state.currentShift!.id,
        closingCash ?? state.currentShift!.openingFloat,
      );
      state = ShiftState(isShiftOpen: false, currentShift: closed);
      unawaited(_saveCachedShift(closed));
    }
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
        storeIdReader: () => ref.read(selectedStoreIdProvider),
        isOfflineSession: () => ref.read(authProvider.notifier).isOfflineSession,
      );
      ref.listen<int?>(selectedStoreIdProvider, (prev, next) {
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

  ShiftHistoryState({required this.loading, this.error, required this.shifts});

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
    StateNotifierProvider<ShiftHistoryNotifier, ShiftHistoryState>((final ref) {
      ref.watch(sessionUserIdProvider);
      final ShiftService service = ref.watch(shiftServiceProvider);
      return ShiftHistoryNotifier(service);
    });
