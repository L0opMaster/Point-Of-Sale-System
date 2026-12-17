// Customers & Loyalty, the granular permissions (RBAC step 7.3): the credit limit and the credit hold are NOT part of "add / edit customer" - their
// fields are read-only without CUSTOMERS_CREDIT_LIMIT_MANAGE / CUSTOMERS_CREDIT_HOLD_MANAGE and are left out of the
// request; Add, Delete, Edit, Collect and the rewards actions each need their own right (new permission OR the legacy one the server also accepts).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/utils/customers_access.dart';
import 'package:frontend_flutter_pos/features/pos/models/customer_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/loyalty_models.dart';
import 'package:frontend_flutter_pos/features/pos/screens/customer_management_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/rewards_management_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/customer_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/loyalty_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_l10n_helper.dart';

final _l10n = AppLocalizationsEn();

User _holding(List<String> permissions) => User(id: 1, email: 'u@k', fullName: 'U', roles: const ['STAFF'], permissions: permissions);

final Map<String, dynamic> _customerJson = {
  'id': 1,
  'nameEn': 'Sothy Vatanak',
  'displayName': 'Sothy Vatanak',
  'creditLimit': 500.0,
  'creditBalance': 200.0,
  'creditHold': false,
};

class _FakeCustomers extends CustomerService {
  final List<CreateCustomerRequest> created = [];
  final List<CreateCustomerRequest> updated = [];

  @override
  Future<List<Customer>> listCustomers({String query = ''}) async => [Customer.fromJson(_customerJson)];
  @override
  Future<Customer?> getCustomer(int id) async => Customer.fromJson(_customerJson);
  @override
  Future<Customer> createCustomer(CreateCustomerRequest request) async {
    created.add(request);
    return Customer.fromJson(_customerJson);
  }

  @override
  Future<Customer> updateCustomer(int id, CreateCustomerRequest request) async {
    updated.add(request);
    return Customer.fromJson(_customerJson);
  }

  @override
  Future<void> deleteCustomer(int id) async {}
  @override
  Future<CreditLedgerResponse> getCreditLedger(int customerId) async => CreditLedgerResponse(
        customerId: customerId,
        customerName: 'Sothy Vatanak',
        creditBalance: 200,
        creditLimit: 500,
        creditHold: false,
        entries: const [],
      );
}

class _FakeLoyalty extends LoyaltyService {
  _FakeLoyalty([this.rewards = const []]);
  final List<Reward> rewards;
  final List<Map<String, dynamic>> updates = [];

  @override
  Future<List<Reward>> listRewards() async => rewards;
  @override
  Future<List<PointsTransaction>> getPointsHistory(int customerId) async => const [];
  @override
  Future<Reward> createReward(Map<String, dynamic> request) => throw UnimplementedError();
  @override
  Future<Reward> updateReward(int id, Map<String, dynamic> request) async {
    updates.add(request);
    return rewards.first;
  }
}

class _DetailApi extends ApiService {
  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async {
    if (path.endsWith('/history')) return <dynamic>[] as T;
    return _customerJson as T;
  }
}

Future<_FakeCustomers> _pump(WidgetTester tester, Widget home, List<String> permissions, {_FakeLoyalty? loyalty}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1200, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final customers = _FakeCustomers();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      customerServiceProvider.overrideWithValue(customers),
      loyaltyServiceProvider.overrideWithValue(loyalty ?? _FakeLoyalty()),
      apiServiceProvider.overrideWithValue(_DetailApi()),
      currencyCodeProvider.overrideWith((ref) async => 'USD'),
      currentUserProvider.overrideWithValue(_holding(permissions)),
    ],
    child: MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: home,
    ),
  ));
  await tester.pumpAndSettle();
  return customers;
}

Future<void> _saveForm(WidgetTester tester) async {
  await tester.tap(find.descendant(of: find.byType(AppBar), matching: find.byType(TextButton)));
  await tester.pumpAndSettle();
}

TextField _limitField(WidgetTester tester) => tester.widget<TextField>(find.descendant(of: find.byKey(const ValueKey('customer-credit-limit')), matching: find.byType(TextField)));
SwitchListTile _holdSwitch(WidgetTester tester) => tester.widget<SwitchListTile>(find.byKey(const ValueKey('customer-credit-hold')));

void main() {
  // ───────────────────────────── the helper ─────────────────────────────

  group('CustomersAccess: the granular permission only (the purged CUSTOMER_* / LOYALTY_MANAGE / POS_SALE open nothing), never a neighbour', () {
    test('the drawer entries', () {
      expect(CustomersAccess.canOpenList(_holding(['CUSTOMERS_LIST_VIEW'])), isTrue);
      expect(CustomersAccess.canOpenList(_holding(['CUSTOMER_VIEW'])), isFalse);
      expect(CustomersAccess.canOpenList(_holding(['CUSTOMER_MANAGE'])), isFalse);
      expect(CustomersAccess.canOpenList(_holding(['PERM_CUSTOMERS_LIST_VIEW'])), isTrue);
      expect(CustomersAccess.canOpenList(_holding(['CUSTOMERS_CREDIT_VIEW', 'CUSTOMERS_LIST_CREATE', 'LOYALTY_MANAGE'])), isFalse);
      expect(CustomersAccess.canCreate(_holding(['CUSTOMERS_LIST_CREATE'])), isTrue);
      expect(CustomersAccess.canCreate(_holding(['CUSTOMER_MANAGE'])), isFalse);
      expect(CustomersAccess.canCreate(_holding(['CUSTOMERS_LIST_VIEW', 'CUSTOMER_VIEW', 'CUSTOMERS_LIST_EDIT'])), isFalse);
    });

    test('the buttons and fields', () {
      expect(CustomersAccess.canEdit(_holding(['CUSTOMERS_LIST_EDIT'])), isTrue);
      expect(CustomersAccess.canEdit(_holding(['CUSTOMER_MANAGE'])), isFalse);
      expect(CustomersAccess.canEdit(_holding(['CUSTOMERS_LIST_CREATE'])), isFalse);
      expect(CustomersAccess.canDelete(_holding(['CUSTOMERS_LIST_DELETE'])), isTrue);
      expect(CustomersAccess.canDelete(_holding(['CUSTOMER_MANAGE'])), isFalse);
      expect(CustomersAccess.canDelete(_holding(['CUSTOMERS_LIST_EDIT', 'CUSTOMERS_LIST_CREATE'])), isFalse);
      expect(CustomersAccess.canChangeCreditLimit(_holding(['CUSTOMERS_CREDIT_LIMIT_MANAGE'])), isTrue);
      expect(CustomersAccess.canChangeCreditLimit(_holding(['CUSTOMER_CREDIT_MANAGE'])), isFalse);
      expect(CustomersAccess.canChangeCreditLimit(_holding(['CUSTOMER_MANAGE', 'POS_SALE', 'CUSTOMERS_LIST_EDIT', 'CUSTOMERS_CREDIT_HOLD_MANAGE'])), isFalse);
      expect(CustomersAccess.canChangeCreditHold(_holding(['CUSTOMERS_CREDIT_HOLD_MANAGE'])), isTrue);
      expect(CustomersAccess.canChangeCreditHold(_holding(['CUSTOMER_CREDIT_MANAGE'])), isFalse);
      expect(CustomersAccess.canChangeCreditHold(_holding(['CUSTOMER_MANAGE', 'POS_SALE', 'CUSTOMERS_CREDIT_LIMIT_MANAGE'])), isFalse);
      expect(CustomersAccess.canCollect(_holding(['CUSTOMERS_CREDIT_COLLECT'])), isTrue);
      expect(CustomersAccess.canCollect(_holding(['CUSTOMER_CREDIT_MANAGE'])), isFalse);
      expect(CustomersAccess.canCollect(_holding(['POS_SALE'])), isFalse);
      expect(CustomersAccess.canCollect(_holding(['CUSTOMERS_CREDIT_VIEW', 'CUSTOMERS_CREDIT_ADJUST', 'CUSTOMER_MANAGE'])), isFalse);
      expect(CustomersAccess.canViewRewards(_holding(['CUSTOMERS_REWARDS_VIEW'])), isTrue);
      expect(CustomersAccess.canViewRewards(_holding(['LOYALTY_MANAGE'])), isFalse);
      expect(CustomersAccess.canViewRewards(_holding(['CUSTOMERS_LOYALTY_VIEW', 'CUSTOMER_VIEW', 'SETTINGS_MANAGE'])), isFalse);
      expect(CustomersAccess.canManageRewards(_holding(['CUSTOMERS_REWARDS_MANAGE'])), isTrue);
      expect(CustomersAccess.canManageRewards(_holding(['LOYALTY_MANAGE'])), isFalse);
      expect(CustomersAccess.canManageRewards(_holding(['CUSTOMERS_REWARDS_VIEW'])), isFalse);
    });
  });

  // ───────────────────────────── the customer form ─────────────────────────────

  group('Customer form: the credit limit and the credit hold need their own right', () {
    Customer existing() => Customer.fromJson(_customerJson);

    testWidgets('without them both are read-only (with the reason) and an edit sends neither', (tester) async {
      final svc = await _pump(tester, CustomerFormScreen(customer: existing()), ['CUSTOMERS_LIST_EDIT']);
      expect(_limitField(tester).enabled, isFalse, reason: 'credit limit locked');
      expect(_holdSwitch(tester).onChanged, isNull, reason: 'credit hold locked');
      expect(find.text(_l10n.settingsNoPermissionToChange), findsNWidgets(2));
      // the stored limit is still shown (read-only)
      expect(find.widgetWithText(TextField, '500.00'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextFormField, 'Sothy Vatanak'), 'Sothy V.');
      await _saveForm(tester);
      expect(svc.updated, hasLength(1));
      final body = svc.updated.single.toJson();
      expect(body.containsKey('creditLimit'), isFalse, reason: 'an edit never carries a limit the user may not change');
      expect(body.containsKey('creditHold'), isFalse);
      expect(body['displayName'], 'Sothy V.');
    });

    testWidgets('a cashier with the edit right does not unlock them either: a new customer is sent without a limit', (tester) async {
      final svc = await _pump(tester, const CustomerFormScreen(), ['CUSTOMERS_LIST_CREATE', 'CUSTOMERS_LIST_EDIT', 'CUSTOMERS_LIST_VIEW']);
      expect(_limitField(tester).enabled, isFalse);
      expect(_holdSwitch(tester).onChanged, isNull);
      await tester.enterText(find.widgetWithText(TextFormField, _l10n.customerManagementNameLabel), 'Walk-in');
      await _saveForm(tester);
      expect(svc.created, hasLength(1));
      final body = svc.created.single.toJson();
      expect(body.containsKey('creditLimit'), isFalse);
      expect(body.containsKey('creditHold'), isFalse);
      expect(body['displayName'], 'Walk-in');
    });

    testWidgets('with CUSTOMERS_CREDIT_LIMIT_MANAGE only: the limit is editable and sent, the hold stays locked', (tester) async {
      final svc = await _pump(tester, CustomerFormScreen(customer: existing()), ['CUSTOMERS_LIST_EDIT', 'CUSTOMERS_CREDIT_LIMIT_MANAGE']);
      expect(_limitField(tester).enabled, isTrue);
      expect(_holdSwitch(tester).onChanged, isNull);
      expect(find.text(_l10n.settingsNoPermissionToChange), findsOneWidget, reason: 'only the hold says it is locked');
      await tester.enterText(find.descendant(of: find.byKey(const ValueKey('customer-credit-limit')), matching: find.byType(TextField)), '750');
      await _saveForm(tester);
      final body = svc.updated.single.toJson();
      expect(body['creditLimit'], 750.0);
      expect(body.containsKey('creditHold'), isFalse);
    });

    testWidgets('with CUSTOMERS_CREDIT_HOLD_MANAGE only: the hold can be switched and is sent, the limit stays locked', (tester) async {
      final svc = await _pump(tester, CustomerFormScreen(customer: existing()), ['CUSTOMERS_LIST_EDIT', 'CUSTOMERS_CREDIT_HOLD_MANAGE']);
      expect(_limitField(tester).enabled, isFalse);
      expect(_holdSwitch(tester).onChanged, isNotNull);
      expect(_holdSwitch(tester).value, isFalse);
      await tester.tap(find.byKey(const ValueKey('customer-credit-hold')));
      await tester.pump();
      expect(_holdSwitch(tester).value, isTrue);
      await _saveForm(tester);
      final body = svc.updated.single.toJson();
      expect(body['creditHold'], isTrue);
      expect(body.containsKey('creditLimit'), isFalse);
    });

    testWidgets('the purged CUSTOMER_CREDIT_MANAGE unlocks neither', (tester) async {
      await _pump(tester, CustomerFormScreen(customer: existing()), ['CUSTOMERS_LIST_EDIT', 'CUSTOMER_MANAGE', 'CUSTOMER_CREDIT_MANAGE']);
      expect(_limitField(tester).enabled, isFalse);
      expect(_holdSwitch(tester).onChanged, isNull);
    });

    testWidgets('CUSTOMERS_CREDIT_LIMIT_MANAGE together with CUSTOMERS_CREDIT_HOLD_MANAGE unlocks both', (tester) async {
      final svc = await _pump(tester, CustomerFormScreen(customer: existing()), ['CUSTOMERS_LIST_EDIT', 'CUSTOMERS_CREDIT_LIMIT_MANAGE', 'CUSTOMERS_CREDIT_HOLD_MANAGE']);
      expect(_limitField(tester).enabled, isTrue);
      expect(_holdSwitch(tester).onChanged, isNotNull);
      expect(find.text(_l10n.settingsNoPermissionToChange), findsNothing);
      await _saveForm(tester);
      final body = svc.updated.single.toJson();
      expect(body['creditLimit'], 500.0, reason: 'sent as it is');
      expect(body['creditHold'], isFalse);
    });

    testWidgets('a credit hold already in force is shown, even to a user who cannot release it', (tester) async {
      final held = Customer.fromJson({..._customerJson, 'creditHold': true});
      await _pump(tester, CustomerFormScreen(customer: held), ['CUSTOMERS_LIST_EDIT']);
      expect(_holdSwitch(tester).value, isTrue);
      expect(_holdSwitch(tester).onChanged, isNull);
    });
  });

  // ───────────────────────────── the list and the detail ─────────────────────────────

  group('Customer list: Add and Delete', () {
    testWidgets('CUSTOMERS_LIST_VIEW alone: the customers show, but no Add button and no delete checkboxes', (tester) async {
      await _pump(tester, const CustomerManagementScreen(), ['CUSTOMERS_LIST_VIEW']);
      expect(find.text('Sothy Vatanak'), findsOneWidget);
      expect(find.byKey(const ValueKey('customers-add')), findsNothing);
      expect(find.byKey(const ValueKey('customers-delete-selected')), findsNothing);
      expect(find.byKey(const ValueKey('customers-select-page')), findsNothing);
      expect(find.byKey(const ValueKey('customer-select-1')), findsNothing);
      expect(find.byType(Checkbox), findsNothing);
    });

    testWidgets('create without delete: Add shows, the delete controls do not', (tester) async {
      await _pump(tester, const CustomerManagementScreen(), ['CUSTOMERS_LIST_VIEW', 'CUSTOMERS_LIST_CREATE']);
      expect(find.byKey(const ValueKey('customers-add')), findsOneWidget);
      expect(find.byKey(const ValueKey('customers-delete-selected')), findsNothing);
      expect(find.byType(Checkbox), findsNothing);
    });

    testWidgets('delete without create: the checkboxes and the delete button show, Add does not', (tester) async {
      await _pump(tester, const CustomerManagementScreen(), ['CUSTOMERS_LIST_VIEW', 'CUSTOMERS_LIST_DELETE']);
      expect(find.byKey(const ValueKey('customers-add')), findsNothing);
      expect(find.byKey(const ValueKey('customers-delete-selected')), findsOneWidget);
      expect(find.byKey(const ValueKey('customer-select-1')), findsOneWidget);
    });

    testWidgets('the purged CUSTOMER_MANAGE no longer opens the list: no Add and no Delete', (tester) async {
      await _pump(tester, const CustomerManagementScreen(), ['CUSTOMER_MANAGE']);
      expect(find.byKey(const ValueKey('customers-add')), findsNothing);
      expect(find.byKey(const ValueKey('customers-delete-selected')), findsNothing);
      expect(find.byKey(const ValueKey('customer-select-1')), findsNothing);
    });
  });

  group('Customer detail: Edit and Collect payment', () {
    Future<void> openDetail(WidgetTester tester, List<String> permissions) async {
      await _pump(tester, const CustomerManagementScreen(), permissions);
      await tester.tap(find.text('Sothy Vatanak').first);
      await tester.pumpAndSettle();
    }

    testWidgets('a view-only user sees neither the edit icon nor the collect button', (tester) async {
      await openDetail(tester, ['CUSTOMERS_LIST_VIEW', 'CUSTOMERS_CREDIT_VIEW']);
      expect(find.byKey(const ValueKey('customer-edit')), findsNothing);
      expect(find.byKey(const ValueKey('collect-payment')), findsNothing);
      // the credit card itself is still there
      expect(find.text(_l10n.customerManagementCreditAccountTitle), findsOneWidget);
    });

    testWidgets('CUSTOMERS_LIST_EDIT shows the edit icon only; CUSTOMERS_CREDIT_COLLECT shows the collect button only', (tester) async {
      await openDetail(tester, ['CUSTOMERS_LIST_VIEW', 'CUSTOMERS_LIST_EDIT']);
      expect(find.byKey(const ValueKey('customer-edit')), findsOneWidget);
      expect(find.byKey(const ValueKey('collect-payment')), findsNothing);
    });

    testWidgets('the collect button follows the collect right only (the purged credit and till permissions do not show it)', (tester) async {
      await openDetail(tester, ['CUSTOMERS_LIST_VIEW', 'CUSTOMERS_CREDIT_COLLECT']);
      expect(find.byKey(const ValueKey('collect-payment')), findsOneWidget);
      expect(find.byKey(const ValueKey('customer-edit')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      for (final p in ['CUSTOMER_CREDIT_MANAGE', 'POS_SALE']) {
        await openDetail(tester, ['CUSTOMERS_LIST_VIEW', p]);
        expect(find.byKey(const ValueKey('collect-payment')), findsNothing, reason: p);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('the purged CUSTOMER_MANAGE shows no edit icon', (tester) async {
      await openDetail(tester, ['CUSTOMERS_LIST_VIEW', 'CUSTOMER_MANAGE']);
      expect(find.byKey(const ValueKey('customer-edit')), findsNothing);
    });
  });

  // ───────────────────────────── rewards ─────────────────────────────

  group('Rewards screen: create / edit / switch need CUSTOMERS_REWARDS_MANAGE', () {
    const reward = Reward(id: 7, nameEn: 'Free coffee', pointsCost: 100, discountType: 'FIXED', discountValue: 2);

    Future<_FakeLoyalty> pumpRewards(WidgetTester tester, List<String> permissions) async {
      final loyalty = _FakeLoyalty([reward]);
      await _pump(tester, const RewardsManagementScreen(), permissions, loyalty: loyalty);
      return loyalty;
    }

    testWidgets('view only: the list shows, with no add buttons, no edit on tap and a locked switch', (tester) async {
      final loyalty = await pumpRewards(tester, ['CUSTOMERS_REWARDS_VIEW']);
      expect(find.text('Free coffee'), findsOneWidget);
      expect(find.byKey(const ValueKey('rewards-add')), findsNothing);
      expect(find.byKey(const ValueKey('rewards-add-fab')), findsNothing);
      expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
      expect(tester.widget<ListTile>(find.byType(ListTile)).onTap, isNull);
      await tester.tap(find.byType(Switch), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(loyalty.updates, isEmpty);
    });

    for (final p in ['CUSTOMERS_REWARDS_MANAGE']) {
      testWidgets('$p: add buttons, edit on tap and the switch work', (tester) async {
        final loyalty = await pumpRewards(tester, [p]);
        expect(find.byKey(const ValueKey('rewards-add')), findsOneWidget);
        expect(find.byKey(const ValueKey('rewards-add-fab')), findsOneWidget);
        expect(tester.widget<ListTile>(find.byType(ListTile)).onTap, isNotNull);
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        expect(loyalty.updates, hasLength(1));
        expect(loyalty.updates.single['active'], isFalse);
      });
    }
  });
}
