// The language menu's active-language row must read as a persistent
// "this is selected" indicator — a SOLID main-color background — not the
// translucent hover/press tint every other button/row in the app uses
// (see pos_theme.dart's hoverColor/splashColor/highlightColor doc comment).
// PopupMenuButton.initialValue paints its own translucent
// Theme.of(context).highlightColor box behind the matching item; these
// tests also cover that layer being fully hidden under ours, not bleeding
// through at the edges.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/core/providers/language_provider.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/order_notifications_provider.dart';
import 'package:frontend_flutter_pos/features/pos/screens/pos_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/demo_product_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/product_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/waiting_number_service.dart';

import 'test_l10n_helper.dart';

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

class _FakeProductService extends ProductService {
  @override
  Future<List<Product>> getProducts({
    String? query,
    int? categoryId,
    int page = 0,
    int size = 100,
  }) async =>
      const [];

  @override
  Future<List<Category>> getCategories() async => [];
  @override
  Future<List<Product>> getPopularProducts({int limit = 10}) async => [];
  @override
  Future<List<Product>> getLowStockProducts() async => [];
  @override
  Future<Product> createProduct(Product product) async => product;
  @override
  Future<Product> updateProduct(Product product) async => product;
  @override
  Future<void> deleteProduct(int id) async {}
}

/// Pins English (Khmer is the app default) and, unless [showSwitcher] is false,
/// turns the language button on (it is hidden by default).
Future<void> _pump(WidgetTester tester, {bool showSwitcher = true}) async {
  SharedPreferences.setMockInitialValues({
    'app_language': 'en',
    if (showSwitcher) 'pos_show_language_switcher': true,
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        productServiceProvider.overrideWithValue(_FakeProductService()),
        cartProvider.overrideWith(
          (ref) =>
              CartNotifier(_FakeCartService(), WaitingNumberService(), ref),
        ),
        orderNotificationsProvider.overrideWith(
          (ref) => OrderNotificationsNotifier(ref,
              eventsOverride: const Stream.empty()),
        ),
      ],
      child: MaterialApp(
        theme: PosTheme.lightTheme,
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: const SizedBox(width: 900, height: 700, child: PosScreen()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openLanguageMenu(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('language_switcher')));
  await tester.pumpAndSettle();
}

/// The full-bleed `Container` a language row's label sits in — see
/// `_languageMenuItem` (pos_screen.dart).
Container _rowContainer(WidgetTester tester, String label) {
  return tester.widget<Container>(
    find.ancestor(
      of: find.text(label),
      matching: find.byType(Container),
    ),
  );
}

void main() {
  tearDown(() => PosTheme.applyMainColor(const Color(0xFF009688)));

  testWidgets(
      'the active language (English, here the saved choice) has a SOLID main-color '
      'background — not the translucent hover tint', (tester) async {
    await _pump(tester);
    await _openLanguageMenu(tester);

    final english = _rowContainer(tester, 'English');
    expect(english.color, PosTheme.primaryGreen,
        reason: 'fully opaque, not a translucent overlay');
    expect((english.color as Color).a, 1.0);
  });

  testWidgets('the inactive language has NO background of its own',
      (tester) async {
    await _pump(tester);
    await _openLanguageMenu(tester);

    final khmer = _rowContainer(tester, 'Khmer');
    expect(khmer.color, Colors.transparent);
  });

  testWidgets(
      'label text is white on the solid background (contrast), the '
      'normal text color otherwise', (tester) async {
    await _pump(tester);
    await _openLanguageMenu(tester);

    final englishText = tester.widget<Text>(find.text('English'));
    final khmerText = tester.widget<Text>(find.text('Khmer'));
    expect(englishText.style?.color, Colors.white);
    expect(khmerText.style?.color, isNot(Colors.white));
  });

  testWidgets(
      'switching language moves the solid highlight to the newly '
      'active one', (tester) async {
    await _pump(tester);
    await _openLanguageMenu(tester);

    await tester.tap(find.text('Khmer'));
    await tester.pumpAndSettle();

    await _openLanguageMenu(tester);
    expect(_rowContainer(tester, 'Khmer').color, PosTheme.primaryGreen);
    expect(_rowContainer(tester, 'English').color, Colors.transparent);
  });

  testWidgets(
      'the solid background follows a changed main color, same as '
      'everywhere else it\'s used', (tester) async {
    const purple = Color(0xFF9C27B0);
    PosTheme.applyMainColor(purple);
    await _pump(tester);
    await _openLanguageMenu(tester);

    expect(_rowContainer(tester, 'English').color, purple);
  });

  testWidgets(
      'the translucent highlightColor layer PopupMenuButton.initialValue '
      'paints behind the active row is fully covered — no double-tint '
      'visible through the solid background', (tester) async {
    await _pump(tester);
    await _openLanguageMenu(tester);

    // The active row's own Container is opaque and reports the EXACT main
    // color, confirming the item is genuinely solid, not a lighter blend of
    // main color over the translucent highlightColor layer underneath.
    // Full-bleed coverage (nothing unpainted for that layer to show through
    // at the edges) additionally requires the OUTER PopupMenuItem's own
    // padding to be zero — the Container above has its own (nonzero)
    // padding for the label's breathing room, a separate thing.
    final english = _rowContainer(tester, 'English');
    expect(english.color, PosTheme.primaryGreen);
    expect(
      tester
          .widget<PopupMenuItem<AppLanguage>>(
            find.ancestor(
              of: find.text('English'),
              matching: find.byType(PopupMenuItem<AppLanguage>),
            ),
          )
          .padding,
      EdgeInsets.zero,
    );
  });

  testWidgets('the language button is hidden by default', (tester) async {
    await _pump(tester, showSwitcher: false);

    expect(find.byKey(const Key('language_switcher')), findsNothing);
  });

  testWidgets('the language button shows once it is turned on in settings',
      (tester) async {
    await _pump(tester);

    expect(find.byKey(const Key('language_switcher')), findsOneWidget);
  });
}
