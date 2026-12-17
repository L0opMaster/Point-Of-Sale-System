// Covers HeldTicketNotifier.releaseInProgressTicket — the manager/admin
// recovery action for a ticket stuck `in_progress` because the terminal
// that resumed it disappeared before Hold/Pay/Clear. See
// held_ticket_provider.dart's doc comment on the method itself, and
// HeldTicketService#release on the backend for the counterpart this drives.

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/held_ticket_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/held_ticket_service.dart';

class InMemoryCartService extends CartService {
  List<CartItem> _items = <CartItem>[];

  @override
  Future<void> clearCart() async {
    _items = <CartItem>[];
  }

  @override
  Future<List<CartItem>> getCartItems() async => _items;

  @override
  Future<void> removeCartItem(String id) async {
    _items = _items.where((CartItem item) => item.id != id).toList();
  }

  @override
  Future<void> saveCartItems(List<CartItem> items) async {
    _items = List<CartItem>.from(items);
  }
}

/// Backs a single ticket and actually applies the IN_PROGRESS -> HOLD
/// transition on release, mirroring the real backend's response — so
/// [HeldTicketNotifier.loadHeldTickets]'s follow-up refresh genuinely moves
/// the ticket from `inProgressTickets` into `tickets`, the same way it
/// would against the real API.
class RecordingReleaseHeldTicketService extends HeldTicketService {
  RecordingReleaseHeldTicketService(this._ticket)
      : super(ApiService(), InMemoryCartService());

  Map<String, dynamic> _ticket;
  final List<String> releaseCalls = <String>[];

  @override
  Future<List<Map<String, dynamic>>> fetchHeldTickets() async =>
      <Map<String, dynamic>>[Map<String, dynamic>.from(_ticket)];

  @override
  Future<Map<String, dynamic>?> holdTicket(
          {required Map<String, dynamic> ticketData}) async =>
      null;

  @override
  Future<bool> releaseTicket({required String ticketId}) async => true;

  @override
  Future<Map<String, dynamic>?> releaseInProgressTicket(
      {required String ticketId, String? reason}) async {
    releaseCalls.add(ticketId);
    _ticket = <String, dynamic>{..._ticket, 'status': 'HOLD'};
    return Map<String, dynamic>.from(_ticket);
  }
}

/// Always fails the release call — simulates a backend/network failure
/// (the exact scenario "Handle backend errors properly" is meant to cover).
class AlwaysFailingReleaseHeldTicketService extends HeldTicketService {
  AlwaysFailingReleaseHeldTicketService()
      : super(ApiService(), InMemoryCartService());

  @override
  Future<List<Map<String, dynamic>>> fetchHeldTickets() async =>
      <Map<String, dynamic>>[];

  @override
  Future<Map<String, dynamic>?> holdTicket(
          {required Map<String, dynamic> ticketData}) async =>
      null;

  @override
  Future<bool> releaseTicket({required String ticketId}) async => true;

  @override
  Future<Map<String, dynamic>?> releaseInProgressTicket(
      {required String ticketId, String? reason}) async {
    throw Exception('simulated release failure');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test(
      'a successful release moves the ticket out of inProgressTickets and '
      'into the normal held-tickets list', () async {
    final RecordingReleaseHeldTicketService service =
        RecordingReleaseHeldTicketService(<String, dynamic>{
      'id': 501,
      'status': 'in_progress',
      'cart': <dynamic>[],
    });
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        cartServiceProvider.overrideWithValue(InMemoryCartService()),
        heldTicketServiceProvider.overrideWithValue(service),
      ],
    );
    addTearDown(container.dispose);

    final HeldTicketNotifier notifier =
        container.read(heldTicketProvider.notifier);
    await notifier.loadHeldTickets();

    // Sanity check on the fixture: the ticket starts out only visible as
    // "in progress", exactly like a normal cashier's held-tickets view
    // would never show it (see loadHeldTickets's own doc comment).
    expect(container.read(heldTicketProvider).inProgressTickets, hasLength(1));
    expect(container.read(heldTicketProvider).tickets, isEmpty);

    final HeldOrder ticket =
        container.read(heldTicketProvider).inProgressTickets.single;
    final bool ok = await notifier.releaseInProgressTicket(ticket);

    expect(ok, isTrue);
    expect(service.releaseCalls, <String>['501']);
    // loadHeldTickets() ran again as part of the release — the list is
    // already refreshed, no separate manual reload needed by the caller.
    expect(container.read(heldTicketProvider).inProgressTickets, isEmpty);
    expect(container.read(heldTicketProvider).tickets, hasLength(1));
    expect(
      container.read(heldTicketProvider).tickets.single.status.toUpperCase(),
      'HOLD',
    );
  });

  test(
      'a failed release surfaces an error without touching the working '
      'cart already in progress on this terminal', () async {
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        cartServiceProvider.overrideWithValue(InMemoryCartService()),
        heldTicketServiceProvider
            .overrideWithValue(AlwaysFailingReleaseHeldTicketService()),
      ],
    );
    addTearDown(container.dispose);

    // Seed the working cart as if this terminal already has an unrelated
    // ticket resumed — releasing some OTHER stuck ticket must never
    // disturb it.
    await container.read(cartProvider.notifier).restoreItems(
      items: <CartItem>[CartItem.sample()],
      heldTicketId: 999,
    );
    final CartState cartBefore = container.read(cartProvider);

    final HeldTicketNotifier notifier =
        container.read(heldTicketProvider.notifier);
    final HeldOrder stuckTicket = HeldOrder(id: 501, status: 'in_progress');
    final bool ok = await notifier.releaseInProgressTicket(stuckTicket);

    expect(ok, isFalse);
    expect(container.read(heldTicketProvider).error, isNotNull);

    final CartState cartAfter = container.read(cartProvider);
    expect(cartAfter.heldTicketId, cartBefore.heldTicketId);
    expect(cartAfter.items, cartBefore.items);
  });
}
