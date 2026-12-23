import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../models/kitchen_ticket.dart';

/// Fetches full kitchen ticket details (table, order number, items,
/// quantities, modifiers) from the backend. The `/ws/qr-orders` broadcast
/// only carries ids/status (see `kitchen_ticket_events_client.dart`), so a
/// `KITCHEN_TICKET_CREATED` event is hydrated with a call here before it's
/// shown.
///
/// What the signed-in kitchen account needs on the server: `DINING_KITCHEN_VIEW`
/// to read tickets and `DINING_KITCHEN_OPERATE` to start cooking and finish a
/// ticket. (`DINING_KITCHEN_DELIVER`, "customer received", is the waiter app's
/// action, not this display's.) This app makes no permission decision of its
/// own: the server answers 403 to an account without them.
class KitchenTicketService {
  KitchenTicketService(this._apiService);
  final ApiService _apiService;

  /// `GET /api/pos/kitchen-tickets/{id}` — needs `DINING_KITCHEN_VIEW` (or any
  /// other kitchen right: `DINING_KITCHEN_SEND`, `_OPERATE`, `_CANCEL` or
  /// `_DELIVER`), see `KitchenTicketController` on the backend. The legacy
  /// `POS_SALE` / `KITCHEN_OPERATE` names are no longer accepted.
  Future<KitchenTicket> getById(final int kitchenTicketId) async {
    return _apiService.get<KitchenTicket>(
      '/api/pos/kitchen-tickets/$kitchenTicketId',
      fromJson: (final data) =>
          KitchenTicket.fromJson(data! as Map<String, dynamic>),
    );
  }

  /// `GET /api/pos/kitchen-tickets?status=...` — the catch-up counterpart to
  /// the live `/ws/qr-orders` feed: a ticket created while this display was
  /// closed or disconnected never fires `KITCHEN_TICKET_CREATED` for it (no
  /// replay — see `QrOrderBroadcastService`'s class doc comment on the
  /// backend), so without this it would simply never appear here (and never
  /// get printed — see `kitchen_tickets_provider.dart`'s `_printTicket`)
  /// until it happened to change status while the display *was* connected.
  /// Called with `['WAITING', 'COOKING']` once the socket (re)connects — see
  /// `kitchen_tickets_provider.dart`. Needs `DINING_KITCHEN_VIEW` (or any other
  /// kitchen right).
  Future<List<KitchenTicket>> list({final List<String>? status}) async {
    return _apiService.get<List<KitchenTicket>>(
      '/api/pos/kitchen-tickets',
      queryParameters: status == null ? null : {'status': status},
      fromJson: (final data) => (data! as List<dynamic>)
          .map((final item) => KitchenTicket.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
  }

  /// `POST /api/pos/kitchen-tickets/{id}/start-cooking` — needs
  /// `DINING_KITCHEN_OPERATE`. WAITING -> COOKING (see
  /// `KitchenTicketService#startCooking` on the backend). That call, inside
  /// the same request, also persists the new status and
  /// broadcasts `KITCHEN_STATUS_CHANGED` over `/ws/qr-orders` — the same
  /// feed the POS app is already connected to, so this one call is both
  /// "call the backend status API" and "publish the updated status".
  /// Returns the updated ticket.
  Future<KitchenTicket> startCooking(final int kitchenTicketId) async {
    return _apiService.post<KitchenTicket>(
      '/api/pos/kitchen-tickets/$kitchenTicketId/start-cooking',
      fromJson: (final data) =>
          KitchenTicket.fromJson(data! as Map<String, dynamic>),
    );
  }

  /// `POST /api/pos/kitchen-tickets/{id}/finish` — needs
  /// `DINING_KITCHEN_OPERATE`. COOKING -> FINISHED.
  /// Same shape as [startCooking]: persists the status and broadcasts
  /// `KITCHEN_STATUS_CHANGED` in one call. The backend rejects this with an
  /// error (see `KitchenTicketService#finish`'s `requireStatus(ticket,
  /// "COOKING", "finish")` on the backend) if the ticket isn't currently
  /// COOKING — this app also only ever offers the action on a COOKING
  /// ticket in the first place (see `kitchen_status_column.dart`), so that
  /// guard is defense in depth, not the primary prevention.
  Future<KitchenTicket> finish(final int kitchenTicketId) async {
    return _apiService.post<KitchenTicket>(
      '/api/pos/kitchen-tickets/$kitchenTicketId/finish',
      fromJson: (final data) =>
          KitchenTicket.fromJson(data! as Map<String, dynamic>),
    );
  }
}

final Provider<KitchenTicketService> kitchenTicketServiceProvider =
    Provider<KitchenTicketService>(
        (final Ref ref) => KitchenTicketService(ref.watch(apiServiceProvider)));
