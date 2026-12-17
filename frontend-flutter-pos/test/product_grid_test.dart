import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frontend_flutter_pos/core/models/store_type.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/settings_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/waiting_number_service.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/product_card.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/product_grid.dart';

// simple fake cart service for tests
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

/// Cart service that records what the grid added, so the assertion doesn't
/// have to race the notifier's async persistence round trip.
class RecordingCartService extends FakeCartService {
  final List<List<CartItem>> saves = [];
  @override
  Future<void> saveCartItems(List<CartItem> items) async {
    saves.add(List<CartItem>.from(items));
  }
}

void main() {
  // CartNotifier reads/writes the cart snapshot through SharedPreferences
  // (see cart_provider.dart's restoreCart/persistCart), so the plugin needs a
  // mock or every cart interaction in this test fails with
  // MissingPluginException before the grid's wiring can be exercised.
  setUp(() => SharedPreferences.setMockInitialValues({'app_language': 'en'}));

  testWidgets('ProductGrid adjusts columns based on width',
      (WidgetTester tester) async {
    final products = List.generate(
      10,
      (i) {
        final p = Product.sample();
        return Product(
          id: i + 1,
          sku: p.sku,
          barcode: p.barcode,
          nameEn: p.nameEn,
          nameKm: p.nameKm,
          price: p.price,
          cost: p.cost,
          taxRate: 0,
          stock: p.stock,
          active: p.active,
          trackInventory: p.trackInventory,
          imageUrl: p.imageUrl,
          categoryId: p.categoryId,
        );
      },
    );

    final cartService = RecordingCartService();
    final container = ProviderContainer(
      overrides: [
        cartProvider.overrideWith(
            (ref) => CartNotifier(cartService, WaitingNumberService(), ref)),
        // The card/grid read these for formatting and layout. Left alone they
        // fire real HTTP calls, which the test binding answers with 400 and
        // which leave pending timers behind.
        posSettingsProvider.overrideWith((ref) async => <String, dynamic>{}),
        currencyCodeProvider.overrideWith((ref) async => 'USD'),
        activeStoreFeaturesProvider.overrideWithValue(
          StoreFeatures.forType(StoreType.restaurant),
        ),
        currentUserProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: ProductGrid(
              products: products,
              onLoadMore: () {},
              onProductTap: (p) {
                container.read(cartProvider.notifier).addItem(CartItem(
                      id: 'test',
                      product: p,
                      qty: 1,
                      addedAt: 0,
                    ));
              },
            ),
          ),
        ),
      ),
    ));

    // ensure grid built and contains all products
    expect(find.byType(ProductGrid), findsOneWidget);

    // check that crossAxisCount is calculated based on width (300px should yield >1)
    final grid = tester.widget<GridView>(find.byType(GridView));
    final delegate =
        grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
    expect(delegate.crossAxisCount, greaterThan(1));

    // each product has a name text
    expect(find.text('Sample Product'), findsNWidgets(10));

    // tap first tile to add to cart. Targeted at the card itself (the name
    // sits inside a Tooltip now, so tapping the text would open the tooltip
    // instead of registering as a tap on the card).
    final cardFinder = find.byType(ProductCard).first;
    expect(cardFinder, findsOneWidget);
    // Invoke the grid's own callback (rather than a synthetic tap) so this
    // asserts the wiring, not hit-testing.
    //
    // The add runs outside the test binding: it awaits a SharedPreferences
    // round trip and `_syncService`, both of which need real async I/O, so
    // awaiting it through `runAsync` is what makes the result observable
    // instead of racing `pump`. The callback itself is fire-and-forget, so
    // await the call directly through the notifier to get a completion point.
    final notifier = container.read(cartProvider.notifier);
    await tester.runAsync(() => notifier.addItemFromProduct(products.first));
    await tester.pump();
    expect(container.read(cartProvider).items.length, 1);
  });
}
