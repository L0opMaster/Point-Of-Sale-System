import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/connectivity_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/approval_coordinator.dart';
import '../models/cart_models.dart';
import '../models/table_models.dart';
import 'bill_print_status_provider.dart';
import 'cart_provider.dart';
import 'dining_session_provider.dart';
import '../services/held_ticket_service.dart';
import 'table_selection_provider.dart';

/// State for the held ticket list and selection.
class HeldTicketState {
  final bool loading;
  final String? error;
  final List<HeldOrder> tickets;
  final HeldOrder? selected;

  /// Tickets currently checked out `in_progress` on this or another
  /// terminal — the ones [tickets] deliberately excludes (see
  /// [HeldTicketNotifier.loadHeldTickets]). Only meant to be surfaced to a
  /// manager/admin as candidates for [HeldTicketNotifier.releaseInProgressTicket]
  /// when the terminal that resumed one disappeared without ever putting it
  /// back on hold, paying it, or clearing it.
  final List<HeldOrder> inProgressTickets;

  HeldTicketState({
    required this.loading,
    this.error,
    required this.tickets,
    this.selected,
    this.inProgressTickets = const [],
  });

  factory HeldTicketState.initial() => HeldTicketState(
    loading: false,
    tickets: [],
    error: null,
    selected: null,
    inProgressTickets: const [],
  );

  HeldTicketState copyWith({
    bool? loading,
    String? error,
    List<HeldOrder>? tickets,
    HeldOrder? selected,
    List<HeldOrder>? inProgressTickets,
  }) {
    return HeldTicketState(
      loading: loading ?? this.loading,
      error: error ?? this.error,
      tickets: tickets ?? this.tickets,
      selected: selected ?? this.selected,
      inProgressTickets: inProgressTickets ?? this.inProgressTickets,
    );
  }
}

/// Notifier that manipulates the held ticket data.
class HeldTicketNotifier extends StateNotifier<HeldTicketState> {
  final HeldTicketService service;
  final Ref ref;

  HeldTicketNotifier(this.service, this.ref) : super(HeldTicketState.initial());

  /// Status used to mark a ticket as "checked out" into someone's active
  /// cart (see [restoreTicket]) — an open status recognized by the backend
  /// (`HeldTicketService.OPEN_STATUSES`), so the ticket stays updatable via
  /// its id, but hidden from [loadHeldTickets] on every terminal until it's
  /// either put back on hold ([cancelResume]) or re-held/paid.
  static const String _inProgressStatus = 'in_progress';

  /// Load the held tickets from backend, excluding ones currently checked
  /// out into an active cart (status [_inProgressStatus]) on this or any
  /// other terminal from the normal [HeldTicketState.tickets] list — those
  /// are instead captured separately in [HeldTicketState.inProgressTickets]
  /// (same fetch, no extra request) so a manager/admin view can offer to
  /// [releaseInProgressTicket] one that's been abandoned mid-resume.
  int _loadId = 0;

  Future<void> loadHeldTickets() async {
    // Several screens trigger a load around a payment; only the most recently
    // started one may write its result, so a slow, older response can't
    // overwrite a newer list (e.g. bring a just-paid ticket back).
    final loadId = ++_loadId;
    if (state.tickets.isEmpty) {
      try {
        final cached = await service.readCachedHeldTickets();
        if (loadId == _loadId && cached.isNotEmpty) {
          final cachedTickets = cached
              .map(HeldOrder.fromJson)
              .where((t) => t.status.toLowerCase() != _inProgressStatus)
              .toList();
          if (cachedTickets.isNotEmpty) {
            state = state.copyWith(tickets: cachedTickets, error: null);
          }
        }
      } catch (_) {}
    }
    state = state.copyWith(loading: true, error: null);
    try {
      final raw = await service.fetchHeldTickets();
      if (loadId != _loadId) return;
      final all = raw.map(HeldOrder.fromJson);
      final tickets = all
          .where((t) => t.status.toLowerCase() != _inProgressStatus)
          .toList();
      final inProgress = all
          .where((t) => t.status.toLowerCase() == _inProgressStatus)
          .toList();
      state = state.copyWith(
        loading: false,
        tickets: tickets,
        inProgressTickets: inProgress,
      );
    } catch (e) {
      if (loadId != _loadId) return;
      state = state.copyWith(loading: false, error: e.toString());
    }
  }

  /// Hold the current cart items, creating a ticket entry — or, when
  /// [ticketId] is given (resuming an existing ticket), updating that same
  /// ticket in place so its id/code/number never change across a
  /// resume-then-hold cycle. Returns the ticket's backend id (used by
  /// callers to bind the waiting number to it via
  /// `WaitingNumberService.bindToOrder`), or null on failure.
  Future<int?> holdCurrentCart(List<CartItem> items, {int? ticketId}) async {
    try {
      final data = {
        if (ticketId != null) 'id': ticketId.toString(),
        'status': 'open',
        'cart': items.map((e) => e.toHeldTicketJson()).toList(),
        'invoiceDiscount': ref.read(cartProvider).discountAmount,
        // The cart's own order type (the Dine In / Takeaway / Delivery chip
        // in the cart panel). Sent on every hold so a ticket held with no
        // table still carries it — otherwise the ticket had no order type
        // at all, and its bill/receipt printed no order-type row.
        'orderMode': ref.read(cartProvider).orderMode.backendValue,
        'createdAt': DateTime.now().toIso8601String(),
      };
      // if a table is selected, include its info in the held ticket
      final table = ref.read(tableSelectionProvider);
      if (table != null) {
        data['tableName'] = table.tableNumber;
      }
      final discountReason = ref.read(cartProvider).discountReason;
      if (discountReason != null) {
        data['discountReason'] = discountReason;
      }
      // Without this, HeldTicketService#upsert's `else sale.setCustomer(null)`
      // branch fires on every hold (customerId absent == null), silently
      // wiping out whatever customer was picked on the cart before Hold was
      // tapped — the ticket's Sale row ends up with no customer at all, so
      // loyalty can never work later no matter what the payment screen does.
      final customerId = ref.read(cartProvider).customerId;
      if (customerId != null) {
        data['customerId'] = customerId;
      }
      // Holding is not a way round the discount limit: a discount that is above the store's limit (or that the user may not give
      // at all) is approved by a manager at hold time, even in AUDIT mode. The server decides what it accepts; it asks again
      // with a 403 for anything the app did not foresee.
      final invoiceDiscount = ref.read(cartProvider).discountAmount;
      final gross = items.fold<double>(0, (sum, e) => sum + e.unitPrice * e.qty);
      final needsApproval = ApprovalRules.discountNeedsApproval(
        ref.read(currentUserProvider),
        ref.read(storePolicyProvider),
        ApprovalRules.round2(invoiceDiscount),
        ApprovalRules.round2(gross),
      );
      if (needsApproval &&
          invoiceDiscount > _alreadyApprovedDiscount(ticketId) &&
          !kIsWeb &&
          !ref.read(connectivityStatusProvider).online) {
        throw ApiException(
          'Discount exceeds your offline limit. Connect to the internet for manager approval or lower the discount.',
        );
      }
      final Map<String, dynamic>? created = await ApprovalCoordinator.run<Map<String, dynamic>?>(
        (tokens) => service.holdTicket(
          ticketData: tokens.isEmpty ? data : {...data, 'approvalTokens': tokens},
        ),
        upfront: needsApproval && invoiceDiscount > _alreadyApprovedDiscount(ticketId)
            ? [
                ApprovalRequest(
                  actionType: 'DISCOUNT_OVER_LIMIT',
                  amount: ApprovalRules.round2(invoiceDiscount),
                ),
              ]
            : const [],
      );
      await loadHeldTickets();
      // The backend links the ticket to its table's dining session on this
      // save — reload the session list right away so the Tickets tab shows
      // "Table B1 · SESSION" instead of a plain ticket from a stale list.
      await ref.read(diningSessionsProvider.notifier).loadOpenSessions();
      // the sale is now held, not active — clear the working cart
      await ref.read(cartProvider.notifier).clear();
      // once a ticket is held, clear the current table selection so the table
      // appears free for new orders
      ref.read(tableSelectionProvider.notifier).select(null);
      final rawId = created?['id'];
      return rawId == null ? null : int.tryParse(rawId.toString());
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return null;
    }
  }

  /// The invoice discount the held ticket [ticketId] already carries (it was approved when it was first held): holding it again
  /// with the same or a lower discount asks nobody. 0 for a ticket that is not held yet.
  double _alreadyApprovedDiscount(int? ticketId) {
    if (ticketId == null) return 0;
    for (final t in state.tickets) {
      if (t.id == ticketId) return t.invoiceDiscount ?? 0;
    }
    return 0;
  }

  /// Ticket ids with a [restoreTicket] still in flight — a double-tap on the
  /// same ticket must not check it out twice.
  final Set<int> _restoring = <int>{};

  /// Restore selected ticket into the active cart. The ticket is kept (not
  /// voided) — it's marked [_inProgressStatus] so it drops out of the held
  /// list everywhere until the cashier either re-holds it (updates it in
  /// place, see [holdCurrentCart]), pays it (see cleanup in
  /// `payment_screen.dart`), or abandons the resume ([cancelResume]).
  Future<void> restoreTicket(HeldOrder ticket) async {
    if (!_restoring.add(ticket.id)) return;
    try {
      // The cart may already be mid-resume of a DIFFERENT ticket (e.g. the
      // cashier tapped Table 1's ticket, then — without hitting Hold or
      // Clear — tapped Table 2's ticket instead). Overwriting the cart
      // below would otherwise silently strand that first ticket
      // `in_progress` forever (see [_inProgressStatus]'s doc comment) —
      // put it back on hold first, same as [cancelResume] does for the
      // "Clear" button.
      final currentTicketId = ref.read(cartProvider).heldTicketId;
      if (currentTicketId != null && currentTicketId != ticket.id) {
        await cancelResume();
      }

      if (ticket.cartItems == null) {
        // Nothing to load into the cart — leave the ticket as-is rather
        // than hiding it as in-progress with no way back to it.
        state = state.copyWith(selected: ticket);
        return;
      }

      // Check the ticket out (mark it in_progress) BEFORE the cart is
      // populated below, never after. restoreItems() puts the items — and
      // an enabled Hold button — on screen immediately, then spends a
      // while syncing the cart to the backend (several sequential round
      // trips on the online cart service — negligible on localhost, seconds
      // on a real network). If the in_progress write came after that, a
      // cashier pressing Hold in the meantime would save the ticket back
      // to HOLD, and this late write would then overwrite it to
      // in_progress with the cart already cleared — stranding the ticket,
      // invisible in the held list (and its whole table session with it,
      // see groupHeldTicketsBySession) with no way back.
      try {
        await service.holdTicket(
          ticketData: {
            'id': ticket.id.toString(),
            'status': _inProgressStatus,
            'cart': ticket.cartItems!.map((e) => e.toHeldTicketJson()).toList(),
            'invoiceDiscount': ticket.invoiceDiscount ?? 0,
            if (ticket.discountReason != null)
              'discountReason': ticket.discountReason,
            if (ticket.table != null) 'tableName': ticket.table!.tableNumber,
            // Without this, HeldTicketService#upsert's `else
            // sale.setCustomer(null)` branch clears the ticket's customer the
            // instant it's resumed, even before the cashier touches anything.
            if (ticket.customerId != null) 'customerId': ticket.customerId,
          },
        );
      } catch (e) {
        // Non-fatal: the ticket loads into the cart regardless. Worst case
        // it's still visible (and editable) in the held list until the
        // cashier re-holds or pays it.
      }

      // Reuse the waiting number originally bound to this ticket (set
      // when it was first held via holdCurrentCart) instead of letting
      // the cart issue a new one — otherwise resuming an old ticket
      // always shows a higher number than it was held with.
      final waitingNumber = await ref
          .read(waitingNumberServiceProvider)
          .getNumberForOrder(ticket.id);
      final cartNotifier = ref.read(cartProvider.notifier);
      await cartNotifier.restoreItems(
        items: ticket.cartItems!,
        waitingNumber: waitingNumber,
        heldTicketId: ticket.id,
        tableId: ticket.table?.id,
        customerId: ticket.customerId,
        // Resolved to a fixed amount, not the original percent (if any) —
        // see HeldOrder.invoiceDiscount's doc comment.
        discount: ticket.invoiceDiscount,
        discountType: DiscountType.fixed,
        discountReason: ticket.discountReason,
        // Carry the ticket's own order type onto the working cart, so
        // re-holding it doesn't overwrite a takeaway/delivery ticket with
        // the cart's default Dine In.
        orderMode: ticket.orderMode,
      );

      // Mirror the ticket's table (or lack of one) into the current
      // selection too — restoreItems() above only updates cart.tableId
      // (used at checkout), this keeps the cart panel's table chip in sync
      // instead of showing a stale table left over from a previous ticket.
      ref.read(tableSelectionProvider.notifier).select(ticket.table);
      state = state.copyWith(selected: ticket);
      await loadHeldTickets();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    } finally {
      _restoring.remove(ticket.id);
    }
  }

  /// Abandons an in-progress resume (e.g. the cashier hit "Clear" instead
  /// of re-holding or charging): puts the ticket back on hold — unchanged —
  /// so it reappears in the held list, then clears the working cart. Safe
  /// to call even when the cart wasn't resumed from a ticket.
  Future<void> cancelResume() async {
    final cartState = ref.read(cartProvider);
    final ticketId = cartState.heldTicketId;
    if (ticketId != null) {
      try {
        await service.holdTicket(
          ticketData: {
            'id': ticketId.toString(),
            'status': 'open',
            'cart': cartState.items.map((e) => e.toHeldTicketJson()).toList(),
            'invoiceDiscount': cartState.discountAmount,
            'orderMode': cartState.orderMode.backendValue,
            if (cartState.discountReason != null)
              'discountReason': cartState.discountReason,
            // "Unchanged" per this method's doc comment — must resend
            // whatever customer the resumed cart carried, or
            // HeldTicketService#upsert clears it (absent == no customer).
            if (cartState.customerId != null)
              'customerId': cartState.customerId,
          },
        );
        await loadHeldTickets();
      } catch (e) {
        state = state.copyWith(error: e.toString());
      }
    }
    await ref.read(cartProvider.notifier).clear();
  }

  /// Manager/admin recovery for a ticket stuck `in_progress` because the
  /// terminal that resumed it disappeared (browser refresh, crash, network
  /// drop, device switch, staff walking away) before Hold/Pay/Clear ever
  /// ran — see HeldTicketService#release on the backend. Moves the ticket
  /// back to HOLD with its items untouched; does not touch this terminal's
  /// own working cart, since the stuck ticket isn't necessarily the one
  /// open here. Returns `true` on success.
  Future<bool> releaseInProgressTicket(
    HeldOrder ticket, {
    String? reason,
  }) async {
    try {
      final updated = await service.releaseInProgressTicket(
        ticketId: ticket.id.toString(),
        reason: reason,
      );
      if (updated == null) {
        state = state.copyWith(error: 'Failed to release ticket #${ticket.id}');
        return false;
      }
      await loadHeldTickets();
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  /// Cancels the ticket the active cart was resumed from (if any) — voids
  /// it on the backend (see HeldTicketService.softDelete, which frees its
  /// table if no other open ticket still holds it) and clears the working
  /// cart. Unlike [cancelResume], this permanently cancels the order rather
  /// than putting it back on hold. Safe to call even when the cart wasn't
  /// resumed from a ticket (just clears).
  Future<void> cancelCurrentTicket() async {
    final ticketId = ref.read(cartProvider).heldTicketId;
    if (ticketId != null) {
      try {
        if (ticketId < 0) {
          await service.releaseTicket(ticketId: ticketId.toString());
        } else {
          // A ticket already sent to the kitchen or paid on needs a manager's approval and a reason; the server answers
          // 403 APPROVAL_REQUIRED (naming the ticket and its total) and the shared dialog asks. Cancelling from the till
          // records this fixed reason.
          await ApprovalCoordinator.run<bool>(
            (tokens) => service.voidTicket(
              ticketId: ticketId.toString(),
              reason: 'Cancelled from the till',
              approvalToken: tokens.isEmpty ? null : tokens.first,
            ),
          );
        }
        await loadHeldTickets();
      } catch (e) {
        state = state.copyWith(error: e.toString());
        if (e is ApprovalCancelled) return; // the cashier changed their mind: the ticket and the cart stay as they are
      }
    }
    await ref.read(cartProvider.notifier).clear();
  }

  /// Deletes (voids) a held ticket with a reason and, when the ticket was sent to the kitchen or paid on, a manager's approval
  /// (asked up front when the server said so, and on a 403 APPROVAL_REQUIRED). Throws on failure or cancellation so the screen can
  /// show why; reloads the list on success.
  Future<void> voidTicket(HeldOrder ticket, {String? reason}) async {
    if (ticket.localOnly || ticket.id < 0) {
      await service.releaseTicket(ticketId: ticket.id.toString());
      await ref.read(billPrintStatusProvider.notifier).clear(ticket.id);
      await loadHeldTickets();
      return;
    }
    final user = ref.read(currentUserProvider);
    await ApprovalCoordinator.run<bool>(
      (tokens) => service.voidTicket(
        ticketId: ticket.id.toString(),
        reason: reason,
        approvalToken: tokens.isEmpty ? null : tokens.first,
      ),
      upfront: ticket.voidNeedsApproval && ApprovalRules.voidNeedsApproval(user)
          ? [
              ApprovalRequest(
                actionType: 'VOID_SALE',
                targetId: ticket.id,
                amount: ApprovalRules.round2(ticket.serverTotal ?? 0),
              ),
            ]
          : const [],
    );
    await ref.read(billPrintStatusProvider.notifier).clear(ticket.id);
    await loadHeldTickets();
  }

  /// Directly release (delete) a held ticket without restoring it.
  Future<void> deleteTicket(HeldOrder ticket, {String? reason}) async {
    try {
      // The server keeps the ticket as a voided record. One sent to the kitchen or paid on needs a reason and a manager's approval
      // (see [voidTicket]); an empty or never-sent ticket is deleted at once, as before.
      await voidTicket(ticket, reason: reason);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Releases a held ticket by id once it's been converted into a paid
  /// sale (see `payment_screen.dart`), so it doesn't linger as a phantom
  /// in-progress entry that can never be resumed again.
  ///
  /// Returns `true` on success, `false` (after logging) if the backend
  /// call failed. The sale itself already succeeded either way — a failure
  /// here is non-fatal to payment — but it used to be swallowed completely
  /// silently (no log, no return value, fire-and-forget from the caller),
  /// which meant a paid ticket could linger forever in the held list with
  /// zero indication to staff or in logs of why. Callers should await this
  /// and warn on `false` instead of treating it as fire-and-forget.
  Future<bool> releaseTicketById(int ticketId) async {
    try {
      await service.releaseTicket(ticketId: ticketId.toString());
      await ref.read(billPrintStatusProvider.notifier).clear(ticketId);
      return true;
    } catch (e) {
      debugPrint('Failed to release held ticket #$ticketId after payment: $e');
      return false;
    }
  }

  /// Cleans up local state for a held ticket that was just paid/credited
  /// directly (see `payment_screen.dart`'s `_submitSaleToBackend`/
  /// `_submitCreditSale`) — the underlying Sale row was updated and settled
  /// in place rather than voided, so it already drops out of
  /// [loadHeldTickets]'s backend-side OPEN_STATUSES filter on its own; this
  /// just clears local bill-print tracking and refreshes the list so it
  /// disappears from the UI immediately.
  Future<void> markTicketPaid(int ticketId) async {
    try {
      await ref.read(billPrintStatusProvider.notifier).clear(ticketId);
      await loadHeldTickets();
      // Paying the last open ticket closes its table's session — drop it from
      // the session list too.
      await ref.read(diningSessionsProvider.notifier).loadOpenSessions();
    } catch (e) {
      debugPrint('Post-payment held ticket cleanup failed (non-fatal): $e');
    }
  }

  /// Change the table associated with [ticket].  This will send an update
  /// to the service and refresh the list.
  Future<void> assignTable(HeldOrder ticket, RestaurantTable? table) async {
    try {
      final data = {
        'id': ticket.id.toString(),
        'status': ticket.status,
        'cart': ticket.cartItems?.map((e) => e.toHeldTicketJson()).toList() ?? [],
        'invoiceDiscount': ticket.invoiceDiscount ?? 0,
        if (ticket.discountReason != null)
          'discountReason': ticket.discountReason,
        // Re-send the ticket's existing customer — HeldTicketService#upsert
        // clears it when absent, and reassigning a table has nothing to do
        // with the customer already on this ticket.
        if (ticket.customerId != null) 'customerId': ticket.customerId,
      };
      if (table != null) {
        data['tableName'] = table.tableNumber;
      }
      await service.holdTicket(ticketData: data);
      await loadHeldTickets();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }
}

/// Provider for the held ticket state notifier.
final heldTicketProvider =
    StateNotifierProvider<HeldTicketNotifier, HeldTicketState>((ref) {
      final service = ref.read(heldTicketServiceProvider);
      return HeldTicketNotifier(service, ref);
    });
