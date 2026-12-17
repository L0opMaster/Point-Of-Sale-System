import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/store_type.dart';
import 'package:frontend_flutter_pos/core/providers/store_context_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/held_ticket_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/waiting_number_service.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/cart_panel.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'test_l10n_helper.dart';

// Fake cart service used in multiple tests
class FakeCartService extends CartService {
  // simple in-memory backup to mimic persistence
  List<CartItem> _items = [];

  @override
  Future<void> clearCart() async {
    _items = [];
  }

  @override
  Future<List<CartItem>> getCartItems() async => List.unmodifiable(_items);

  @override
  Future<void> removeCartItem(String id) async {
    _items.removeWhere((e) => e.id == id);
  }

  @override
  Future<void> saveCartItems(List<CartItem> items) async {
    _items = List.of(items);
  }
}

// (FakeNotifier removed; using LocalHeldTicketService below instead)
// simple in-memory held-ticket service used in second test
// use the production local implementation for held tickets
// which is effectively the same in-memory store used previously.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => PosTheme.applyMainColor(const Color(0xFF009688)));

  testWidgets(
      'empty-cart "Open Held Tickets" button switches its text and border '
      'to the main color on hover', (tester) async {
    const orange = Color(0xFFFF9800);
    PosTheme.applyMainColor(orange);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        cartProvider.overrideWith((ref) =>
            CartNotifier(FakeCartService(), WaitingNumberService(), ref)),
      ],
      child: MaterialApp(
        theme: PosTheme.lightTheme,
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: const Scaffold(body: CartPanel()),
      ),
    ));
    await tester.pumpAndSettle();

    final label = find.text('Open Held Tickets');
    Color? textColor() => DefaultTextStyle.of(tester.element(label)).style.color;
    // `OutlinedButton.icon` builds a private OutlinedButton subclass, which
    // `find.byType` (exact runtime type) can't match — hence the predicate.
    final button = tester.widget<OutlinedButton>(find.ancestor(
      of: label,
      matching: find.byWidgetPredicate((w) => w is OutlinedButton),
    ));

    expect(textColor(), isNot(orange));
    expect(button.style!.side!.resolve(<WidgetState>{})!.color, isNot(orange));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(label));
    await tester.pumpAndSettle();

    expect(textColor(), orange);
    expect(button.style!.side!.resolve({WidgetState.hovered})!.color, orange);

    await mouse.moveTo(const Offset(1, 1));
    await tester.pumpAndSettle();
    expect(textColor(), isNot(orange));
  });

  testWidgets('CartPanel shows held tickets dialog on button tap',
      (tester) async {
    final heldService = LocalHeldTicketService(ApiService(), FakeCartService());
    final sampleItem = CartItem.sample();
    await heldService.holdTicket(ticketData: {
      'status': 'open',
      'cart': [sampleItem.toJson()],
      'tableName': 'A1',
    });

    late CartNotifier cartNotifier;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        activeStoreFeaturesProvider
            .overrideWithValue(StoreFeatures.forType(StoreType.cafe)),
        heldTicketServiceProvider.overrideWith((ref) => heldService),
        cartProvider.overrideWith((ref) {
          cartNotifier =
              CartNotifier(FakeCartService(), WaitingNumberService(), ref);
          return cartNotifier;
        }),
      ],
      child: const MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: Scaffold(body: CartPanel()),
      ),
    ));

    expect(find.text('Open Held Tickets'), findsOneWidget);
    await tester.tap(find.text('Open Held Tickets'));
    await tester.pumpAndSettle();

    expect(find.text('Held Tickets'), findsOneWidget);
    expect(find.text('Ticket #1'), findsOneWidget);

    // Restoring a held ticket is done via its "Resume Order" button, not
    // by tapping the ticket row itself.
    await tester.tap(find.text('Resume Order'));
    await tester.pumpAndSettle();
    expect(cartNotifier.state.items.length, 1);
  });

  testWidgets('holdCurrentCart and restore via dialog work', (tester) async {
    final heldService = LocalHeldTicketService(ApiService(), FakeCartService());

    late CartNotifier cartNotifier;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        activeStoreFeaturesProvider
            .overrideWithValue(StoreFeatures.forType(StoreType.cafe)),
        heldTicketServiceProvider.overrideWith((ref) => heldService),
        cartProvider.overrideWith((ref) {
          cartNotifier =
              CartNotifier(FakeCartService(), WaitingNumberService(), ref);
          return cartNotifier;
        }),
      ],
      child: const MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: Scaffold(body: CartPanel()),
      ),
    ));
    await cartNotifier.addItem(CartItem.sample());
    await tester.pumpAndSettle();

    // hold the current cart via the real "Hold" button
    await tester.tap(find.widgetWithText(OutlinedButton, 'Hold'));
    await tester.pumpAndSettle();
    expect(cartNotifier.state.items, isEmpty);

    // now dialog should show the held ticket
    await tester.tap(find.text('Open Held Tickets'));
    await tester.pumpAndSettle();
    // Unlike the previous test's ticket (held directly via the service,
    // with no waiting number ever assigned to it), this one went through
    // the real addItem() -> Hold flow, which does assign one — the label
    // shows that padded waiting number ("001"), not the raw ticket id.
    expect(find.text('Ticket #001'), findsOneWidget);
    // restore ticket via its "Resume Order" button
    await tester.tap(find.text('Resume Order'));
    await tester.pumpAndSettle();
    expect(cartNotifier.state.items.length, 1);
  });

  testWidgets('stepper buttons increment and decrement quantity',
      (tester) async {
    final product = CartItem.sample().product;
    final item = CartItem.sample();
    late CartNotifier cartNotifier;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        cartProvider.overrideWith((ref) {
          cartNotifier =
              CartNotifier(FakeCartService(), WaitingNumberService(), ref);
          return cartNotifier;
        }),
      ],
      child: const MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: Scaffold(body: CartPanel()),
      ),
    ));
    await cartNotifier.loadCart();
    await cartNotifier.addItem(item);
    await tester.pumpAndSettle();
    // verify initial quantity (sample item starts at 2)
    expect(find.text(product.nameEn), findsOneWidget);
    expect(find.text('2'), findsWidgets);

    // increment
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    expect(cartNotifier.state.items.first.qty, 3);
    expect(find.text('3'), findsWidgets);

    // decrement back to 2
    await tester.tap(find.byIcon(Icons.remove));
    await tester.pumpAndSettle();
    expect(cartNotifier.state.items.first.qty, 2);
    expect(find.text('2'), findsWidgets);

    // verify totals section renders
    expect(find.text('Subtotal'), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    expect(find.textContaining('Charge'), findsOneWidget);

    // add a note to the item — tapping the card opens its edit dialog
    // (Quantity / Note / Discount fields, in that order), there's no
    // separate note-icon button.
    await tester.tap(find.text(product.nameEn));
    await tester.pumpAndSettle();
    expect(find.text('Edit ${product.nameEn}'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(1), 'Special request');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(cartNotifier.state.items.first.note, 'Special request');
    expect(find.text('Special request'), findsOneWidget);

    // remove item using delete icon
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    expect(cartNotifier.state.items, isEmpty);
  });
}
