// Regression coverage for: a newly created category not appearing until a
// manual refresh.
//
// The categories screen and the sale screen's filter tabs must read the SAME
// cached list (`categoriesProvider`). The bug was that the screen wrote
// through `CategoryService` directly while holding its own local list, so a
// create refreshed only that screen and left the shared cache stale for
// every other watcher — the sale screen's tabs stayed out of date until the
// app restarted or the user hit refresh.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'fixtures/role_permissions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/category_provider.dart';
import 'package:frontend_flutter_pos/features/pos/screens/category_management_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/category_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/demo_product_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/product_service.dart';

import 'test_l10n_helper.dart';

/// Backs the shared provider's reads. Its list is the single source of
/// truth the test inspects, so a create followed by a reload is observable.
class _FakeProductService extends ProductService {
  _FakeProductService(this.categories);

  final List<Category> categories;

  @override
  Future<List<Category>> getCategories() async => List<Category>.of(categories);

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

/// Records writes and appends the created category to the shared list, the
/// way the real backend would.
class _FakeCategoryService extends CategoryService {
  _FakeCategoryService(this.categories) : super(ApiService());

  final List<Category> categories;
  final List<Map<String, dynamic>> created = [];

  @override
  Future<Category> create(Map<String, dynamic> data) async {
    created.add(data);
    final category = Category(
      id: categories.length + 1,
      nameEn: data['nameEn'] as String,
      nameKm: data['nameKm'] as String,
      active: data['active'] as bool? ?? true,
    );
    categories.add(category);
    return category;
  }
}

void main() {
  testWidgets(
      'creating a category refreshes the shared list immediately — no '
      'manual refresh needed', (tester) async {
    // Backend-like state with one existing category.
    final categories = <Category>[
      Category(id: 1, nameEn: 'Food', nameKm: 'អាហារ', active: true),
    ];
    final productService = _FakeProductService(categories);
    final categoryService = _FakeCategoryService(categories);

    // A stand-in for the sale screen's filter tabs: anything watching the
    // shared provider. Captured below so the test can assert on it after
    // the create — this is the state that used to go stale.
    AsyncValue<List<Category>>? watchedState;

    final container = ProviderContainer(overrides: <Override>[
      currentUserProvider.overrideWith((ref) => kManagerUser),
      productServiceProvider.overrideWithValue(productService),
      categoryServiceProvider.overrideWithValue(categoryService),
    ]);
    addTearDown(container.dispose);

    container.listen<AsyncValue<List<Category>>>(
      categoriesProvider,
      (_, next) => watchedState = next,
      fireImmediately: true,
    );
    await container.read(categoriesProvider.notifier).loadCategories();

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: const CategoryManagementScreen(),
      ),
    ));
    await tester.pumpAndSettle();

    // Only the pre-existing category so far, in both the screen and the
    // shared state.
    expect(find.text('Food'), findsOneWidget);
    expect(
        watchedState!.value!.map((c) => c.nameEn), isNot(contains('Drinks')));

    // Create a new category through the screen.
    await tester.tap(find.text('Add Category'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'Drinks');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(categoryService.created, hasLength(1),
        reason: 'the form must write through the category service');

    // The screen shows it. Two matches: the row's title (nameEn) and its
    // subtitle, since the form defaults an empty Khmer name to the English
    // one — see the form's `_save`.
    expect(find.text('Drinks'), findsNWidgets(2));

    // ...AND the shared cached list every other screen watches was
    // reloaded, which is the actual fix: without it the sale screen's
    // filter tabs stayed stale until a manual refresh.
    expect(
      watchedState!.value!.map((c) => c.nameEn),
      contains('Drinks'),
      reason: 'a newly created category must reach the shared '
          'categoriesProvider immediately, so the sale screen filter tabs '
          'update without a manual refresh',
    );
  });

  group('level 3 permissions: the category buttons', () {
    User who(List<String> p) => User(id: 3, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: p);

    Future<void> open(WidgetTester tester, User user) async {
      final categories = <Category>[Category(id: 1, nameEn: 'Food', nameKm: 'អាហារ', active: true)];
      final container = ProviderContainer(overrides: <Override>[
        currentUserProvider.overrideWith((ref) => user),
        productServiceProvider.overrideWithValue(_FakeProductService(categories)),
        categoryServiceProvider.overrideWithValue(_FakeCategoryService(categories)),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: const CategoryManagementScreen(),
        ),
      ));
      await tester.pumpAndSettle();
    }

    bool switchEnabled(WidgetTester t) => t.widget<Switch>(find.byType(Switch)).onChanged != null;

    testWidgets('_VIEW alone: the category is listed - no add button, the switch cannot move, a tap opens nothing', (tester) async {
      await open(tester, who(['CATALOG_CATEGORIES_VIEW']));
      expect(find.text('Food'), findsOneWidget);
      expect(find.text('Add Category'), findsNothing);
      expect(switchEnabled(tester), isFalse);
      await tester.tap(find.text('Food'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing, reason: 'the editor did not open');
    });

    testWidgets('CREATE alone offers Add Category, but not the switch or the editor', (tester) async {
      await open(tester, who(['CATALOG_CATEGORIES_VIEW', 'CATALOG_CATEGORIES_CREATE']));
      expect(find.text('Add Category'), findsOneWidget);
      expect(switchEnabled(tester), isFalse);
    });

    testWidgets('EDIT alone lets the switch move and the row open, but has no Add Category', (tester) async {
      await open(tester, who(['CATALOG_CATEGORIES_VIEW', 'CATALOG_CATEGORIES_EDIT']));
      expect(find.text('Add Category'), findsNothing);
      expect(switchEnabled(tester), isTrue);
      await tester.tap(find.text('Food'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsWidgets, reason: 'the editor opened');
    });

    testWidgets('the retired PERM_CATEGORY_MANAGE opens neither add nor edit', (tester) async {
      await open(tester, who(['CATALOG_CATEGORIES_VIEW', 'PERM_CATEGORY_MANAGE']));
      expect(find.text('Add Category'), findsNothing);
      expect(switchEnabled(tester), isFalse);
    });
  });
}
