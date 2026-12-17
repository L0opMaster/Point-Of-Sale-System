import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/providers/currency_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/customer_models.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/discount_models.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/loyalty_models.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/customer_management_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/discount_management_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/rewards_management_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/customer_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/discount_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/loyalty_service.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Customers implements CustomerService {
  final list = [
    Customer.fromJson({
      'id': 1,
      'nameEn': 'Sok Dara',
      'nameKm': 'សុខ ដារ៉ា',
      'displayName': 'Sok Dara Long Name For Layout Testing',
      'phone': '012345678',
      'email': 'dara@example.com',
      'loyaltyPoints': 120,
      'creditBalance': 15.5,
    }),
    Customer.fromJson({'id': 2, 'nameEn': 'Walk-in', 'displayName': 'Chan'}),
  ];
  @override
  Future<List<Customer>> listCustomers({String query = ''}) async => list;
  @override
  Future<Customer?> getCustomer(int id) async =>
      list.where((c) => c.id == id).firstOrNull;
  @override
  Future<Customer> createCustomer(CreateCustomerRequest r) async => list.first;
  @override
  Future<Customer> updateCustomer(int id, CreateCustomerRequest r) async =>
      list.first;
  @override
  Future<void> deleteCustomer(int id) async {}
  @override
  Future<CreditLedgerResponse> getCreditLedger(int customerId) async =>
      CreditLedgerResponse(
        customerId: customerId,
        customerName: 'x',
        creditBalance: 0,
        creditLimit: 0,
        creditHold: false,
        entries: const [],
      );
}

class _Loyalty implements LoyaltyService {
  @override
  Future<List<Reward>> listRewards() async => [
    Reward.fromJson({
      'id': 1,
      'nameEn': 'Free coffee with a very long name',
      'pointsCost': 100,
    }),
  ];
  @override
  Future<List<PointsTransaction>> getPointsHistory(int customerId) async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) async {
    final name = invocation.memberName.toString();
    if (name.contains('getPointsHistoryPage')) return <PointsTransaction>[];
    return null;
  }
}

class _Discounts implements DiscountService {
  @override
  Future<List<Discount>> listDiscounts() async => [
    Discount.fromJson({
      'id': 1,
      'nameEn': 'Staff 10%',
      'discountType': 'PERCENT',
      'discountValue': 10,
    }),
  ];
  @override
  Future<Discount> createDiscount(Map<String, dynamic> r) async =>
      (await listDiscounts()).first;
  @override
  Future<Discount> updateDiscount(int id, Map<String, dynamic> r) async =>
      (await listDiscounts()).first;
  @override
  Future<void> deleteDiscount(int id) async {}
}

Widget _app(Widget home, List<Override> overrides) {
  SharedPreferences.setMockInitialValues({});
  return ProviderScope(
    overrides: [
      currencyCodeProvider.overrideWith((ref) async => 'USD'),
      ...overrides,
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    ),
  );
}

void main() {
  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  testWidgets('customer list at 360 dp', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      _app(const CustomerManagementScreen(), [
        customerServiceProvider.overrideWithValue(_Customers()),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Sok Dara'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('customer detail at 360 dp', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      _app(const CustomerManagementScreen(), [
        customerServiceProvider.overrideWithValue(_Customers()),
        loyaltyServiceProvider.overrideWithValue(_Loyalty()),
      ]),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Sok Dara').first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('customer form at 360 dp', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      _app(const CustomerFormScreen(), [
        customerServiceProvider.overrideWithValue(_Customers()),
      ]),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('rewards at 360 dp', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      _app(const RewardsManagementScreen(), [
        loyaltyServiceProvider.overrideWithValue(_Loyalty()),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Free coffee'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('discounts at 360 dp', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      _app(const DiscountManagementScreen(), [
        discountServiceProvider.overrideWithValue(_Discounts()),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Staff'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
