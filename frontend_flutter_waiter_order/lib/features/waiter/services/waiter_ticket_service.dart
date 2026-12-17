import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../models/waiter_ticket.dart';

/// Reads the waiter's order-ticket list, combining two backend sources
/// into one unified pipeline (see `WaiterTicket`'s doc comment):
///
/// - `GET /api/pos/sales/awaiting-kitchen` — open orders with no kitchen
///   ticket yet: `SUBMITTED` (waiting for staff to accept) or `ACCEPTED` (an
///   instant ago; in practice this backend creates the kitchen ticket in the
///   same transaction as accepting, so that bucket is typically empty — it is
///   kept correct rather than dropped). The backend already leaves out an
///   order that has a ticket (whose `acceptanceStatus` stays `ACCEPTED`
///   forever), so nothing here has to match sales against tickets. Few and
///   short-lived, so this is one unpaged call.
/// - `GET /api/pos/kitchen-tickets` — orders already in the kitchen's
///   WAITING/COOKING/FINISHED pipeline, or delivered (`CUSTOMER_RECEIVED`).
///   Delivered tickets pile up without bound, so this is read a page at a
///   time (tickets still in play first, oldest on top; delivered ones after,
///   newest first).
class WaiterTicketService {
  WaiterTicketService(this._apiService);
  final ApiService _apiService;

  /// Every kitchen status the list shows — CANCELLED is not one of them.
  static const kitchenStatuses = [
    'WAITING',
    'COOKING',
    'FINISHED',
    'CUSTOMER_RECEIVED',
  ];

  /// Open orders with no kitchen ticket yet — [WaiterTicketStatus.submitted]
  /// and [WaiterTicketStatus.accepted] rows.
  Future<List<WaiterTicket>> listAwaitingKitchen() async {
    final data = await _apiService.get<List<dynamic>>(
      '/api/pos/sales/awaiting-kitchen',
    );
    return data
        .cast<Map<String, dynamic>>()
        .map(WaiterTicket.fromSaleJson)
        .toList();
  }

  /// One page of kitchen tickets in [statuses], in the backend's list order.
  /// The endpoint answers with a plain list, so a page shorter than [size]
  /// is how the caller knows it reached the end.
  Future<List<WaiterTicket>> listKitchenTickets({
    required final List<String> statuses,
    final int page = 0,
    final int size = 20,
  }) async {
    final data = await _apiService.get<List<dynamic>>(
      '/api/pos/kitchen-tickets',
      queryParameters: <String, dynamic>{
        'status': statuses,
        'page': page,
        'size': size,
      },
    );
    return data
        .cast<Map<String, dynamic>>()
        .map(WaiterTicket.fromKitchenTicketJson)
        .toList();
  }

  /// FINISHED -> CUSTOMER_RECEIVED. Backend rejects (400) if the ticket
  /// isn't currently FINISHED — see `KitchenTicketService#markCustomerReceived`.
  Future<WaiterTicket> markCustomerReceived(final int kitchenTicketId) async {
    final data = await _apiService.post<Map<String, dynamic>>(
      '/api/pos/kitchen-tickets/$kitchenTicketId/customer-received',
    );
    return WaiterTicket.fromKitchenTicketJson(data);
  }
}

final Provider<WaiterTicketService> waiterTicketServiceProvider =
    Provider<WaiterTicketService>(
        (final Ref ref) => WaiterTicketService(ref.watch(apiServiceProvider)));
