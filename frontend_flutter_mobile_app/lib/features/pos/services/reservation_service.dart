import '../../../core/services/store_scoped_reads.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../models/reservation_models.dart';

/// Talks to the backend's `/api/pos/reservations` endpoints
/// (see ReservationController.java). Staff-only — reservations are always
/// entered by whoever answered the phone, never submitted by a customer.
abstract class ReservationService {
  final ApiService api;
  ReservationService(this.api);

  /// [scope]: "today" | "upcoming" | null (all). [status]: e.g. "CONFIRMED".
  Future<List<Reservation>> list({
    String? status,
    String? scope,
    String? search,
  });

  Future<Reservation> getById(int id);

  Future<Reservation> create({
    required int tableId,
    required String customerName,
    required String customerPhone,
    required String reservationDate,
    required String reservationTime,
    required int guestCount,
    String? notes,
  });

  Future<Reservation> arrive(int id);
  Future<Reservation> seat(int id);
  Future<Reservation> complete(int id);
  Future<Reservation> cancel(int id);
  Future<Reservation> markNoShow(int id);
}

class ApiReservationService extends ReservationService {
  ApiReservationService(super.api);

  static const String _base = '/api/pos/reservations';

  @override
  Future<List<Reservation>> list({
    String? status,
    String? scope,
    String? search,
  }) async {
    final response = await api.get<List<dynamic>>(
      _base,
      queryParameters: {
        if (status != null) 'status': status,
        if (scope != null) 'scope': scope,
        if (search != null && search.isNotEmpty) 'search': search,
      },
    );
    return response
        .map((e) => Reservation.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<Reservation> getById(int id) async {
    final response = await api.get<Map<String, dynamic>>('$_base/$id');
    return Reservation.fromJson(response);
  }

  @override
  Future<Reservation> create({
    required int tableId,
    required String customerName,
    required String customerPhone,
    required String reservationDate,
    required String reservationTime,
    required int guestCount,
    String? notes,
  }) async {
    final response = await api.post<Map<String, dynamic>>(
      _base,
      data: {
        'tableId': tableId,
        'customerName': customerName,
        'customerPhone': customerPhone,
        'reservationDate': reservationDate,
        'reservationTime': reservationTime,
        'guestCount': guestCount,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
        // the table's store wins on the server; this names the store the app is working in for a table that has none
        if (StoreScopedReads.currentStoreId != null) 'storeId': StoreScopedReads.currentStoreId,
      },
    );
    return Reservation.fromJson(response);
  }

  @override
  Future<Reservation> arrive(int id) => _action(id, 'arrive');

  @override
  Future<Reservation> seat(int id) => _action(id, 'seat');

  @override
  Future<Reservation> complete(int id) => _action(id, 'complete');

  @override
  Future<Reservation> cancel(int id) => _action(id, 'cancel');

  @override
  Future<Reservation> markNoShow(int id) => _action(id, 'no-show');

  Future<Reservation> _action(int id, String action) async {
    final response = await api.post<Map<String, dynamic>>('$_base/$id/$action');
    return Reservation.fromJson(response);
  }
}

final Provider<ReservationService> reservationServiceProvider =
    Provider<ReservationService>((final ref) {
      final ApiService api = ref.read(apiServiceProvider);
      return ApiReservationService(api);
    });
