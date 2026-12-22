import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../models/dining_session_models.dart';
import '../services/dining_session_service.dart';

/// State for the open-dining-sessions list — mirrors `HeldTicketState`'s/
/// `ReservationState`'s shape.
class DiningSessionsState {
  final bool loading;
  final String? error;
  final List<DiningSession> sessions;

  DiningSessionsState({
    required this.loading,
    this.error,
    required this.sessions,
  });

  factory DiningSessionsState.initial() =>
      DiningSessionsState(loading: false, sessions: []);

  DiningSessionsState copyWith({
    bool? loading,
    String? error,
    List<DiningSession>? sessions,
  }) {
    return DiningSessionsState(
      loading: loading ?? this.loading,
      error: error,
      sessions: sessions ?? this.sessions,
    );
  }
}

/// Notifier over the open dining sessions list, plus the two session-level
/// settlement actions (pay / credit a whole table's open bill). Both
/// settlement methods reload the list on success so a closed session drops
/// out of it immediately — callers never need to remember to refresh
/// separately.
class DiningSessionsNotifier extends StateNotifier<DiningSessionsState> {
  final DiningSessionService service;

  DiningSessionsNotifier(this.service) : super(DiningSessionsState.initial());

  /// Loads every table's currently open, payable dining session — see
  /// [DiningSessionService.listOpen].
  Future<void> loadOpenSessions() async {
    state = state.copyWith(loading: true, error: null);
    try {
      final sessions = await service.listOpen();
      state = state.copyWith(loading: false, sessions: sessions);
    } catch (e) {
      state = state.copyWith(loading: false, error: e.toString());
    }
  }

  /// Pays [sessionId]'s whole open bill — see [DiningSessionService.payOpenBill].
  /// Reloads the session list on success (the paid-off session, now CLOSED,
  /// drops out of it). Rethrows on failure so the caller (the payment
  /// screen) can show its own error/retry UI, same as a per-Sale payment
  /// failure would.
  Future<SessionBillReceipt> payOpenBill(
    int sessionId,
    List<Map<String, dynamic>> payments, {
    int? customerId,
    int? redeemedRewardId,
  }) async {
    final receipt = await service.payOpenBill(
      sessionId,
      payments,
      customerId: customerId,
      redeemedRewardId: redeemedRewardId,
    );
    await loadOpenSessions();
    return receipt;
  }

  /// Converts [sessionId]'s whole open bill to customer credit — see
  /// [DiningSessionService.creditOpenBill]. Reloads the session list on
  /// success, same as [payOpenBill].
  Future<SessionCreditReceipt> creditOpenBill(
    int sessionId, {
    required int customerId,
    String? dueDate,
    String? expiresAt,
    String? notes,
  }) async {
    final receipt = await service.creditOpenBill(
      sessionId,
      customerId: customerId,
      dueDate: dueDate,
      expiresAt: expiresAt,
      notes: notes,
    );
    await loadOpenSessions();
    return receipt;
  }

  /// Pays several tables' open bills together — see
  /// [DiningSessionService.payCombined]. Reloads the session list on
  /// success, same as [payOpenBill]/[creditOpenBill] — every paid-off
  /// session drops out of it in one refresh.
  Future<CombinedBillReceipt> payCombined(
    List<int> sessionIds,
    List<Map<String, dynamic>> payments, {
    int? customerId,
    int? redeemedRewardId,
  }) async {
    final receipt = await service.payCombined(
      sessionIds,
      payments,
      customerId: customerId,
      redeemedRewardId: redeemedRewardId,
    );
    await loadOpenSessions();
    return receipt;
  }

  /// Converts several tables' open bills to one combined customer credit —
  /// see [DiningSessionService.creditCombined]. Reloads the session list on
  /// success, same as [payCombined]/[creditOpenBill].
  Future<CombinedBillCreditReceipt> creditCombined(
    List<int> sessionIds, {
    required int customerId,
    String? dueDate,
    String? expiresAt,
    String? notes,
  }) async {
    final receipt = await service.creditCombined(
      sessionIds,
      customerId: customerId,
      dueDate: dueDate,
      expiresAt: expiresAt,
      notes: notes,
    );
    await loadOpenSessions();
    return receipt;
  }
}

final diningSessionsProvider =
    StateNotifierProvider<DiningSessionsNotifier, DiningSessionsState>((ref) {
  ref.watch(currentUserProvider.select((u) => u?.id));
  ref.watch(activeStoreIdProvider);
  final service = ref.read(diningSessionServiceProvider);
  return DiningSessionsNotifier(service);
});
