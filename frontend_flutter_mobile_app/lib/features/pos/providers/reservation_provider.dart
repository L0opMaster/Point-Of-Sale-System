import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/reservation_models.dart';
import '../services/reservation_service.dart';

/// State for the reservation list — mirrors HeldTicketState's shape.
class ReservationState {
  final bool loading;
  final String? error;
  final List<Reservation> reservations;

  ReservationState({
    required this.loading,
    this.error,
    required this.reservations,
  });

  factory ReservationState.initial() =>
      ReservationState(loading: false, reservations: []);

  ReservationState copyWith({
    bool? loading,
    String? error,
    List<Reservation>? reservations,
  }) {
    return ReservationState(
      loading: loading ?? this.loading,
      error: error,
      reservations: reservations ?? this.reservations,
    );
  }
}

class ReservationNotifier extends StateNotifier<ReservationState> {
  final ReservationService service;

  ReservationNotifier(this.service) : super(ReservationState.initial());

  Future<void> load({String? status, String? scope, String? search}) async {
    state = state.copyWith(loading: true, error: null);
    try {
      final reservations = await service.list(
        status: status,
        scope: scope,
        search: search,
      );
      state = state.copyWith(loading: false, reservations: reservations);
    } catch (e) {
      state = state.copyWith(loading: false, error: e.toString());
    }
  }

  /// Runs [action] against the backend, then reloads the list with
  /// [status]/[scope]/[search] so the UI reflects the new state. Returns
  /// true on success so callers can show a confirmation and pop, false
  /// (with `state.error` set) on failure so callers can show it inline.
  Future<bool> _runAction(
    Future<Reservation> Function() action, {
    String? status,
    String? scope,
    String? search,
  }) async {
    try {
      await action();
      await load(status: status, scope: scope, search: search);
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  Future<Reservation> create({
    required int tableId,
    required String customerName,
    required String customerPhone,
    required String reservationDate,
    required String reservationTime,
    required int guestCount,
    String? notes,
  }) {
    return service.create(
      tableId: tableId,
      customerName: customerName,
      customerPhone: customerPhone,
      reservationDate: reservationDate,
      reservationTime: reservationTime,
      guestCount: guestCount,
      notes: notes,
    );
  }

  Future<bool> arrive(int id) => _runAction(() => service.arrive(id));
  Future<bool> seat(int id) => _runAction(() => service.seat(id));
  Future<bool> complete(int id) => _runAction(() => service.complete(id));
  Future<bool> cancel(int id) => _runAction(() => service.cancel(id));
  Future<bool> markNoShow(int id) => _runAction(() => service.markNoShow(id));
}

final reservationProvider =
    StateNotifierProvider<ReservationNotifier, ReservationState>((ref) {
      final service = ref.read(reservationServiceProvider);
      return ReservationNotifier(service);
    });
