// The "Inactive" pill shown for a toggled-off category must follow the
// app's live main color (PosTheme.primaryGreen) — same as every other
// status pill in the app — instead of a fixed grey regardless of what main
// color is picked in Settings.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/screens/category_management_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/demo_product_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/product_service.dart';

import 'test_l10n_helper.dart';

/// The screen reads the shared `categoriesProvider`, which loads through
/// [ProductService.getCategories] (the same `/api/categories` payload
/// `CategoryService.list()` returns, active and inactive alike).
class _FakeProductService extends ProductService {
  @override
  Future<List<Category>> getCategories() async => [
        Category(id: 1, nameEn: 'Food', nameKm: 'អាហារ', active: true),
        Category(id: 2, nameEn: 'Desserts', nameKm: 'បង្អែម', active: false),
      ];

  @override
  Future<List<Product>> getProducts(
          {String? query,
          int? categoryId,
          int page = 0,
          int size = 20}) async =>
      const <Product>[];

  @override
  Future<List<Product>> getPopularProducts({int limit = 10}) async =>
      const <Product>[];

  @override
  Future<List<Product>> getLowStockProducts() async => const <Product>[];

  @override
  Future<Product> createProduct(Product product) async => product;

  @override
  Future<Product> updateProduct(Product product) async => product;

  @override
  Future<void> deleteProduct(int id) async {}
}

void main() {
  testWidgets(
      "the inactive category's pill background/text track "
      'PosTheme.primaryGreen, not a fixed grey', (tester) async {
    addTearDown(() => PosTheme.applyMainColor(const Color(0xFF009688)));

    // A non-default main color, so a fixed-grey regression can't pass by
    // coincidentally matching the default teal.
    PosTheme.applyMainColor(const Color(0xFFFF9800)); // orange

    await tester.pumpWidget(ProviderScope(
      overrides: [
        productServiceProvider.overrideWithValue(_FakeProductService()),
      ],
      child: MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: const CategoryManagementScreen(),
      ),
    ));
    await tester.pumpAndSettle();

    // Only the inactive category ("Desserts") gets the pill at all.
    expect(find.text('Inactive'), findsOneWidget);

    final pillContainer = tester.widget<Container>(
      find.ancestor(
        of: find.text('Inactive'),
        matching: find.byType(Container),
      ),
    );
    final decoration = pillContainer.decoration as BoxDecoration;
    expect((decoration.color!.a - 0.12).abs() < 0.01, isTrue);
    expect(decoration.color!.r, PosTheme.primaryGreen.r);
    expect(decoration.color!.g, PosTheme.primaryGreen.g);
    expect(decoration.color!.b, PosTheme.primaryGreen.b);

    final label = tester.widget<Text>(find.text('Inactive'));
    expect(label.style!.color, PosTheme.primaryGreen);
  });
}
