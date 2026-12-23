// The product form never changes the cost of an existing product: the field is read-only while editing, a save sends the cost on
// record, and "Adjust cost" (a reason is required) is the one deliberate way to change it. Creating a product still sets the cost.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/models/auth_models.dart';
import 'package:frontend_flutter_mobile_app/core/providers/auth_provider.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/modifier_models.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/product_models.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/unit_models.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/item_management_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/category_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/demo_product_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/modifier_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/product_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/unit_service.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Products extends ProductService {
  final List<Product> store = [];
  final List<(int, double, String)> costAdjustments = [];
  int updateCalls = 0;
  Object? adjustCostError;

  @override
  Future<List<Product>> getProducts({String? query, int? categoryId, int page = 0, int size = 20}) async => store;

  @override
  Future<Product> updateProduct(Product product) async {
    updateCalls++;
    final i = store.indexWhere((p) => p.id == product.id);
    store[i] = product;
    return product;
  }

  @override
  Future<Product> adjustCost(int id, double newCost, String reason) async {
    final error = adjustCostError;
    if (error != null) throw error;
    costAdjustments.add((id, newCost, reason));
    final i = store.indexWhere((p) => p.id == id);
    store[i] = store[i].copyWith(cost: newCost);
    return store[i];
  }

  @override
  Future<List<Category>> getCategories() async => [];

  @override
  Future<List<Product>> getPopularProducts({int limit = 10}) async => [];

  @override
  Future<List<Product>> getLowStockProducts() async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Categories implements CategoryService {
  @override
  Future<List<Category>> list() async => [Category(id: 4, nameEn: 'Drinks', nameKm: 'Drinks', active: true)];
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _Units implements UnitService {
  @override
  Future<List<Unit>> list({String query = '', bool? active, int page = 0, int size = 200}) async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _Modifiers implements ModifierService {
  @override
  Future<List<ModifierGroupResponse>> getGroups() async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

const _costManagerUser = User(
  id: 1,
  email: 'manager@kaknnea.local',
  fullName: 'Manager',
  roles: ['MANAGER'],
  permissions: [
    'CATALOG_ITEMS_VIEW',
    'CATALOG_ITEMS_CREATE',
    'CATALOG_ITEMS_EDIT',
    'CATALOG_ITEMS_COST_ADJUST',
    'COST_VIEW',
  ],
);

Widget _app(ProductService products, {User user = _costManagerUser}) => ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(user),
        productServiceProvider.overrideWithValue(products),
        categoryServiceProvider.overrideWithValue(_Categories()),
        unitServiceProvider.overrideWithValue(_Units()),
        modifierServiceProvider.overrideWithValue(_Modifiers()),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: const ItemManagementScreen(),
      ),
    );

EditableText _costField(WidgetTester tester) =>
    tester.widget<EditableText>(find.descendant(of: find.widgetWithText(TextFormField, 'Cost'), matching: find.byType(EditableText)));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<_Products> openEdit(WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final products = _Products()
      ..store.add(Product.sample().copyWith(id: 1, nameEn: 'Flour', nameKm: 'Flour', price: 5, cost: 2.86, categoryId: 4));
    await tester.pumpWidget(_app(products));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Flour'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Item'), findsOneWidget);
    return products;
  }

  testWidgets('editing: the cost is read-only, shows the current cost, and Save sends that same cost', (tester) async {
    final products = await openEdit(tester);
    expect(_costField(tester).readOnly, isTrue);
    expect(_costField(tester).controller.text, '2.86');
    expect(find.text('Adjust cost'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'Name (English) *'), 'Flour 1kg');
    await tester.tap(find.text('Update Item'));
    await tester.pumpAndSettle();
    expect(products.updateCalls, 1);
    expect(products.store.first.cost, 2.86);
  });

  testWidgets('creating: the cost is an ordinary editable field and there is no Adjust cost action', (tester) async {
    tester.view.physicalSize = const Size(412, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(_Products()));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add).first);
    await tester.pumpAndSettle();
    expect(find.text('New Item'), findsOneWidget);
    expect(_costField(tester).readOnly, isFalse);
    expect(find.text('Adjust cost'), findsNothing);
  });

  testWidgets('Adjust cost needs a reason, then calls the cost endpoint (not the product update) and shows the new cost', (tester) async {
    final products = await openEdit(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Adjust cost'));
    await tester.pumpAndSettle();
    expect(find.text('Current cost: 2.86'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'New cost *'), '3.10');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('Required'), findsOneWidget);
    expect(products.costAdjustments, isEmpty);

    await tester.enterText(find.widgetWithText(TextFormField, 'Reason *'), 'Supplier price list changed');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(products.costAdjustments, [(1, 3.10, 'Supplier price list changed')]);
    expect(products.updateCalls, 0);
    expect(_costField(tester).controller.text, '3.10');
  });

  testWidgets('Adjust cost: a 403 shows the permission message, not the raw error, and changes nothing', (tester) async {
    final products = await openEdit(tester);
    products.adjustCostError = ApiException('Access Denied', statusCode: 403);
    await tester.tap(find.widgetWithText(TextButton, 'Adjust cost'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'New cost *'), '3.10');
    await tester.enterText(find.widgetWithText(TextFormField, 'Reason *'), 'Supplier price list changed');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.textContaining('do not have permission to adjust product cost'), findsOneWidget);
    expect(find.textContaining('Access Denied'), findsNothing);
    expect(products.costAdjustments, isEmpty);
    expect(_costField(tester).controller.text, '2.86', reason: 'the displayed cost stays the cost on record');
  });

  testWidgets('Adjust cost: any other failure still shows the generic save error', (tester) async {
    final products = await openEdit(tester);
    products.adjustCostError = ApiException('Server exploded', statusCode: 500);
    await tester.tap(find.widgetWithText(TextButton, 'Adjust cost'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'New cost *'), '3.10');
    await tester.enterText(find.widgetWithText(TextFormField, 'Reason *'), 'x');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Server exploded'), findsOneWidget);
    expect(find.textContaining('do not have permission'), findsNothing);
  });

  testWidgets('hides Cost field and Adjust cost when user lacks COST_VIEW', (tester) async {
    tester.view.physicalSize = const Size(412, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final products = _Products()
      ..store.add(Product.sample().copyWith(id: 1, nameEn: 'Flour', nameKm: 'Flour', price: 5, cost: 2.86, categoryId: 4));
    await tester.pumpWidget(_app(
      products,
      user: const User(
        id: 2,
        email: 'clerk@kaknnea.local',
        fullName: 'Clerk',
        roles: ['CASHIER'],
        permissions: ['CATALOG_ITEMS_VIEW', 'CATALOG_ITEMS_EDIT'],
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Flour'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, 'Cost'), findsNothing);
    expect(find.text('Adjust cost'), findsNothing);
  });
}
