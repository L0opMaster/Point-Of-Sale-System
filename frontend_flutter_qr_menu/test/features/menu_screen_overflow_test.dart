import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_qr_menu/core/models/category.dart';
import 'package:frontend_flutter_qr_menu/core/models/modifier_group.dart';
import 'package:frontend_flutter_qr_menu/core/models/modifier_option.dart';
import 'package:frontend_flutter_qr_menu/core/models/product.dart';
import 'package:frontend_flutter_qr_menu/core/models/table_info.dart';
import 'package:frontend_flutter_qr_menu/core/providers/catalog_events_provider.dart';
import 'package:frontend_flutter_qr_menu/core/providers/catalog_provider.dart';
import 'package:frontend_flutter_qr_menu/core/providers/services_providers.dart';
import 'package:frontend_flutter_qr_menu/core/providers/table_session_provider.dart';
import 'package:frontend_flutter_qr_menu/core/services/api_service.dart';
import 'package:frontend_flutter_qr_menu/core/services/qr_menu_api.dart';
import 'package:frontend_flutter_qr_menu/features/menu/screens/menu_screen.dart';
import 'package:frontend_flutter_qr_menu/l10n/generated/app_localizations.dart';

class _FixedTableSessionNotifier extends TableSessionNotifier {
  _FixedTableSessionNotifier(TableSessionState initial)
    : super(QrMenuApi(ApiService())) {
    state = initial;
  }
}

/// Serves [_products] from `getProducts` the way the paged endpoint does, so
/// `menuProductsProvider` loads without a real backend.
class _FakeQrMenuApi extends QrMenuApi {
  _FakeQrMenuApi(this._products) : super(ApiService());

  final List<Product> _products;

  @override
  Future<List<Product>> getProducts({
    int? page,
    int? size,
    String? query,
    int? categoryId,
    String? tableToken,
  }) async => _products;
}

/// Overriding `catalogEventsProvider` with this replaces its whole builder
/// function — including the `ref.listen(tableSessionProvider, ...)` wiring
/// that triggers a real `/ws/catalog` connection attempt — so `connect()`
/// simply never gets called here, avoiding a pending Timer left behind in
/// this widget test (no real backend to connect to).
class _NoopCatalogEventsNotifier extends CatalogEventsNotifier {
  _NoopCatalogEventsNotifier(super.ref);
}

List<Category> _categories() => const [
  Category(id: 1, nameEn: 'Drinks', nameKm: 'ភេសជ្ជៈ'),
  Category(id: 2, nameEn: 'Appetizers and Small Plates', nameKm: 'ភេសជ្ជៈតូច'),
  Category(id: 3, nameEn: 'Main Courses', nameKm: 'ម្ហូបចម្បង'),
  Category(id: 4, nameEn: 'Desserts', nameKm: 'បង្អែម'),
];

List<Product> _products() => const [
  Product(
    id: 1,
    categoryId: 1,
    nameEn:
        'A Very Long Iced Coffee Name That Should Wrap Or Ellipsize Gracefully',
    nameKm: 'កាហ្វេទឹកកកមួយឈ្មោះវែងណាស់',
    description:
        'A long description that keeps going to stress-test the layout at narrow widths.',
    imageUrl: null,
    price: 7000,
    modifierGroups: [
      ModifierGroup(
        id: 9,
        nameEn: 'Size',
        nameKm: 'ទំហំ',
        required: true,
        multiSelect: false,
        options: [
          ModifierOption(id: 90, nameEn: 'Small', nameKm: 'តូច', priceDelta: 0),
          ModifierOption(
            id: 91,
            nameEn: 'Large',
            nameKm: 'ធំ',
            priceDelta: 1000,
          ),
        ],
      ),
    ],
    trackInventory: false,
    availableSaleQty: null,
    outOfStock: false,
    lowStock: false,
  ),
  Product(
    id: 2,
    categoryId: 1,
    nameEn: 'Water',
    nameKm: 'ទឹក',
    description: null,
    imageUrl: null,
    price: 1000,
    modifierGroups: [],
    trackInventory: false,
    availableSaleQty: null,
    outOfStock: false,
    lowStock: false,
  ),
  Product(
    id: 3,
    categoryId: 2,
    nameEn: 'Spring Rolls',
    nameKm: 'ចេកបាយ',
    description: null,
    imageUrl: null,
    price: 4500,
    modifierGroups: [],
    trackInventory: false,
    availableSaleQty: null,
    outOfStock: false,
    lowStock: false,
  ),
];

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'menu screen renders without overflow at a narrow (360x800) phone width',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const tableInfo = TableInfo(
        tableId: 15,
        tableNumber: 'T05',
        displayName: 'Table 5',
        section: 'First Floor',
        status: 'AVAILABLE',
        canOrder: true,
        businessName: 'KAKASHI Restaurant With A Fairly Long Name',
        logoUrl: null,
        currencyCode: 'KHR',
        currencySymbol: '៛',
      );

      final container = ProviderContainer(
        overrides: [
          tableSessionProvider.overrideWith(
            (ref) => _FixedTableSessionNotifier(
              const TableSessionState(
                status: TableSessionStatus.ready,
                token: 'test-token',
                info: tableInfo,
              ),
            ),
          ),
          categoriesProvider.overrideWith((ref) async => _categories()),
          qrMenuApiProvider.overrideWithValue(_FakeQrMenuApi(_products())),
          catalogEventsProvider.overrideWith(
            (ref) => _NoopCatalogEventsNotifier(ref),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            supportedLocales: const [Locale('en'), Locale('km')],
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: const MenuScreen(token: 'test-token'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(MenuScreen), findsOneWidget);
      // Every product name should be present in the grid.
      expect(find.textContaining('Water'), findsOneWidget);
    },
  );
}
