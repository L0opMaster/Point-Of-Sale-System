import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/providers/language_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/product_models.dart';
import 'package:frontend_flutter_mobile_app/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/cart_page.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

Product _product(int id, String nameEn, String nameKm, double price) =>
    Product.fromJson({
      'id': id,
      'nameEn': nameEn,
      'nameKm': nameKm,
      'price': price,
      'active': true,
      'sellable': true,
      'trackInventory': false,
    });

ProviderContainer _container() {
  SharedPreferences.setMockInitialValues({});
  return ProviderContainer(
    overrides: [cartServiceProvider.overrideWithValue(LocalCartService())],
  );
}

void main() {
  test(
    'adding the same product merges into one line and totals add up',
    () async {
      final c = _container();
      addTearDown(c.dispose);
      final cart = c.read(cartProvider.notifier);
      final coffee = _product(1, 'Coffee', 'កាហ្វេ', 2.5);

      expect((await cart.addItemFromProduct(coffee)).ok, isTrue);
      expect((await cart.addItemFromProduct(coffee)).ok, isTrue);

      final state = c.read(cartProvider);
      expect(state.items.length, 1);
      expect(state.items.single.qty, 2);
      expect(state.total, 5.0);
    },
  );

  test('decrement to zero removes the line; clear empties the cart', () async {
    final c = _container();
    addTearDown(c.dispose);
    final cart = c.read(cartProvider.notifier);
    await cart.addItemFromProduct(_product(1, 'Coffee', 'កាហ្វេ', 2.5));
    await cart.addItemFromProduct(_product(2, 'Tea', 'តែ', 1.5));
    expect(c.read(cartProvider).items.length, 2);

    await cart.decrementItem(c.read(cartProvider).items.first.id);
    expect(c.read(cartProvider).items.length, 1);

    await cart.clear(releaseWaitingNumber: false);
    expect(c.read(cartProvider).items, isEmpty);
  });

  testWidgets('CartPage lists the lines and the total in Khmer and English', (
    tester,
  ) async {
    final c = _container();
    addTearDown(c.dispose);
    await c
        .read(cartProvider.notifier)
        .addItemFromProduct(_product(1, 'Coffee', 'កាហ្វេ', 2.5));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const CartPage(),
        ),
      ),
    );
    await tester.pump();

    // The app's default language is Khmer, so the Khmer name shows first.
    expect(find.text('កាហ្វេ'), findsOneWidget);
    await c.read(appLanguageProvider.notifier).setLanguage(AppLanguage.en);
    await tester.pump();
    expect(find.text('Coffee'), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.add).first);
    await tester.pump();
    expect(c.read(cartProvider).items.single.qty, 2);
    // Let any debounce timers started by cart changes finish.
    await tester.pump(const Duration(seconds: 5));
  });
}
