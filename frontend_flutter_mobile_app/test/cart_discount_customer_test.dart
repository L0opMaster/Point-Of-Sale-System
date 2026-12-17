import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/providers/currency_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/customer_models.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/product_models.dart';
import 'package:frontend_flutter_mobile_app/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/cart_page.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/customer_service.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Customers implements CustomerService {
  final list = [
    Customer.fromJson({
      'id': 1,
      'nameEn': 'Sok Dara',
      'displayName': 'Sok Dara',
      'loyaltyPoints': 120,
    }),
  ];
  @override
  Future<List<Customer>> listCustomers({String query = ''}) async => list;
  @override
  Future<Customer?> getCustomer(int id) async => list.first;
  @override
  Future<Customer> createCustomer(CreateCustomerRequest r) async => list.first;
  @override
  Future<Customer> updateCustomer(int id, CreateCustomerRequest r) async =>
      list.first;
  @override
  Future<void> deleteCustomer(int id) async {}
  @override
  Future<CreditLedgerResponse> getCreditLedger(int customerId) async =>
      throw UnimplementedError();
}

Future<ProviderContainer> _cart() async {
  SharedPreferences.setMockInitialValues({});
  final c = ProviderContainer(
    overrides: [
      cartServiceProvider.overrideWithValue(LocalCartService()),
      customerServiceProvider.overrideWithValue(_Customers()),
      currencyCodeProvider.overrideWith((ref) async => 'USD'),
    ],
  );
  await c
      .read(cartProvider.notifier)
      .addItemFromProduct(
        Product.fromJson({
          'id': 1,
          'nameEn': 'Coffee',
          'price': 5,
          'active': true,
          'sellable': true,
        }),
      );
  return c;
}

Widget _app(ProviderContainer c) => UncontrolledProviderScope(
  container: c,
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: const CartPage(),
  ),
);

void main() {
  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(360, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  testWidgets('a percent discount from the sheet comes off the total', (
    tester,
  ) async {
    phone(tester);
    final c = await _cart();
    addTearDown(c.dispose);
    await tester.pumpWidget(_app(c));
    await tester.pump();

    await tester.tap(find.text('Add Discount'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Percent %'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, '10');
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(c.read(cartProvider).discountAmount, closeTo(0.5, 0.001));
    expect(c.read(cartProvider).finalTotal, closeTo(4.5, 0.001));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('picking a customer attaches it and shows the points balance', (
    tester,
  ) async {
    phone(tester);
    final c = await _cart();
    addTearDown(c.dispose);
    await tester.pumpWidget(_app(c));
    await tester.pump();

    await tester.tap(find.text('Walk-in').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sok Dara'));
    await tester.pumpAndSettle();

    expect(c.read(cartProvider).customerId, 1);
    expect(find.text('Points balance: 120'), findsOneWidget);
    expect(find.text('Redeem Reward'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 5));
  });

  test('cart discount clamps to subtotal minus per-item discounts', () {
    final item = CartItem(
      id: 'line-1',
      product: Product.fromJson({
        'id': 1,
        'nameEn': 'Coffee',
        'price': 10.0,
        'active': true,
        'sellable': true,
      }),
      qty: 1,
      discountAmount: 3.0,
      addedAt: 0,
    );
    final cart = CartState(
      items: [item],
      discount: 9.0,
      discountType: DiscountType.fixed,
    );
    expect(cart.total, closeTo(7.0, 0.001));
    expect(cart.discountAmount, closeTo(7.0, 0.001));
    expect(cart.finalTotal, closeTo(0.0, 0.001));
  });

  test('tax-inclusive cart keeps grand total equal to net price', () {
    final item = CartItem(
      id: 'line-1',
      product: Product.fromJson({
        'id': 1,
        'nameEn': 'Latte',
        'price': 11.0,
        'taxRate': 0.10,
        'taxEnabled': true,
        'active': true,
        'sellable': true,
      }),
      qty: 1,
      addedAt: 0,
    );
    final cart = CartState(items: [item], taxInclusive: true);
    expect(cart.taxAmount, closeTo(1.0, 0.001));
    expect(cart.finalTotal, closeTo(11.0, 0.001));
  });
}
