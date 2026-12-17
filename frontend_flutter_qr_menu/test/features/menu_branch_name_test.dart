import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_qr_menu/core/models/category.dart';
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

class _FakeQrMenuApi extends QrMenuApi {
  _FakeQrMenuApi() : super(ApiService());

  @override
  Future<List<Product>> getProducts({
    int? page,
    int? size,
    String? query,
    int? categoryId,
    String? tableToken,
  }) async => const <Product>[];
}

class _NoopCatalogEventsNotifier extends CatalogEventsNotifier {
  _NoopCatalogEventsNotifier(super.ref);
}

Future<void> _pumpMenu(WidgetTester tester, TableInfo info) async {
  final container = ProviderContainer(
    overrides: [
      tableSessionProvider.overrideWith(
        (ref) => _FixedTableSessionNotifier(
          TableSessionState(
            status: TableSessionStatus.ready,
            token: 'test-token',
            info: info,
          ),
        ),
      ),
      categoriesProvider.overrideWith(
        (ref) async => const [Category(id: 1, nameEn: 'Drinks', nameKm: 'ភេសជ្ជៈ')],
      ),
      qrMenuApiProvider.overrideWithValue(_FakeQrMenuApi()),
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
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  TableInfo info({String? storeName}) => TableInfo(
    tableId: 15,
    tableNumber: 'T05',
    displayName: 'Table 5',
    section: 'First Floor',
    status: 'AVAILABLE',
    canOrder: true,
    businessName: 'KAKASHI',
    logoUrl: null,
    currencyCode: 'USD',
    currencySymbol: r'$',
    storeId: storeName == null ? null : 2,
    storeName: storeName,
  );

  test('TableInfo reads storeId and storeName from the public table endpoint', () {
    final parsed = TableInfo.fromJson(<String, dynamic>{
      'tableId': 3,
      'tableNumber': 'T1',
      'status': 'AVAILABLE',
      'canOrder': true,
      'storeId': 7,
      'storeName': 'Riverside',
    });
    expect(parsed.storeId, 7);
    expect(parsed.storeName, 'Riverside');
  });

  test('an older backend that sends no store leaves them null', () {
    final parsed = TableInfo.fromJson(<String, dynamic>{
      'tableId': 3,
      'tableNumber': 'T1',
      'status': 'AVAILABLE',
      'canOrder': true,
    });
    expect(parsed.storeName, isNull);
  });

  testWidgets('the menu screen shows "Branch: <storeName>"', (tester) async {
    await _pumpMenu(tester, info(storeName: 'Riverside'));
    expect(find.text('Branch: Riverside'), findsOneWidget);
  });

  testWidgets('no branch line when the table has no store', (tester) async {
    await _pumpMenu(tester, info());
    expect(find.textContaining('Branch:'), findsNothing);
  });
}
