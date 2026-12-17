import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/held_ticket_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/table_selection_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/held_ticket_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/waiting_number_service.dart';

/// Stands in for the online cart service (`/api/carts`), whose
/// `saveCartItems` is a DELETE + create + one POST per item — several
/// sequential round trips on a real network, near-instant on localhost.
/// Holding [gate] open reproduces the slow-network case deterministically.
class GatedCartService extends CartService {
  GatedCartService(this.gate);

  final Completer<void> gate;

  @override
  Future<void> clearCart() async {}

  @override
  Future<List<CartItem>> getCartItems() async => <CartItem>[];

  @override
  Future<void> removeCartItem(String id) async {}

  @override
  Future<void> saveCartItems(List<CartItem> items) => gate.future;
}

/// Records every ticket write in the order it was SENT — the backend applies
/// them in that order, so the last entry per ticket is its final status.
class RecordingHeldTicketService extends HeldTicketService {
  RecordingHeldTicketService()
      : super(ApiService(), GatedCartService(Completer<void>()..complete()));

  final List<String> statuses = <String>[];

  @override
  Future<List<Map<String, dynamic>>> fetchHeldTickets() async =>
      <Map<String, dynamic>>[];

  @override
  Future<Map<String, dynamic>?> holdTicket(
      {required Map<String, dynamic> ticketData}) async {
    statuses.add(ticketData['status'] as String);
    return <String, dynamic>{'id': ticketData['id'] ?? '7'};
  }

  @override
  Future<bool> releaseTicket({required String ticketId}) async => true;

  @override
  Future<Map<String, dynamic>?> releaseInProgressTicket(
          {required String ticketId, String? reason}) async =>
      null;
}

Future<void> until(bool Function() condition) async {
  for (int i = 0; i < 400; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('condition never became true');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  late Completer<void> gate;
  late RecordingHeldTicketService heldService;
  late ProviderContainer container;
  late HeldOrder ticket;

  setUp(() async {
    gate = Completer<void>();
    heldService = RecordingHeldTicketService();
    container = ProviderContainer(overrides: <Override>[
      cartProvider.overrideWith((ref) =>
          CartNotifier(GatedCartService(gate), WaitingNumberService(), ref)),
      heldTicketServiceProvider.overrideWithValue(heldService),
      tableSelectionProvider
          .overrideWith((ref) => TableSelectionNotifier.withValue(null)),
    ]);
    addTearDown(container.dispose);
    // CartNotifier restores its saved cart asynchronously on construction —
    // let that settle so it can't clobber the state a test sets afterwards.
    container.read(cartProvider);
    await until(() => !container.read(cartProvider).loading);
    ticket = HeldOrder(
      id: 7,
      status: 'HOLD',
      cartItems: <CartItem>[CartItem.sample()],
    );
  });

  test(
      'pressing Hold as soon as the resumed cart appears (slow cart sync) '
      'must not be overwritten back to in_progress', () async {
    final HeldTicketNotifier notifier =
        container.read(heldTicketProvider.notifier);

    final Future<void> restore = notifier.restoreTicket(ticket);

    // The moment the cashier can see the resumed items and tap Hold — the
    // remote cart sync is still in flight (gate not released yet).
    await until(() => container.read(cartProvider).heldTicketId == 7);
    await notifier.holdCurrentCart(
      container.read(cartProvider).items,
      ticketId: 7,
    );

    gate.complete();
    await restore;

    expect(heldService.statuses.last, 'open',
        reason: 'the ticket must end up back on hold, not stranded '
            'in_progress and hidden from the Held Tickets list');
  });

  test('a double-tap on the same ticket only checks it out once', () async {
    gate.complete();
    final HeldTicketNotifier notifier =
        container.read(heldTicketProvider.notifier);

    await Future.wait(<Future<void>>[
      notifier.restoreTicket(ticket),
      notifier.restoreTicket(ticket),
    ]);

    expect(
      heldService.statuses.where((s) => s == 'in_progress'),
      hasLength(1),
    );
  });
}
