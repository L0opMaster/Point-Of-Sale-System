// Item Management (mobile) never retries a failing product fetch in a loop: one request, then an error with a Retry
// button; a failed later page keeps the loaded products and shows a Retry banner; only the user's Retry asks again.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/product_models.dart';
import 'package:frontend_flutter_mobile_app/features/pos/providers/product_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/item_management_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/demo_product_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/product_service.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CountingService extends ProductService {
  _CountingService({this.failFirstPage = false, this.failSecondPage = false});

  bool failFirstPage;
  bool failSecondPage;
  final List<int> pagesRequested = [];

  @override
  Future<List<Product>> getProducts({String? query, int? categoryId, int page = 0, int size = 20}) async {
    pagesRequested.add(page);
    if (page == 0 && failFirstPage) throw Exception('server down');
    if (page == 1 && failSecondPage) throw Exception('page two failed');
    if (page == 0) return [for (var i = 0; i < 48; i++) Product.sample().copyWith(id: i + 1, nameEn: 'Item ${i + 1}')];
    return [Product.sample().copyWith(id: 1000, nameEn: 'Last item')];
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

Widget _app(ProductService service) => ProviderScope(
      overrides: [productServiceProvider.overrideWithValue(service)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: const ItemManagementScreen(),
      ),
    );

ProductState _state(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(ItemManagementScreen))).read(productsProvider);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('first page fails: exactly one request, an error and a Retry button; Retry asks once more', (tester) async {
    tester.view.physicalSize = const Size(412, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = _CountingService(failFirstPage: true);
    await tester.pumpWidget(_app(service));
    await tester.pumpAndSettle();

    expect(service.pagesRequested, [0]);
    expect(find.textContaining('server down'), findsOneWidget);
    expect(find.text('RETRY'), findsOneWidget);
    await tester.pump(const Duration(minutes: 5));
    expect(service.pagesRequested, [0], reason: 'no automatic retry');

    service.failFirstPage = false;
    await tester.tap(find.text('RETRY'));
    await tester.pumpAndSettle();
    expect(service.pagesRequested, hasLength(2));
    expect(find.text('RETRY'), findsNothing);
  });

  testWidgets('a later page fails: loading stops, loaded products stay, Retry resumes and finishes', (tester) async {
    tester.view.physicalSize = const Size(412, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = _CountingService(failSecondPage: true);
    await tester.pumpWidget(_app(service));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'item');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(service.pagesRequested.where((p) => p == 1), hasLength(1));
    expect(_state(tester).products, hasLength(48));
    expect(find.textContaining('page two failed'), findsOneWidget);
    final asked = service.pagesRequested.length;
    await tester.pump(const Duration(minutes: 5));
    expect(service.pagesRequested.length, asked, reason: 'no automatic retry');

    service.failSecondPage = false;
    await tester.tap(find.text('RETRY'));
    await tester.pumpAndSettle();
    expect(_state(tester).products, hasLength(49));
    expect(find.text('RETRY'), findsNothing);
  });
}
