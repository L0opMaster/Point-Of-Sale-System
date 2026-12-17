// The Customers screen's sort dropdown (Sort: All / Points / Name / Credit) on
// the same toolbar row as ADD CUSTOMER, just before the search box. One pick
// at a time; it only re-orders (never hides a customer), works together with
// search and paging, and is outlined in the main color while a sort is picked.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/features/pos/models/customer_models.dart';
import 'package:frontend_flutter_pos/features/pos/screens/customer_management_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/customer_service.dart';
import 'package:frontend_flutter_pos/features/pos/utils/customer_list_options.dart';

import 'test_l10n_helper.dart';

Customer _c(int id, String name, {int points = 0, double credit = 0}) =>
    Customer.fromJson({
      'id': id,
      'nameEn': name,
      'displayName': name,
      'loyaltyPoints': points,
      'creditBalance': credit,
    });

/// Serves [customers] and applies the search text like the backend.
class _FakeCustomerService extends CustomerService {
  _FakeCustomerService(this.customers);

  final List<Customer> customers;

  @override
  Future<List<Customer>> listCustomers({String query = ''}) async {
    final q = query.toLowerCase();
    return customers
        .where((c) => q.isEmpty || c.displayName.toLowerCase().contains(q))
        .toList();
  }

  @override
  Future<Customer?> getCustomer(int id) async =>
      customers.firstWhere((c) => c.id == id);

  @override
  Future<Customer> createCustomer(CreateCustomerRequest request) =>
      throw UnimplementedError();

  @override
  Future<Customer> updateCustomer(int id, CreateCustomerRequest request) =>
      throw UnimplementedError();

  @override
  Future<void> deleteCustomer(int id) => throw UnimplementedError();

  @override
  Future<CreditLedgerResponse> getCreditLedger(int customerId) =>
      throw Exception('no credit ledger');
}

/// Deliberately not in any sorted order — this is "the current order".
final _five = [
  _c(1, 'Dara', points: 50, credit: 0),
  _c(2, 'Bopha', points: 300, credit: 4000),
  _c(3, 'Chan', points: 300, credit: 0),
  _c(4, 'Anna', points: 10, credit: 9000),
  _c(5, 'Eve', points: 0, credit: 4000),
];
const _fiveNames = ['Dara', 'Bopha', 'Chan', 'Anna', 'Eve'];

Future<void> _open(
  WidgetTester tester,
  List<Customer> customers, {
  Size size = const Size(1400, 1200),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(ProviderScope(
    overrides: [
      customerServiceProvider
          .overrideWithValue(_FakeCustomerService(customers)),
      currencyCodeProvider.overrideWith((ref) async => 'USD'),
      // the Add button and the delete controls need CUSTOMERS_LIST_CREATE / CUSTOMERS_LIST_DELETE 
      currentUserProvider.overrideWithValue(const User(id: 1, email: 'm@k', fullName: 'M', roles: ['MANAGER'], permissions: ['CUSTOMERS_LIST_VIEW', 'CUSTOMERS_LIST_CREATE', 'CUSTOMERS_LIST_EDIT', 'CUSTOMERS_LIST_DELETE'])),
    ],
    child: const MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: CustomerManagementScreen(),
    ),
  ));
  await tester.pumpAndSettle();
}

Finder get _dropdown => find.byType(DropdownButton<CustomerSort?>);

Future<void> _pick(WidgetTester tester, String label) async {
  await tester.tap(_dropdown);
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

/// Customer names in the order they are listed on screen, top to bottom.
List<String> _listed(WidgetTester tester, Iterable<String> names) {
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

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => PosTheme.applyMainColor(const Color(0xFF009688)));

  testWidgets(
      'opens as "Sort: All" — the list exactly as loaded — with the dropdown '
      'on the ADD CUSTOMER row, just before the search box', (tester) async {
    await _open(tester, _five);

    expect(find.text('Sort: All'), findsOneWidget);
    expect(_listed(tester, _fiveNames), _fiveNames);

    // Same row as the add button, and left of the search box.
    final addButton = find.byWidgetPredicate((w) => w is ElevatedButton);
    final rowY = tester.getCenter(addButton).dy;
    expect((tester.getCenter(_dropdown).dy - rowY).abs(), lessThan(4));
    expect((tester.getCenter(find.byType(TextField)).dy - rowY).abs(),
        lessThan(4));
    expect(tester.getCenter(_dropdown).dx,
        lessThan(tester.getCenter(find.byType(TextField)).dx));
  });

  testWidgets(
      'Points: most points first. Name: A to Z. Credit: highest balance '
      'first. All: back to the loaded order', (tester) async {
    await _open(tester, _five);

    await _pick(tester, 'Sort: Points');
    expect(_listed(tester, _fiveNames),
        ['Bopha', 'Chan', 'Dara', 'Anna', 'Eve']); // Bopha/Chan tie: as loaded

    await _pick(tester, 'Sort: Name');
    expect(_listed(tester, _fiveNames),
        ['Anna', 'Bopha', 'Chan', 'Dara', 'Eve']);

    await _pick(tester, 'Sort: Credit');
    expect(_listed(tester, _fiveNames),
        ['Anna', 'Bopha', 'Eve', 'Dara', 'Chan']); // 9000, 4000, 4000, 0, 0

    await _pick(tester, 'Sort: All');
    expect(_listed(tester, _fiveNames), _fiveNames);
  });

  testWidgets('sorting never hides a customer', (tester) async {
    await _open(tester, _five);

    for (final label in ['Sort: Points', 'Sort: Name', 'Sort: Credit']) {
      await _pick(tester, label);
      expect(_listed(tester, _fiveNames), hasLength(5), reason: label);
      expect(find.text('Showing 5 of 5'), findsOneWidget, reason: label);
    }
  });

  testWidgets(
      'paging follows the sort, and changing it goes back to page 1',
      (tester) async {
    // 8 customers; points 10..80, so "Points" reverses the loaded order.
    await _open(tester, [
      for (var i = 1; i <= 8; i++) _c(i, 'Cust $i', points: i * 10),
    ]);
    expect(find.text('Page 1 of 2'), findsOneWidget);

    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    expect(find.text('Page 2 of 2'), findsOneWidget);
    expect(find.text('Cust 7'), findsOneWidget);

    await _pick(tester, 'Sort: Points'); // most points first: Cust 8 … 
    expect(find.text('Page 1 of 2'), findsOneWidget);
    expect(_listed(tester, [for (var i = 1; i <= 8; i++) 'Cust $i']),
        ['Cust 8', 'Cust 7', 'Cust 6', 'Cust 5', 'Cust 4', 'Cust 3']);
  });

  testWidgets('keeps the sort while searching', (tester) async {
    await _open(tester, _five);

    await _pick(tester, 'Sort: Credit');
    await tester.enterText(find.byType(TextField), 'a');
    await tester.pumpAndSettle();

    // Dara, Bopha, Chan, Anna match "a"; by credit: Anna, Bopha, Dara, Chan.
    expect(_listed(tester, _fiveNames), ['Anna', 'Bopha', 'Dara', 'Chan']);
    expect(find.text('Sort: Credit'), findsOneWidget);
  });

  testWidgets('is outlined in the main color only while a sort is picked',
      (tester) async {
    const orange = Color(0xFFFF9800);
    PosTheme.applyMainColor(orange);
    await _open(tester, _five);

    Color outline() {
      final box = tester.widget<Container>(find
          .ancestor(of: _dropdown, matching: find.byType(Container))
          .first);
      return ((box.decoration! as BoxDecoration).border! as Border).top.color;
    }

    expect(outline(), Colors.transparent);
    await _pick(tester, 'Sort: Name');
    expect(outline(), orange);
    await _pick(tester, 'Sort: All');
    expect(outline(), Colors.transparent);
  });

  testWidgets(
      'the toolbar wraps instead of overflowing on a narrow window, even '
      'with a selection count showing', (tester) async {
    await _open(tester, _five, size: const Size(800, 1000));

    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(_dropdown, findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
  });
}
