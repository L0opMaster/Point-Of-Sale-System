// The Items screen's status dropdown (All statuses / Active / Inactive, on the
// toolbar row like the Tables screen's) and its sort switches (chips: All,
// Price, Stock, Name). The sort opens as "All" (price → stock → name);
// each switch is an independent on/off; "All" turns all three on, or all
// three off when they already are. Nothing is hidden by a sort.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'fixtures/role_permissions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/widgets/pos_filter_chip.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/screens/item_management_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/demo_product_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/product_service.dart';
import 'package:frontend_flutter_pos/features/pos/utils/item_list_options.dart';

import 'test_l10n_helper.dart';

Product _item(
  int id,
  String name, {
  required double price,
  double? stock, // null → the item doesn't use stock
  bool active = true,
  int categoryId = 1,
}) =>
    Product.sample().copyWith(
      id: id,
      nameEn: name,
      nameKm: name,
      price: price,
      stock: stock ?? 0,
      trackInventory: stock != null,
      active: active,
      categoryId: categoryId,
    );

class _FakeProductService extends ProductService {
  _FakeProductService(this._list, {this.categories = const []});

  final List<Product> _list;
  final List<Category> categories;
  final List<int?> requestedCategoryIds = [];

  @override
  Future<List<Product>> getProducts({
    String? query,
    int? categoryId,
    int page = 0,
    int size = 100,
  }) async {
    requestedCategoryIds.add(categoryId);
    if (categoryId == null) return [..._list];
    return _list.where((p) => p.categoryId == categoryId).toList();
  }

  @override
  Future<List<Category>> getCategories() async => categories;

  @override
  Future<List<Product>> getPopularProducts({int limit = 10}) async => const [];

  @override
  Future<List<Product>> getLowStockProducts() async => const [];

  @override
  Future<Product> createProduct(Product product) async => product;

  @override
  Future<Product> updateProduct(Product product) async => product;

  @override
  Future<void> deleteProduct(int id) async {}
}

/// Shuffled on purpose: this is "the current order" (sort off).
final _cake = _item(1, 'Cake', price: 3000, stock: 5);
final _water = _item(2, 'Water', price: 2000, stock: 3);
final _service = _item(3, 'Service fee', price: 2000); // doesn't use stock
final _coffee = _item(4, 'Coffee', price: 2000, stock: 8);
final _tea = _item(5, 'Tea', price: 2000, stock: 3);
final _five = [_cake, _water, _service, _coffee, _tea];

Future<_FakeProductServiceResult> _openWithCategories(
  WidgetTester tester,
  List<Product> products, {
  List<Category> categories = const [],
  Size size = const Size(1400, 1400),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final fake = _FakeProductService(products, categories: categories);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      currentUserProvider.overrideWith((ref) => kManagerUser),
      productServiceProvider.overrideWithValue(fake),
      currencyCodeProvider.overrideWith((ref) async => 'USD'),
    ],
    child: const MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: ItemManagementScreen(),
    ),
  ));
  await tester.pumpAndSettle();
  return _FakeProductServiceResult(fake);
}

class _FakeProductServiceResult {
  _FakeProductServiceResult(this.service);
  final _FakeProductService service;
}

Future<void> _open(
  WidgetTester tester,
  List<Product> products, {
  Size size = const Size(1400, 1400),
}) async {
  await _openWithCategories(tester, products, size: size);
}

/// The item names in the order they are listed on screen, top to bottom.
List<String> _listedNames(WidgetTester tester, Iterable<String> names) {
  final shown = [
    for (final n in names)
      if (find.text(n).evaluate().isNotEmpty) n,
  ];
  shown.sort((a, b) => tester
      .getTopLeft(find.text(a))
      .dy
      .compareTo(tester.getTopLeft(find.text(b)).dy));
  return shown;
}

const _allNames = ['Cake', 'Water', 'Service fee', 'Coffee', 'Tea'];

// The sort chips.
Finder _sortAllChip() => find.widgetWithText(PosFilterChip, 'All');
Finder _sortChip(String label) => find.widgetWithText(PosFilterChip, label);

// The status dropdown.
Finder get _statusDropdown => find.byType(DropdownButton<ItemStatusFilter?>);

/// Opens the status dropdown and picks [label].
Future<void> _pickStatus(WidgetTester tester, String label) async {
  await tester.tap(_statusDropdown);
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

bool _on(WidgetTester tester, Finder chip) =>
    tester.widget<PosFilterChip>(chip).selected;

Future<void> _tap(WidgetTester tester, Finder chip) async {
  await tester.tap(chip);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => PosTheme.applyMainColor(const Color(0xFF009688)));

  testWidgets(
      'opens with All (price → stock → name) on: cheapest first, then by '
      'stock, then by name', (tester) async {
    await _open(tester, _five);

    expect(_on(tester, _sortAllChip()), isTrue);
    expect(_on(tester, _sortChip('Price')), isTrue);
    expect(_on(tester, _sortChip('Stock')), isTrue);
    expect(_on(tester, _sortChip('Name')), isTrue);
    expect(find.text('All statuses'), findsOneWidget);

    expect(_listedNames(tester, _allNames),
        ['Tea', 'Water', 'Coffee', 'Service fee', 'Cake']);
    expect(find.text('Showing 5 of 5'), findsOneWidget);
  });

  testWidgets(
      'each switch is independent: turning Price off leaves stock → name '
      '(011), turning Stock off too leaves name only (001)', (tester) async {
    await _open(tester, _five);

    await _tap(tester, _sortChip('Price')); // 011
    expect(_on(tester, _sortChip('Price')), isFalse);
    expect(_on(tester, _sortChip('Stock')), isTrue);
    expect(_on(tester, _sortAllChip()), isFalse); // not all three any more
    expect(_listedNames(tester, _allNames),
        ['Tea', 'Water', 'Cake', 'Coffee', 'Service fee']);

    await _tap(tester, _sortChip('Stock')); // 001
    expect(_listedNames(tester, _allNames),
        ['Cake', 'Coffee', 'Service fee', 'Tea', 'Water']);

    await _tap(tester, _sortChip('Price')); // 101: price, then name
    expect(_listedNames(tester, _allNames),
        ['Coffee', 'Service fee', 'Tea', 'Water', 'Cake']);
  });

  testWidgets(
      'the All chip turns all three switches on, and off again when they '
      'already are — off means the list is in its current order',
      (tester) async {
    await _open(tester, _five);

    // Everything on → tap All → everything off: the current order.
    await _tap(tester, _sortAllChip());
    expect(_on(tester, _sortChip('Price')), isFalse);
    expect(_on(tester, _sortChip('Stock')), isFalse);
    expect(_on(tester, _sortChip('Name')), isFalse);
    expect(_on(tester, _sortAllChip()), isFalse);
    expect(_listedNames(tester, _allNames),
        ['Cake', 'Water', 'Service fee', 'Coffee', 'Tea']);

    // One switch on, then All → all three on.
    await _tap(tester, _sortChip('Name'));
    expect(_on(tester, _sortAllChip()), isFalse);
    await _tap(tester, _sortAllChip());
    expect(_on(tester, _sortAllChip()), isTrue);
    expect(_on(tester, _sortChip('Price')), isTrue);
    expect(_listedNames(tester, _allNames),
        ['Tea', 'Water', 'Coffee', 'Service fee', 'Cake']);
  });

  testWidgets('sorting never hides an item', (tester) async {
    await _open(tester, _five);

    for (final chip in ['Price', 'Stock', 'Name']) {
      await _tap(tester, _sortChip(chip));
      expect(_listedNames(tester, _allNames), hasLength(5));
      expect(find.text('Showing 5 of 5'), findsOneWidget);
    }
  });

  testWidgets(
      'the status dropdown lists only active or inactive items, All statuses '
      'brings them back, and the sort still applies inside the group',
      (tester) async {
    await _open(tester, [
      _item(1, 'Cheap on', price: 1000, stock: 1),
      _item(2, 'Dear on', price: 5000, stock: 1),
      _item(3, 'Old B', price: 3000, stock: 1, active: false),
      _item(4, 'Old A', price: 2000, stock: 1, active: false),
    ]);
    const names = ['Cheap on', 'Dear on', 'Old B', 'Old A'];
    expect(find.text('Showing 4 of 4'), findsOneWidget);

    await _pickStatus(tester, 'Inactive');
    expect(_listedNames(tester, names), ['Old A', 'Old B']); // by price
    expect(find.text('Showing 2 of 2'), findsOneWidget);

    await _pickStatus(tester, 'Active');
    expect(_listedNames(tester, names), ['Cheap on', 'Dear on']);
    expect(find.text('Showing 2 of 2'), findsOneWidget);

    await _pickStatus(tester, 'All statuses');
    expect(_listedNames(tester, names),
        ['Cheap on', 'Old A', 'Old B', 'Dear on']);
    expect(find.text('Showing 4 of 4'), findsOneWidget);
  });

  testWidgets(
      'the status dropdown sits on the same toolbar row as ADD ITEM and the '
      'search box, just before the search box (like the Tables screen)',
      (tester) async {
    await _open(tester, _five);

    expect(_statusDropdown, findsOneWidget);
    final rowY = tester.getCenter(find.text('ADD ITEM')).dy;
    expect((tester.getCenter(_statusDropdown).dy - rowY).abs(), lessThan(4));
    expect((tester.getCenter(find.byType(TextField)).dy - rowY).abs(),
        lessThan(4));
    expect(tester.getCenter(_statusDropdown).dx,
        lessThan(tester.getCenter(find.byType(TextField)).dx));

    // No leftover Active/Inactive chips — only the sort chips remain.
    expect(find.widgetWithText(PosFilterChip, 'Active'), findsNothing);
    expect(find.widgetWithText(PosFilterChip, 'Inactive'), findsNothing);
  });

  testWidgets(
      '"Sort by" is bold and its chips sit in their own line directly under '
      'the ADD ITEM row, lined up with the ADD ITEM button', (tester) async {
    await _open(tester, _five);

    final sortBy = tester.widget<Text>(find.text('Sort by'));
    expect(sortBy.style?.fontWeight, FontWeight.bold);

    // Under the toolbar row (ADD ITEM / status dropdown / search)...
    final toolbarBottom = tester.getBottomLeft(find.text('ADD ITEM')).dy;
    expect(tester.getTopLeft(find.text('Sort by')).dy,
        greaterThan(toolbarBottom));
    // ...with every sort chip on that same line, after the label.
    final lineY = tester.getCenter(find.text('Sort by')).dy;
    for (final chip in ['All', 'Price', 'Stock', 'Name']) {
      expect((tester.getCenter(_sortChip(chip)).dy - lineY).abs(), lessThan(4));
      expect(tester.getCenter(_sortChip(chip)).dx,
          greaterThan(tester.getCenter(find.text('Sort by')).dx));
    }

    // Lined up with the ADD ITEM button's left edge.
    final addButton = find.ancestor(
      of: find.text('ADD ITEM'),
      matching: find.byWidgetPredicate((w) => w is ElevatedButton),
    );
    expect(
      (tester.getTopLeft(find.text('Sort by')).dx -
              tester.getTopLeft(addButton).dx)
          .abs(),
      lessThan(2),
    );
  });

  testWidgets(
      'the status dropdown is outlined in the main color only while a status '
      'is selected', (tester) async {
    const orange = Color(0xFFFF9800);
    PosTheme.applyMainColor(orange);
    await _open(tester, _five);

    Color outline() {
      final box = tester.widget<Container>(find
          .ancestor(of: _statusDropdown, matching: find.byType(Container))
          .first);
      return ((box.decoration! as BoxDecoration).border! as Border).top.color;
    }

    expect(outline(), Colors.transparent);
    await _pickStatus(tester, 'Inactive');
    expect(outline(), orange);
    await _pickStatus(tester, 'All statuses');
    expect(outline(), Colors.transparent);
  });

  testWidgets(
      'the toolbar wraps instead of overflowing on a narrow window, even '
      'with a selection count showing', (tester) async {
    await _open(tester, _five, size: const Size(800, 1000));

    // Selecting a row adds the "N selected" text to the same row.
    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(_statusDropdown, findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('a status with no items says so', (tester) async {
    await _open(tester, [_item(1, 'Only active', price: 1, stock: 1)]);

    await _pickStatus(tester, 'Inactive');

    expect(find.text('Only active'), findsNothing);
    expect(find.text('No items found'), findsOneWidget);
  });

  testWidgets(
      'changing the filter or the sort goes back to page 1 (and paging '
      'counts the filtered list)', (tester) async {
    // 8 active (2 pages of 6) and 2 inactive.
    await _open(tester, [
      for (var i = 1; i <= 8; i++) _item(i, 'Item $i', price: i * 100.0, stock: 1),
      _item(9, 'Off 9', price: 900, stock: 1, active: false),
      _item(10, 'Off 10', price: 1000, stock: 1, active: false),
    ]);
    expect(find.text('Page 1 of 2'), findsOneWidget); // 10 items, 6 a page

    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    expect(find.text('Page 2 of 2'), findsOneWidget);

    // Sorting from page 2 puts you back on page 1.
    await _tap(tester, _sortChip('Name'));
    expect(find.text('Page 1 of 2'), findsOneWidget);

    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    await _pickStatus(tester, 'Inactive');
    expect(find.text('Page 1 of 1'), findsOneWidget);
    expect(find.text('Showing 2 of 2'), findsOneWidget);
  });

  testWidgets(
      'the item avatar circles follow the main color, not a fixed green',
      (tester) async {
    const orange = Color(0xFFFF9800);
    PosTheme.applyMainColor(orange);
    await _open(tester, _five);

    // 48×48 circular Containers filled with the main color (the chips share
    // the color and radius but not the size).
    final circles = tester.widgetList<Container>(find.byType(Container)).where(
      (c) {
        final d = c.decoration;
        return d is BoxDecoration &&
            d.color == orange &&
            d.borderRadius == BorderRadius.circular(24) &&
            c.constraints == BoxConstraints.tightFor(width: 48, height: 48);
      },
    );
    expect(circles, hasLength(5));
  });

  testWidgets('an active chip is a solid main-color fill (fully opaque)',
      (tester) async {
    const orange = Color(0xFFFF9800);
    PosTheme.applyMainColor(orange);
    await _open(tester, _five);

    Color? fillOf(Finder chip) => (tester
            .widget<AnimatedContainer>(find.descendant(
              of: chip,
              matching: find.byType(AnimatedContainer),
            ))
            .decoration! as BoxDecoration)
        .color;

    expect(fillOf(_sortChip('Price')), orange); // on: solid main color
    expect(fillOf(_sortChip('Price'))!.a, 1.0);

    await _tap(tester, _sortChip('Price'));
    expect(fillOf(_sortChip('Price')), isNot(orange)); // off: plain
  });

  testWidgets('hovering an off chip tints it with the main color',
      (tester) async {
    const orange = Color(0xFFFF9800);
    PosTheme.applyMainColor(orange);
    await _open(tester, _five);
    await _tap(tester, _sortChip('Stock')); // turn it off

    Color? borderOf(Finder chip) => ((tester
                .widget<AnimatedContainer>(find.descendant(
                  of: chip,
                  matching: find.byType(AnimatedContainer),
                ))
                .decoration! as BoxDecoration)
            .border! as Border)
        .top
        .color;
    expect(borderOf(_sortChip('Stock')), isNot(orange));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(_sortChip('Stock')));
    await tester.pumpAndSettle();

    expect(borderOf(_sortChip('Stock')), orange);
  });

  testWidgets('category filter near Sort by narrows items and handles empty categories cleanly',
      (tester) async {
    final cats = [
      Category(id: 10, nameEn: 'Food', nameKm: 'ម្ហូប', active: true),
      Category(id: 20, nameEn: 'Drinks', nameKm: 'ភេសជ្ជៈ', active: true),
      Category(id: 30, nameEn: 'Empty', nameKm: 'ទទេ', active: true),
    ];
    final items = [
      _item(1, 'Fried Rice', price: 3000, stock: 5, categoryId: 10),
      _item(2, 'Iced Coffee', price: 2000, stock: 8, categoryId: 20),
    ];
    final opened = await _openWithCategories(tester, items, categories: cats);

    expect(find.text('All categories'), findsOneWidget);
    expect(find.text('Fried Rice'), findsOneWidget);
    expect(find.text('Iced Coffee'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('item-category-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Drinks').last);
    await tester.pumpAndSettle();

    expect(opened.service.requestedCategoryIds.last, 20);
    expect(find.text('Iced Coffee'), findsOneWidget);
    expect(find.text('Fried Rice'), findsNothing);

    // Selecting an empty category keeps the filter visible instead of trapping
    // the user in the no-items onboarding view.
    await tester.tap(find.byKey(const ValueKey('item-category-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Empty').last);
    await tester.pumpAndSettle();

    expect(opened.service.requestedCategoryIds.last, 30);
    expect(find.text('No items found'), findsOneWidget);
    expect(find.byKey(const ValueKey('item-category-filter')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('item-category-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All categories').last);
    await tester.pumpAndSettle();

    expect(opened.service.requestedCategoryIds.last, isNull);
    expect(find.text('Fried Rice'), findsOneWidget);
    expect(find.text('Iced Coffee'), findsOneWidget);
  });
}
