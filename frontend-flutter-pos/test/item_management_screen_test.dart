import 'fixtures/role_permissions.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/screens/item_management_screen.dart';
import 'package:frontend_flutter_pos/features/inventory/widgets/store_picker_field.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:frontend_flutter_pos/features/pos/providers/product_provider.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/services/demo_product_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/modifier_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/unit_models.dart';
import 'package:frontend_flutter_pos/features/pos/services/category_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/modifier_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/product_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/unit_service.dart';

import 'test_l10n_helper.dart';

/// Counts every product fetch and can fail chosen pages, to prove the screen never retries in a loop.
class CountingProductService extends ProductService {
  CountingProductService({this.failFirstPage = false, this.failSecondPage = false, this.firstPageSize = 48});

  bool failFirstPage;
  bool failSecondPage;
  final int firstPageSize;
  final List<int> pagesRequested = [];
  final List<Category> categories = [];

  @override
  Future<List<Product>> getProducts({String? query, int? categoryId, int page = 0, int size = 20}) async {
    pagesRequested.add(page);
    if (page == 0 && failFirstPage) throw Exception('server down');
    if (page == 1 && failSecondPage) throw Exception('page two failed');
    if (page == 0) {
      return [for (var i = 0; i < firstPageSize; i++) Product.sample().copyWith(id: i + 1, nameEn: 'Item ${i + 1}')];
    }
    return [Product.sample().copyWith(id: 1000, nameEn: 'Last item')];
  }

  @override
  Future<List<Category>> getCategories() async => categories;

  @override
  Future<List<Product>> getPopularProducts({int limit = 10}) async => [];

  @override
  Future<List<Product>> getLowStockProducts() async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A fake product service that returns a fixed list of products or throws.
/// It can also supply mock categories when needed by the UI.
class FakeProductService extends ProductService {
  final List<Product> products;
  final bool shouldFail;
  final List<Category> categories;
  FakeProductService({
    this.products = const [],
    this.shouldFail = false,
    this.categories = const [],
  });

  @override
  Future<List<Product>> getProducts({
    String? query,
    int? categoryId,
    int page = 0,
    int size = 20,
  }) async {
    if (shouldFail) throw Exception('failure');
    return products;
  }

  @override
  Future<List<Category>> getCategories() async => categories;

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

/// Mutable fake that stores created products and returns them on getProducts
class _MutableFakeProductService extends ProductService {
  final List<Product> _store = [];
  final List<Product> createdProducts = [];
  final List<Category> categories = [];

  @override
  Future<List<Product>> getProducts({
    String? query,
    int? categoryId,
    int page = 0,
    int size = 20,
  }) async {
    return _store;
  }

  @override
  Future<Product> createProduct(Product product) async {
    final created = product.copyWith(id: _store.length + 1);
    _store.add(created);
    createdProducts.add(created);
    return created;
  }

  @override
  Future<Product> updateProduct(Product product) async {
    updateCalls++;
    final index = _store.indexWhere((p) => p.id == product.id);
    if (index != -1) {
      _store[index] = product;
    }
    return product;
  }

  @override
  Future<void> deleteProduct(int id) async {
    _store.removeWhere((p) => p.id == id);
  }

  final List<(int, double, String)> costAdjustments = [];
  int updateCalls = 0;
  Object? adjustCostError;

  @override
  Future<Product> adjustCost(int id, double newCost, String reason) async {
    final error = adjustCostError;
    if (error != null) throw error;
    costAdjustments.add((id, newCost, reason));
    final i = _store.indexWhere((p) => p.id == id);
    _store[i] = _store[i].copyWith(cost: newCost);
    return _store[i];
  }

  @override
  Future<List<Category>> getCategories() async => categories;

  @override
  Future<List<Product>> getPopularProducts({int limit = 10}) async => [];

  @override
  Future<List<Product>> getLowStockProducts() async => [];
}

/// The product form also loads categories, units and modifier groups from their own services.
class _FakeCategories implements CategoryService {
  _FakeCategories(this.cats);
  final List<Category> cats;
  @override
  Future<List<Category>> list() async => cats;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _FakeUnits implements UnitService {
  @override
  Future<List<Unit>> list({String query = '', bool? active, int page = 0, int size = 200}) async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _FakeModifiers implements ModifierService {
  @override
  Future<List<ModifierGroupResponse>> getGroups() async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

Widget _app(ProductService service, {List<Category> categories = const [], List<String> permissions = kManagerPermissions}) => ProviderScope(
      overrides: [
        productServiceProvider.overrideWithValue(service),
        currentUserProvider.overrideWithValue(User(id: 1, email: 'manager@k', fullName: 'Manager', roles: const ['MANAGER'], permissions: permissions)),
        categoryServiceProvider.overrideWithValue(_FakeCategories(categories)),
        unitServiceProvider.overrideWithValue(_FakeUnits()),
        modifierServiceProvider.overrideWithValue(_FakeModifiers()),
      ],
      child: const MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: ItemManagementScreen(),
      ),
    );

Future<void> _tall(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1000, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

ProductState _state(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(ItemManagementScreen))).read(productsProvider);

void main() {
  testWidgets('ItemManagementScreen shows loading and data', (tester) async {
    final service = FakeProductService(
        products: [Product.sample(), Product.sample().copyWith(id: 2)]);
    await tester.pumpWidget(_app(service));

    // initial loading state
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpAndSettle();

    // After load the screen lists the products in rows (the admin list views
    // items as a paginated list, not the POS product grid).
    expect(find.byType(ListView), findsWidgets);
    expect(find.text('Sample Product'), findsNWidgets(2));
  });

  testWidgets('ItemManagementScreen displays error', (tester) async {
    final service = FakeProductService(shouldFail: true);
    await tester.pumpWidget(_app(service));
    await tester.pumpAndSettle();
    expect(find.textContaining('failure'), findsOneWidget);
    expect(find.text('RETRY'), findsOneWidget);
  });

  group('a failing backend never causes a retry loop', () {
    testWidgets('first page fails: exactly one request, an error and a Retry button; Retry asks once more', (tester) async {
      final service = CountingProductService(failFirstPage: true);
      await tester.pumpWidget(_app(service));
      await tester.pumpAndSettle();

      expect(service.pagesRequested, [0], reason: 'one request, then stop');
      expect(find.textContaining('server down'), findsOneWidget);
      expect(find.text('RETRY'), findsOneWidget);

      // a long time passes: still no automatic retry
      await tester.pump(const Duration(minutes: 5));
      expect(service.pagesRequested, [0]);

      service.failFirstPage = false;
      await tester.tap(find.text('RETRY'));
      await tester.pumpAndSettle();
      expect(service.pagesRequested, hasLength(2));
      expect(find.text('RETRY'), findsNothing);
      expect(find.text('Item 1'), findsOneWidget);
    });

    testWidgets('a later page fails: loading stops, the products already loaded stay, Retry resumes and finishes', (tester) async {
      final service = CountingProductService(failSecondPage: true);
      await tester.pumpWidget(_app(service));
      await tester.pumpAndSettle();

      // a search makes the provider page the request (48 rows = a full page, so a next page is expected)
      await tester.enterText(find.byType(TextField).first, 'item');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(service.pagesRequested.where((p) => p == 1), hasLength(1), reason: 'the failed page is asked for once, not in a loop');
      expect(_state(tester).products, hasLength(48), reason: 'the first page stays on screen');
      expect(find.textContaining('page two failed'), findsOneWidget);
      expect(find.text('RETRY'), findsOneWidget);
      final asked = service.pagesRequested.length;
      await tester.pump(const Duration(minutes: 5));
      expect(service.pagesRequested.length, asked, reason: 'no automatic retry');

      service.failSecondPage = false;
      await tester.tap(find.text('RETRY'));
      await tester.pumpAndSettle();
      expect(_state(tester).products, hasLength(49));
      expect(_state(tester).hasMore, isFalse);
      expect(find.text('RETRY'), findsNothing);
    });
  });

  testWidgets('Add product form creates the product and the list reloads', (tester) async {
    await _tall(tester);
    final service = _MutableFakeProductService();
    await tester.pumpWidget(_app(service, categories: [Category(id: 4, nameEn: 'Drinks', nameKm: 'Drinks', active: true)]));
    await tester.pumpAndSettle();

    // initially empty: the list shows its "no items" state, not product rows
    expect(find.text('NewProd'), findsNothing);

    await tester.tap(find.byIcon(Icons.add).first);
    await tester.pumpAndSettle();
    expect(find.text('New Item'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'Name (English) *'), 'NewProd');
    await tester.enterText(find.widgetWithText(TextFormField, 'Name (Khmer) *'), 'NewProd');
    await tester.enterText(find.widgetWithText(TextFormField, 'SKU *'), 'SKU-NEW');
    await tester.enterText(find.widgetWithText(TextFormField, 'Barcode *'), 'BC-NEW');
    await tester.enterText(find.widgetWithText(TextFormField, 'Sell Price *'), '3.50');
    await tester.tap(find.byType(DropdownButtonFormField<int>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Drinks').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create Item'));
    await tester.pumpAndSettle();

    expect(service.createdProducts, hasLength(1));
    expect(service.createdProducts.single.price, 3.5);
    expect(find.text('NewProd'), findsOneWidget);
  });

  testWidgets('Tapping a product opens the edit form and saving updates it', (tester) async {
    await _tall(tester);
    final service = _MutableFakeProductService();
    await service.createProduct(
        Product.sample().copyWith(id: 1, nameEn: 'OldName', nameKm: 'OldName', price: 5, categoryId: 4));
    await tester.pumpWidget(_app(service, categories: [Category(id: 4, nameEn: 'Drinks', nameKm: 'Drinks', active: true)]));
    await tester.pumpAndSettle();
    expect(find.text('OldName'), findsOneWidget);

    await tester.tap(find.text('OldName'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Item'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'Name (English) *'), 'Updated');
    await tester.tap(find.text('Update Item'));
    await tester.pumpAndSettle();

    expect(service._store.first.nameEn, 'Updated');
    expect(find.text('Updated'), findsOneWidget);
  });

  group('product cost on the form', () {
    final drinks = [Category(id: 4, nameEn: 'Drinks', nameKm: 'Drinks', active: true)];

    Future<_MutableFakeProductService> openEdit(WidgetTester tester) async {
      await _tall(tester);
      final service = _MutableFakeProductService();
      await service.createProduct(
          Product.sample().copyWith(id: 1, nameEn: 'Flour', nameKm: 'Flour', price: 5, cost: 2.86, categoryId: 4));
      await tester.pumpWidget(_app(service, categories: drinks));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Flour'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Item'), findsOneWidget);
      return service;
    }

    EditableText costField(WidgetTester tester) =>
        tester.widget<EditableText>(find.descendant(of: find.widgetWithText(TextFormField, 'Cost'), matching: find.byType(EditableText)));

    testWidgets('editing: the cost is read-only, shows the current cost, and Save sends that same cost', (tester) async {
      final service = await openEdit(tester);
      expect(costField(tester).readOnly, isTrue);
      expect(costField(tester).controller.text, '2.86');
      expect(find.text('Adjust cost'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextFormField, 'Name (English) *'), 'Flour 1kg');
      await tester.tap(find.text('Update Item'));
      await tester.pumpAndSettle();
      expect(service.updateCalls, 1);
      expect(service._store.first.nameEn, 'Flour 1kg');
      expect(service._store.first.cost, 2.86, reason: 'the form never changes the cost');
    });

    testWidgets('without COST_VIEW the form has no Cost field and no Adjust cost action, and Save still works', (tester) async {
      await _tall(tester);
      final service = _MutableFakeProductService();
      await service.createProduct(
          Product.sample().copyWith(id: 1, nameEn: 'Flour', nameKm: 'Flour', price: 5, cost: 2.86, categoryId: 4));
      final noCost = kManagerPermissions.where((p) => p != 'COST_VIEW').toList();
      await tester.pumpWidget(_app(service, categories: drinks, permissions: noCost));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Flour'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Item'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Cost'), findsNothing);
      expect(find.text('Adjust cost'), findsNothing);
      await tester.enterText(find.widgetWithText(TextFormField, 'Name (English) *'), 'Flour 1kg');
      await tester.tap(find.text('Update Item'));
      await tester.pumpAndSettle();
      expect(service.updateCalls, 1);
      expect(service._store.first.cost, 2.86, reason: 'the cost on record is sent back unchanged');
    });

    testWidgets('creating: the cost is an ordinary editable field and there is no Adjust cost action', (tester) async {
      await _tall(tester);
      await tester.pumpWidget(_app(_MutableFakeProductService(), categories: drinks));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.add).first);
      await tester.pumpAndSettle();
      expect(find.text('New Item'), findsOneWidget);
      expect(costField(tester).readOnly, isFalse);
      expect(find.text('Adjust cost'), findsNothing);
    });

    testWidgets('Adjust cost needs a reason, then calls the cost endpoint (not the product update) and shows the new cost', (tester) async {
      final service = await openEdit(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Adjust cost'));
      await tester.pumpAndSettle();
      expect(find.text('Current cost: 2.86'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextFormField, 'New cost *'), '3.10');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(find.text('Required'), findsOneWidget, reason: 'no reason, no adjustment');
      expect(service.costAdjustments, isEmpty);

      await tester.enterText(find.widgetWithText(TextFormField, 'Reason *'), 'Supplier price list changed');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(service.costAdjustments, [(1, 3.10, 'Supplier price list changed')]);
      expect(service.updateCalls, 0, reason: 'a cost adjustment is not a product update');
      expect(costField(tester).controller.text, '3.10');
    });

    testWidgets('Adjust cost refuses a negative or non-numeric cost', (tester) async {
      final service = await openEdit(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Adjust cost'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Reason *'), 'x');
      for (final bad in ['-1', 'abc', '1.234']) {
        await tester.enterText(find.widgetWithText(TextFormField, 'New cost *'), bad);
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();
        expect(service.costAdjustments, isEmpty, reason: bad);
      }
    });

    testWidgets('Adjust cost: a 403 shows the permission message, not the raw error, and changes nothing', (tester) async {
      final service = await openEdit(tester);
      service.adjustCostError = ApiException('Access Denied', statusCode: 403);
      await tester.tap(find.widgetWithText(TextButton, 'Adjust cost'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'New cost *'), '3.10');
      await tester.enterText(find.widgetWithText(TextFormField, 'Reason *'), 'Supplier price list changed');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.textContaining('do not have permission to adjust product cost'), findsOneWidget);
      expect(find.textContaining('Access Denied'), findsNothing);
      expect(service.costAdjustments, isEmpty);
      expect(costField(tester).controller.text, '2.86', reason: 'the displayed cost stays the cost on record');
    });

    testWidgets('Adjust cost: any other failure still shows the generic save error', (tester) async {
      final service = await openEdit(tester);
      service.adjustCostError = ApiException('Server exploded', statusCode: 500);
      await tester.tap(find.widgetWithText(TextButton, 'Adjust cost'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'New cost *'), '3.10');
      await tester.enterText(find.widgetWithText(TextFormField, 'Reason *'), 'x');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Server exploded'), findsOneWidget);
      expect(find.textContaining('do not have permission'), findsNothing);
    });
  });

  testWidgets('Selecting a product and confirming Delete removes it', (tester) async {
    await _tall(tester);
    final service = _MutableFakeProductService();
    await service.createProduct(Product.sample().copyWith(id: 1, nameEn: 'ToDelete'));
    await tester.pumpWidget(_app(service));
    await tester.pumpAndSettle();
    expect(find.text('ToDelete'), findsOneWidget);

    // the row's own checkbox (the header one selects the whole page)
    await tester.tap(find.byType(Checkbox).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    expect(find.text('Delete items'), findsOneWidget);
    await tester.tap(find.text('DELETE'));
    await tester.pumpAndSettle();

    expect(service._store, isEmpty);
    expect(find.text('ToDelete'), findsNothing);
  });

  group('level 3 permissions: the item buttons', () {
    final drinks = [Category(id: 4, nameEn: 'Drinks', nameKm: 'Drinks', active: true)];
    final deleteTooltip = AppLocalizationsEn().itemManagementDeleteSelectedItemsTooltip;

    Future<_MutableFakeProductService> openList(WidgetTester tester, List<String> permissions, {bool tracked = false}) async {
      await _tall(tester);
      final service = _MutableFakeProductService();
      await service.createProduct(Product.sample()
          .copyWith(id: 1, nameEn: 'Flour', nameKm: 'Flour', price: 5, cost: 2.86, categoryId: 4, trackInventory: tracked));
      await tester.pumpWidget(_app(service, categories: drinks, permissions: permissions));
      await tester.pumpAndSettle();
      return service;
    }

    testWidgets('_VIEW alone: the item is listed - no Add Item, no delete, and a tap does not open the editor', (tester) async {
      await openList(tester, ['CATALOG_ITEMS_VIEW']);
      expect(find.text('Flour'), findsOneWidget);
      expect(find.byIcon(Icons.add), findsNothing);
      expect(find.byTooltip(deleteTooltip), findsNothing);
      await tester.tap(find.text('Flour'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Item'), findsNothing);
    });

    testWidgets('CREATE alone offers Add Item, not delete or edit', (tester) async {
      await openList(tester, ['CATALOG_ITEMS_VIEW', 'CATALOG_ITEMS_CREATE']);
      expect(find.byIcon(Icons.add), findsWidgets);
      expect(find.byTooltip(deleteTooltip), findsNothing);
      await tester.tap(find.text('Flour'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Item'), findsNothing);
    });

    testWidgets('EDIT alone opens the editor, with no Add Item and no delete', (tester) async {
      await openList(tester, ['CATALOG_ITEMS_VIEW', 'CATALOG_ITEMS_EDIT']);
      expect(find.byIcon(Icons.add), findsNothing);
      expect(find.byTooltip(deleteTooltip), findsNothing);
      await tester.tap(find.text('Flour'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Item'), findsOneWidget);
    });

    testWidgets('DELETE alone offers the delete button only', (tester) async {
      await openList(tester, ['CATALOG_ITEMS_VIEW', 'CATALOG_ITEMS_DELETE']);
      expect(find.byTooltip(deleteTooltip), findsOneWidget);
      expect(find.byIcon(Icons.add), findsNothing);
    });

    testWidgets('the retired PRODUCT_MANAGE opens no Add, Edit or Delete', (tester) async {
      await openList(tester, ['CATALOG_ITEMS_VIEW', 'PRODUCT_MANAGE']);
      expect(find.byIcon(Icons.add), findsNothing);
      expect(find.byTooltip(deleteTooltip), findsNothing);
      await tester.tap(find.text('Flour'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Item'), findsNothing);
    });

    testWidgets('Adjust cost needs CATALOG_ITEMS_COST_ADJUST on top of COST_VIEW', (tester) async {
      await openList(tester, ['CATALOG_ITEMS_VIEW', 'CATALOG_ITEMS_EDIT', 'COST_VIEW']);
      await tester.tap(find.text('Flour'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, 'Cost'), findsOneWidget, reason: 'COST_VIEW still shows the cost');
      expect(find.text('Adjust cost'), findsNothing);
    });

    testWidgets('COST_ADJUST offers it', (tester) async {
      await openList(tester, ['CATALOG_ITEMS_VIEW', 'CATALOG_ITEMS_EDIT', 'COST_VIEW', 'CATALOG_ITEMS_COST_ADJUST']);
      await tester.tap(find.text('Flour'));
      await tester.pumpAndSettle();
      expect(find.text('Adjust cost'), findsOneWidget);
    });

    testWidgets('COST_ADJUST without COST_VIEW still shows nothing: the cost stays hidden', (tester) async {
      await openList(tester, ['CATALOG_ITEMS_VIEW', 'CATALOG_ITEMS_EDIT', 'CATALOG_ITEMS_COST_ADJUST']);
      await tester.tap(find.text('Flour'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, 'Cost'), findsNothing);
      expect(find.text('Adjust cost'), findsNothing);
    });

    Future<void> openCreateForm(WidgetTester tester, List<String> permissions) async {
      await openList(tester, permissions);
      await tester.tap(find.byIcon(Icons.add).first);
      await tester.pumpAndSettle();
      expect(find.text('New Item'), findsOneWidget);
      await tester.tap(find.text('Track inventory'));
      await tester.pumpAndSettle();
    }

    testWidgets('creating without a stock permission: no Initial Stock field and no store picker', (tester) async {
      await openCreateForm(tester, ['CATALOG_ITEMS_VIEW', 'CATALOG_ITEMS_CREATE']);
      expect(find.widgetWithText(TextFormField, AppLocalizationsEn().itemManagementLowStockAlertLabel), findsOneWidget, reason: 'the rest of the stock section is still there');
      expect(find.widgetWithText(TextFormField, 'Initial Stock'), findsNothing);
      expect(find.byType(StorePickerField), findsNothing);
    });

    testWidgets('creating with INV_ADJUSTMENTS_STOCK_IN: Initial Stock and the store picker are offered', (tester) async {
      await openCreateForm(tester, ['CATALOG_ITEMS_VIEW', 'CATALOG_ITEMS_CREATE', 'INV_ADJUSTMENTS_STOCK_IN']);
      expect(find.widgetWithText(TextFormField, 'Initial Stock'), findsOneWidget);
      expect(find.byType(StorePickerField), findsOneWidget);
    });

    testWidgets('creating with the retired INVENTORY_ADJUST: no opening stock is offered', (tester) async {
      await openCreateForm(tester, ['CATALOG_ITEMS_VIEW', 'CATALOG_ITEMS_CREATE', 'INVENTORY_ADJUST']);
      expect(find.widgetWithText(TextFormField, 'Initial Stock'), findsNothing);
    });

    testWidgets('creating with the purged INVENTORY_MANAGE: no opening stock is offered', (tester) async {
      await openCreateForm(tester, ['CATALOG_ITEMS_VIEW', 'CATALOG_ITEMS_CREATE', 'INVENTORY_MANAGE']);
      expect(find.widgetWithText(TextFormField, 'Initial Stock'), findsNothing);
    });

    testWidgets('a stock permission does not give the right to create (only the field)', (tester) async {
      await openList(tester, ['CATALOG_ITEMS_VIEW', 'INV_ADJUSTMENTS_STOCK_IN']);
      expect(find.byIcon(Icons.add), findsNothing);
    });

    testWidgets('editing shows the item\'s current stock whatever the stock permissions', (tester) async {
      await openList(tester, ['CATALOG_ITEMS_VIEW', 'CATALOG_ITEMS_EDIT'], tracked: true);
      await tester.tap(find.text('Flour'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Item'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Initial Stock'), findsOneWidget);
    });

    testWidgets('a new tracked item saved without a stock permission is sent with no opening stock', (tester) async {
      await _tall(tester);
      final service = _MutableFakeProductService();
      await tester.pumpWidget(_app(service, categories: drinks, permissions: ['CATALOG_ITEMS_VIEW', 'CATALOG_ITEMS_CREATE']));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.add).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Track inventory'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Name (English) *'), 'NoStock');
      await tester.enterText(find.widgetWithText(TextFormField, 'Name (Khmer) *'), 'NoStock');
      await tester.enterText(find.widgetWithText(TextFormField, 'SKU *'), 'SKU-NS');
      await tester.enterText(find.widgetWithText(TextFormField, 'Barcode *'), 'BC-NS');
      await tester.enterText(find.widgetWithText(TextFormField, 'Sell Price *'), '3.50');
      await tester.tap(find.byType(DropdownButtonFormField<int>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Drinks').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create Item'));
      await tester.pumpAndSettle();
      expect(service.createdProducts, hasLength(1));
      expect(service.createdProducts.single.trackInventory, isTrue);
      expect(service.createdProducts.single.stock, 0);
    });
  });
}
