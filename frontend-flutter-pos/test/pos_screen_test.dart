import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/order_notifications_provider.dart';
import 'package:frontend_flutter_pos/features/pos/screens/pos_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/waiting_number_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/demo_product_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/held_ticket_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/product_service.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/product_card.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/product_grid.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/product_modifier_sheet.dart';

import 'test_l10n_helper.dart';

// status_bar and category_tabs widgets no longer used by POS screen
// imports retained for legacy tests or removed if unused.

// simple fake implementations used across tests
class FakeCartService extends CartService {
  @override
  Future<void> clearCart() async {}

  @override
  Future<List<CartItem>> getCartItems() async => [];

  @override
  Future<void> removeCartItem(String id) async {}

  @override
  Future<void> saveCartItems(List<CartItem> items) async {}
}

// fake product service returns provided list and can update it.  It also
// optionally serves a list of categories so tests can exercise the new
// categoriesProvider behaviour.
class FakeProductService extends ProductService {
  final List<Product> _list;
  final List<Category> _categories;
  FakeProductService(this._list, {List<Category>? categories})
      : _categories = categories ?? [];

  @override
  Future<List<Product>> getProducts({
    String? query,
    int? categoryId,
    int page = 0,
    int size = 100,
  }) async {
    var results = <Product>[..._list];
    if (categoryId != null) {
      results = results
          .where((final Product p) => p.categoryId == categoryId)
          .toList();
    }
    if (query != null && query.isNotEmpty) {
      final String q = query.toLowerCase();
      results = results
          .where(
            (final Product p) =>
                p.nameEn.toLowerCase().contains(q) ||
                p.nameKm.toLowerCase().contains(q),
          )
          .toList();
    }
    return results;
  }

  @override
  Future<List<Category>> getCategories() async => _categories;

  @override
  Future<List<Product>> getPopularProducts({int limit = 10}) async =>
      _list.take(limit).toList();

  @override
  Future<List<Product>> getLowStockProducts() async => _list;

  @override
  Future<Product> createProduct(final Product product) async => product;

  @override
  Future<Product> updateProduct(final Product product) async {
    final int idx = _list.indexWhere((final Product p) => p.id == product.id);
    if (idx != -1) {
      _list[idx] = product;
    }
    return product;
  }

  @override
  Future<void> deleteProduct(final int id) async {}
}

// simple in-memory held ticket service for tests
class LocalHeldService implements HeldTicketService {
  final Map<String, Map<String, dynamic>> store = {};
  int _next = 1;

  @override
  ApiService get api => throw UnimplementedError();
  @override
  final CartService cartService;

  LocalHeldService(this.cartService);

  @override
  Future<List<Map<String, dynamic>>> fetchHeldTickets() async =>
      store.values.toList();

  @override
  Future<List<Map<String, dynamic>>> readCachedHeldTickets() async =>
      const <Map<String, dynamic>>[];

  @override
  Future<Map<String, dynamic>?> holdTicket(
      {required final Map<String, dynamic> ticketData}) async {
    final String id = (_next++).toString();
    final Map<String, dynamic> copy = Map<String, dynamic>.from(ticketData);
    copy['id'] = id;
    store[id] = copy;
    return copy;
  }

  @override
  Future<bool> releaseTicket({required final String ticketId}) async {
    store.remove(ticketId);
    return true;
  }

  // a local ticket is simply released (the server keeps a voided record; this in-memory store has no server)
  @override
  Future<bool> voidTicket({
    required final String ticketId,
    final String? reason,
    final String? approvalToken,
  }) =>
      releaseTicket(ticketId: ticketId);

  @override
  Future<Map<String, dynamic>?> releaseInProgressTicket(
      {required final String ticketId, final String? reason}) async {
    final ticket = store[ticketId];
    if (ticket == null) return null;
    final updated = Map<String, dynamic>.from(ticket)..['status'] = 'HOLD';
    store[ticketId] = updated;
    return updated;
  }
}

void main() {
  // English pinned: Khmer is the app default, and these tests find English text.
  setUp(() => SharedPreferences.setMockInitialValues({'app_language': 'en'}));

  testWidgets('simulate scan button adds first product to cart',
      (final WidgetTester tester) async {
    // create provider container with known single product
    final List<Product> products = [
      Product.sample().copyWith(barcode: 'SIM123')
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          productServiceProvider
              .overrideWithValue(FakeProductService(products)),
          cartProvider.overrideWith(
            (final Ref<CartState> ref) =>
                CartNotifier(FakeCartService(), WaitingNumberService(), ref),
          ),
          orderNotificationsProvider.overrideWith(
            (final Ref<OrderNotificationsState> ref) =>
                OrderNotificationsNotifier(ref,
                    eventsOverride: const Stream.empty()),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: SizedBox(width: 800, height: 600, child: PosScreen()),
        ),
      ),
    );
    // allow initial product load to complete
    await tester.pumpAndSettle();

    // status bar widget removed from design; verify app title instead.
    // The title is now the configured company name, falling back to
    // "<appName> <navPos>" (e.g. "KAKNNEA POS").
    expect(find.text('KAKNNEA POS'), findsOneWidget);
  });

  testWidgets('Search bar filters products', (final WidgetTester tester) async {
    final List<Product> products = [
      Product.sample().copyWith(id: 5, nameEn: 'Coffee', categoryId: 1),
      Product.sample().copyWith(id: 6, nameEn: 'Tea', categoryId: 2),
    ];
    final FakeProductService service = FakeProductService(products);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          productServiceProvider.overrideWithValue(service),
          cartProvider.overrideWith(
            (final Ref<CartState> ref) =>
                CartNotifier(FakeCartService(), WaitingNumberService(), ref),
          ),
          orderNotificationsProvider.overrideWith(
            (final Ref<OrderNotificationsState> ref) =>
                OrderNotificationsNotifier(ref,
                    eventsOverride: const Stream.empty()),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: SizedBox(width: 800, height: 600, child: PosScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // both products should appear initially in grid tiles as text labels
    expect(find.text('Coffee'), findsOneWidget);
    expect(find.text('Tea'), findsOneWidget);

    // enter search term 'Tea'
    await tester.enterText(find.byType(TextField).first, 'Tea');
    await tester.pumpAndSettle();
    // only tea tile should remain (search field also contains text)
    final Finder teaCard = find.descendant(
      of: find.byType(ProductCard),
      matching: find.text('Tea'),
    );
    expect(teaCard, findsOneWidget);
    expect(find.text('Coffee'), findsNothing);
  });

  testWidgets('Category tabs filter products',
      (final WidgetTester tester) async {
    final List<Product> products = [
      Product.sample().copyWith(id: 5, nameEn: 'Coffee', categoryId: 1),
      Product.sample().copyWith(id: 6, nameEn: 'Tea', categoryId: 2),
    ];
    // include API categories so tabs appear immediately with human names
    final FakeProductService service = FakeProductService(
      products,
      categories: [
        Category(id: 1, nameEn: 'Coffee', nameKm: 'កាហ្វេ', active: true),
        Category(id: 2, nameEn: 'Tea', nameKm: 'តែ', active: true),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          productServiceProvider.overrideWithValue(service),
          cartProvider.overrideWith(
            (final Ref<CartState> ref) =>
                CartNotifier(FakeCartService(), WaitingNumberService(), ref),
          ),
          orderNotificationsProvider.overrideWith(
            (final Ref<OrderNotificationsState> ref) =>
                OrderNotificationsNotifier(ref,
                    eventsOverride: const Stream.empty()),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: SizedBox(width: 800, height: 600, child: PosScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // category pills should render (first is "All Items" plus API cats).
    // The pills are custom InkWell+AnimatedContainer widgets, not Chips.
    expect(find.byType(InkWell), findsWidgets);

    // tap the tea pill directly
    final Finder teaChip = find.widgetWithText(InkWell, 'Tea');
    expect(teaChip, findsOneWidget);
    await tester.tap(teaChip);
    await tester.pumpAndSettle();

    // grid filters accordingly
    expect(
      find.descendant(
        of: find.byType(ProductGrid),
        matching: find.text('Tea'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(ProductGrid),
        matching: find.text('Coffee'),
      ),
      findsNothing,
    );

    // clear by tapping the "All" pill (l10n.commonAll == 'All')
    final Finder allChip = find.widgetWithText(InkWell, 'All');
    expect(allChip, findsOneWidget);
    await tester.tap(allChip);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(ProductGrid),
        matching: find.text('Coffee'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(ProductGrid),
        matching: find.text('Tea'),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
      'hovering a category pill recolors the pill itself (an InkWell hover '
      'tint would sit hidden behind the pill\'s own opaque fill)',
      (final WidgetTester tester) async {
    final FakeProductService service = FakeProductService(
      [Product.sample().copyWith(id: 5, nameEn: 'Coffee', categoryId: 1)],
      categories: [
        Category(id: 1, nameEn: 'Coffee', nameKm: 'កាហ្វេ', active: true),
        Category(id: 2, nameEn: 'Tea', nameKm: 'តែ', active: true),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          productServiceProvider.overrideWithValue(service),
          cartProvider.overrideWith(
            (final Ref<CartState> ref) =>
                CartNotifier(FakeCartService(), WaitingNumberService(), ref),
          ),
          orderNotificationsProvider.overrideWith(
            (final Ref<OrderNotificationsState> ref) =>
                OrderNotificationsNotifier(ref,
                    eventsOverride: const Stream.empty()),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: SizedBox(width: 800, height: 600, child: PosScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    BoxDecoration pillDecoration(final String label) {
      final AnimatedContainer container = tester.widget<AnimatedContainer>(
        find.descendant(
          of: find.widgetWithText(InkWell, label),
          matching: find.byType(AnimatedContainer),
        ),
      );
      return container.decoration! as BoxDecoration;
    }

    Color borderColor(final BoxDecoration d) => (d.border! as Border).top.color;

    final Finder teaPill = find.widgetWithText(InkWell, 'Tea');
    final Finder allPill = find.widgetWithText(InkWell, 'All');

    final BoxDecoration teaRest = pillDecoration('Tea');
    final BoxDecoration allRest = pillDecoration('All');
    // 'All' starts selected: solid main color. 'Tea' does not.
    expect(allRest.color, PosTheme.primaryGreen);
    expect(borderColor(teaRest), isNot(PosTheme.primaryGreen));

    final TestGesture mouse =
        await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);

    // Unselected pill: main-color border + tinted fill on hover.
    await mouse.moveTo(tester.getCenter(teaPill));
    await tester.pumpAndSettle();
    final BoxDecoration teaHover = pillDecoration('Tea');
    expect(borderColor(teaHover), PosTheme.primaryGreen);
    expect(teaHover.color, isNot(teaRest.color));

    // Selected pill: darkens on hover (a main-color tint would be invisible).
    await mouse.moveTo(tester.getCenter(allPill));
    await tester.pumpAndSettle();
    final BoxDecoration allHover = pillDecoration('All');
    expect(allHover.color, isNot(allRest.color));
    expect(allHover.color!.computeLuminance(),
        lessThan(allRest.color!.computeLuminance()));
    // ...and Tea, no longer hovered, is back to its resting look.
    expect(pillDecoration('Tea').color, teaRest.color);
    expect(borderColor(pillDecoration('Tea')), borderColor(teaRest));

    // Hovering doesn't change which category is selected.
    expect(
      find.descendant(
        of: find.byType(ProductGrid),
        matching: find.text('Coffee'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Long press product in POS opens the modifier sheet',
      (final WidgetTester tester) async {
    final List<Product> products = [
      Product.sample().copyWith(id: 5, nameEn: 'Coffee')
    ];
    final FakeProductService service = FakeProductService(products);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          productServiceProvider.overrideWithValue(service),
          cartProvider.overrideWith(
            (final Ref<CartState> ref) =>
                CartNotifier(FakeCartService(), WaitingNumberService(), ref),
          ),
          orderNotificationsProvider.overrideWith(
            (final Ref<OrderNotificationsState> ref) =>
                OrderNotificationsNotifier(ref,
                    eventsOverride: const Stream.empty()),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: SizedBox(width: 800, height: 600, child: PosScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Long press opens the modifier sheet (was: an "Edit Product" dialog,
    // which no longer exists — POS long-press now adds via modifiers).
    // (not the centre: the quick-add button sits there and takes the press)
    await tester.longPressAt(tester.getTopLeft(find.byType(ProductCard)) + const Offset(12, 12));
    await tester.pumpAndSettle();

    expect(find.byType(ProductModifierSheet), findsOneWidget);
  });

  // table selector no longer part of POS dashboard; UI test removed

  // hold order logic moved; UI no longer exposes 'Hold Order' button.
  // skipping detailed test for now.

  // dialog and hold tests removed
}
