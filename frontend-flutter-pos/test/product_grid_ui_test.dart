import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/product_grid.dart';

import 'test_l10n_helper.dart';

/// Avoids a real network call from `CartNotifier`'s default `ApiCartService`
/// (this test has no server to talk to) — matches the fake used by
/// `product_grid_test.dart`/`cart_provider_resilience_test.dart`.
class _FakeCartService extends CartService {
  @override
  Future<void> clearCart() async {}
  @override
  Future<List<CartItem>> getCartItems() async => [];
  @override
  Future<void> removeCartItem(String id) async {}
  @override
  Future<void> saveCartItems(List<CartItem> items) async {}
}

void main() {
  setUp(() {
    // CartNotifier.restoreCart()/WaitingNumberService both touch
    // SharedPreferences on construction — without this it throws
    // MissingPluginException before the cart can be mutated at all.
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('ProductCard shows placeholder icon, stock badge and quick-add',
      (tester) async {
    // choose a name that will map to a specific placeholder icon so the test
    // is deterministic
    final product = Product.sample().copyWith(
      imageUrl: '',
      stock: 3,
      nameEn: 'coffee bean',
    );

    final container = ProviderContainer(overrides: [
      cartServiceProvider.overrideWithValue(_FakeCartService()),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: Scaffold(
          body: ProductGrid(
            products: [product],
            onLoadMore: () {},
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // placeholder icon for category 1 (coffee) is a Material icon, not text
    expect(find.byIcon(Icons.local_cafe), findsOneWidget);
    expect(find.text('coffee bean'), findsOneWidget);
    // "3" is low-stock (<= the product's lowStockThreshold), so it legitimately
    // renders twice: once in the corner low-stock badge, once next to the price.
    expect(find.text('3'), findsWidgets);

    // quick-add button exists and tapping it adds the product to the cart
    // (tap/quick-add always route through CartNotifier.addItemFromProduct,
    // never through ProductGrid.onProductTap — that callback only backs
    // long-press, per product_grid.dart).
    final addButton = find.byIcon(Icons.add);
    expect(addButton, findsOneWidget);
    expect(container.read(cartProvider).items, isEmpty);
    await tester.tap(addButton);
    await tester.pumpAndSettle();
    expect(container.read(cartProvider).items, hasLength(1));
    expect(container.read(cartProvider).items.first.product.id, product.id);
  });

  testWidgets('ProductCard overlays out-of-stock message when stock is zero',
      (tester) async {
    final product = Product.sample().copyWith(
      imageUrl: '',
      stock: 0,
      nameEn: 'SoldOut',
    );

    bool tapped = false;
    await tester.pumpWidget(ProviderScope(child: MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: Scaffold(
        body: ProductGrid(
          products: [product],
          onLoadMore: () {},
          onProductTap: (_) {
            tapped = true;
          },
        ),
      ),
    )));
    await tester.pumpAndSettle();

    expect(find.text('Out of Stock'), findsOneWidget);
    // quick-add should not appear
    expect(find.byIcon(Icons.add), findsNothing);
    // tapping product should also not trigger callback
    await tester.tap(find.text('SoldOut'));
    expect(tapped, isFalse);
  });
}
