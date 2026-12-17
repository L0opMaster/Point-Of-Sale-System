// Covers the order type (Dine In / Takeaway / Delivery) being preserved on a
// held ticket through the whole hold → resume → re-hold cycle.
//
// The reported bug: a ticket held WITHOUT selecting a table showed no order
// type on its bill, because (a) the hold request never sent the cart's order
// mode, and (b) resuming a ticket never restored it back onto the cart — so
// even a correctly-tagged takeaway ticket lost its type on the next hold.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/table_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/held_ticket_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/table_selection_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/held_ticket_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/waiting_number_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeCartService extends CartService {
  FakeCartService() : super();

  @override
  Future<void> clearCart() async {}

  @override
  Future<List<CartItem>> getCartItems() async => <CartItem>[];

  @override
  Future<void> removeCartItem(final String id) async {}

  @override
  Future<void> saveCartItems(final List<CartItem> items) async {}
}

/// Records the last hold payload and serves a configurable held-ticket list.
class RecordingHeldTicketService extends HeldTicketService {
  RecordingHeldTicketService(
      {this.heldTickets = const <Map<String, dynamic>>[]})
      : super(ApiService(), FakeCartService());

  Map<String, dynamic>? lastData;
  final List<Map<String, dynamic>> heldTickets;

  @override
  Future<List<Map<String, dynamic>>> fetchHeldTickets() async => heldTickets;

  @override
  Future<Map<String, dynamic>?> holdTicket(
      {required final Map<String, dynamic> ticketData}) async {
    lastData = ticketData;
    return <String, dynamic>{...ticketData, 'id': ticketData['id'] ?? '1'};
  }

  @override
  Future<bool> releaseTicket({required final String ticketId}) async => true;

  @override
  Future<Map<String, dynamic>?> releaseInProgressTicket(
          {required final String ticketId, final String? reason}) async =>
      null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues(<String, Object>{});

  List<Override> baseOverrides(RecordingHeldTicketService service) =>
      <Override>[
        cartProvider.overrideWith(
            (final StateNotifierProviderRef<CartNotifier, CartState> ref) =>
                CartNotifier(FakeCartService(), WaitingNumberService(), ref)),
        heldTicketServiceProvider.overrideWith(
            (final ProviderRef<HeldTicketService> ref) => service),
        // No table selected — exactly the reported scenario.
        tableSelectionProvider.overrideWith((final StateNotifierProviderRef<
                    TableSelectionNotifier, RestaurantTable?>
                ref) =>
            TableSelectionNotifier.withValue(null)),
      ];

  group('holdCurrentCart', () {
    test('sends the cart order type even when no table is selected', () async {
      final service = RecordingHeldTicketService();
      final container = ProviderContainer(overrides: baseOverrides(service));
      addTearDown(container.dispose);

      // A takeaway sale with no table chosen.
      container.read(cartProvider.notifier).setOrderMode(OrderMode.takeaway);

      await container
          .read(heldTicketProvider.notifier)
          .holdCurrentCart(<CartItem>[CartItem.sample()]);

      expect(service.lastData!['orderMode'], 'TAKEAWAY',
          reason: 'a ticket held with no table must still record how it is '
              'served, or its bill prints no order-type row');
      expect(service.lastData!.containsKey('tableName'), isFalse,
          reason: 'no table was selected, so none should be sent');
    });

    test('records Dine In and Delivery correctly', () async {
      for (final mode in <OrderMode, String>{
        OrderMode.dineIn: 'DINE_IN',
        OrderMode.delivery: 'DELIVERY',
      }.entries) {
        final service = RecordingHeldTicketService();
        final container = ProviderContainer(overrides: baseOverrides(service));
        addTearDown(container.dispose);

        container.read(cartProvider.notifier).setOrderMode(mode.key);
        await container
            .read(heldTicketProvider.notifier)
            .holdCurrentCart(<CartItem>[CartItem.sample()]);

        expect(service.lastData!['orderMode'], mode.value);
      }
    });
  });

  group('restoreTicket', () {
    test('restores the ticket\'s own order type onto the cart', () async {
      // A backend ticket stored as a takeaway, with no table — the exact
      // shape that used to lose its order type on resume.
      final service =
          RecordingHeldTicketService(heldTickets: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': '7',
          'status': 'HOLD',
          'orderMode': 'TAKEAWAY',
          'cart': <Map<String, dynamic>>[CartItem.sample().toJson()],
        },
      ]);
      final container = ProviderContainer(overrides: baseOverrides(service));
      addTearDown(container.dispose);

      // The cart starts on the default Dine In — the bug was that resuming
      // left it there.
      expect(container.read(cartProvider).orderMode, OrderMode.dineIn);

      await container.read(heldTicketProvider.notifier).loadHeldTickets();
      final ticket = container.read(heldTicketProvider).tickets.first;
      expect(ticket.orderMode, OrderMode.takeaway,
          reason: 'HeldOrder must parse the backend orderMode');

      await container.read(heldTicketProvider.notifier).restoreTicket(ticket);

      expect(container.read(cartProvider).orderMode, OrderMode.takeaway,
          reason: 'resuming a takeaway ticket must put the cart back on '
              'Takeaway, or the next hold overwrites it with Dine In');
    });
  });
}
