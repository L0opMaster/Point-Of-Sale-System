// Customers (list, form, credit rights, points) and the rewards catalogue on the web, and the Company / Store Settings: each card or field
// with its own right, and Store Settings bound to the store rule (top management: the App Bar's store; a branch manager: their own).
import 'package:admin_panel_flutter_web/core/auth/auth_service.dart';
import 'package:admin_panel_flutter_web/core/auth/session_provider.dart';
import 'package:admin_panel_flutter_web/core/auth/session_store.dart';
import 'package:admin_panel_flutter_web/features/shell/nav_registry.dart';
import 'package:admin_panel_flutter_web/features/shell/nav_state.dart';
import 'package:admin_panel_flutter_web/features/shell/web_shell.dart';
import 'package:admin_panel_flutter_web/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/admin_fixtures.dart' show lastBody;
import 'support/fake_backend.dart';

const List<String> _customers = ['CUSTOMERS_LIST_VIEW', 'CUSTOMERS_LIST_CREATE', 'CUSTOMERS_LIST_EDIT', 'CUSTOMERS_CREDIT_VIEW',
  'CUSTOMERS_CREDIT_LIMIT_MANAGE', 'CUSTOMERS_CREDIT_HOLD_MANAGE', 'CUSTOMERS_LOYALTY_VIEW', 'CUSTOMERS_LOYALTY_ADJUST_POINTS',
  'CUSTOMERS_REWARDS_VIEW', 'CUSTOMERS_REWARDS_MANAGE'];
const List<String> _settings = ['SETTINGS_COMPANY_VIEW', 'SETTINGS_COMPANY_MANAGE', 'SETTINGS_GENERAL_VIEW', 'SETTINGS_GENERAL_MANAGE',
  'SETTINGS_TAX_VIEW', 'SETTINGS_TAX_MANAGE', 'SETTINGS_CURRENCIES_VIEW', 'SETTINGS_CURRENCIES_MANAGE', 'SETTINGS_CURRENCIES_RATE_MANAGE',
  'SETTINGS_COMPANY_DEFAULTS_MANAGE', 'SETTINGS_LIMITS_MANAGE', 'SETTINGS_STORE_VIEW', 'SETTINGS_STORE_MANAGE'];
const List<String> _all = [...ownerPermissions, ..._customers, ..._settings];

Map<String, Object> _storeSettings(int id, String name) => {
      'storeId': id,
      'storeName': name,
      'fields': {
        'receiptFooter': {'value': null, 'inherited': true, 'company': 'Thank you!', 'effective': 'Thank you!'},
        'displayName': {'value': '$name Branch', 'inherited': false, 'company': 'Kaknnea', 'effective': '$name Branch'},
        'discountLimitPercent': {'value': null, 'inherited': true, 'company': 10, 'effective': 10},
        'requireShiftForSales': {'value': null, 'inherited': true, 'company': true, 'effective': true},
        'taxIdLine': {'value': null, 'inherited': true, 'company': null, 'effective': null},
      },
    };

Map<String, Object> _routes({required List<String> permissions, required bool allStoresAccess, List<Map<String, Object>>? myStores}) => {
      ...backendRoutes(permissions: permissions, allStoresAccess: allStoresAccess),
      '/api/users/me/stores': myStores ?? [{'id': 1, 'name': 'Central'}, {'id': 2, 'name': 'Riverside'}],
      'GET /api/customers': [
        {'id': 5, 'code': 'C-5', 'type': 'RETAIL', 'status': 'ACTIVE', 'nameEn': 'Sokha Chan', 'phone': '012 345', 'email': 'sokha@x.kh',
          'creditBalance': 25, 'creditLimit': 100, 'creditHold': false, 'loyaltyPoints': 120, 'totalSales': 900, 'overdue': true},
        {'id': 6, 'code': 'C-6', 'type': 'WHOLESALE', 'status': 'ACTIVE', 'nameEn': 'Dara Market', 'creditBalance': 0, 'creditLimit': 0,
          'creditHold': true, 'loyaltyPoints': 0, 'totalSales': 0},
      ],
      'POST /api/customers': {'id': 7, 'nameEn': 'New'},
      'PUT /api/customers/5': {'id': 5, 'nameEn': 'Sokha Chan'},
      '/api/loyalty/customers/5/points': {'customerId': 5, 'loyaltyPoints': 120, 'history': [
        {'type': 'EARN', 'points': 20, 'balanceAfter': 120, 'note': 'Sale B-9', 'createdAt': '2026-10-28T09:00:00Z'},
      ]},
      '/api/loyalty/customers/5/points/adjust': {'customerId': 5, 'loyaltyPoints': 115, 'history': <Object>[]},
      'GET /api/loyalty/rewards': [
        {'id': 3, 'nameEn': 'Free coffee', 'pointsCost': 100, 'discountType': 'FIXED', 'discountValue': 2.5, 'active': true},
      ],
      'POST /api/loyalty/rewards': {'id': 4},
      '/api/settings/company-profile': {'businessName': 'Kaknnea', 'phone': '023', 'address': 'Phnom Penh', 'receiptFooter': 'Thank you!'},
      '/api/settings/general': {'defaultLanguage': 'en', 'currency': 'USD', 'requireShiftForSales': true, 'showKhqr': false},
      '/api/settings/tax': {'taxRate': 10, 'taxEnabled': true, 'showTax': true, 'globalTaxModeEnabled': true, 'itemTaxModeEnabled': false},
      '/api/settings/company': {'values': {'discountLimitPercent': 10, 'cashOutLimit': 100, 'refundApprovalLimit': 50,
        'unassignedTicketAlertHours': 4, 'heldTicketStaleTimeoutMinutes': 30, 'requireShiftForSales': true}},
      // a PAGE, as the server sends it
      'GET /api/settings/currencies': {
        'content': [
          {'id': 1, 'code': 'USD', 'name': 'US Dollar', 'symbol': r'$', 'exchangeRate': 1, 'displayOrder': 0, 'defaultCurrency': true, 'active': true},
          {'id': 2, 'code': 'KHR', 'name': 'Riel', 'symbol': '៛', 'exchangeRate': 4100, 'displayOrder': 1, 'defaultCurrency': false, 'active': true},
        ],
        'last': true,
      },
      'POST /api/settings/currencies': {'id': 3},
      '/api/settings/stores/2': _storeSettings(2, 'Riverside'),
      '/api/settings/store': _storeSettings(1, 'Central'),
    };

Future<FakeBackend> _pump(WidgetTester tester, String route,
    {List<String> permissions = _all, bool allStoresAccess = true, int? store, List<Map<String, Object>>? myStores}) async {
  SharedPreferences.setMockInitialValues({if (store != null) 'admin_active_store_1': '$store'});
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final backend = FakeBackend(_routes(permissions: permissions, allStoresAccess: allStoresAccess, myStores: myStores));
  final store0 = MemorySessionStore(SavedSession(validToken, userJson(permissions: permissions, allStoresAccess: allStoresAccess)));
  await tester.pumpWidget(ProviderScope(overrides: [authServiceProvider.overrideWithValue(authWith(backend, store0))], child: const AdminPanelApp()));
  await tester.pumpAndSettle();
  ProviderScope.containerOf(tester.element(find.byType(WebShell))).read(currentRouteProvider.notifier).state = route;
  await tester.pumpAndSettle();
  return backend;
}

String? _text(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(ValueKey(key))).data;

void main() {
  group('Customers', () {
    testWidgets('a wide table: name, phone, email, points and credit; filters', (tester) async {
      await _pump(tester, 'customers');
      expect(find.byKey(const ValueKey('customers-table')), findsOneWidget);
      expect(find.text('sokha@x.kh'), findsOneWidget);
      expect(_text(tester, 'customer-points-5'), '120');
      expect(_text(tester, 'customer-credit-5'), r'$25.00');
      expect(_text(tester, 'customers-count'), r'2 of 2 customers · owing $25.00');
      await tester.tap(find.text('Owing'));
      await tester.pumpAndSettle();
      expect(_text(tester, 'customers-count'), startsWith('1 of 2'));
    });

    testWidgets('without the credit view there is no credit column; without create no Add', (tester) async {
      await _pump(tester, 'customers', permissions: [...ownerPermissions, 'CUSTOMERS_LIST_VIEW']);
      expect(find.text('Credit balance'), findsNothing);
      expect(find.byKey(const ValueKey('customer-credit-5')), findsNothing);
      expect(find.byKey(const ValueKey('customers-add')), findsNothing);
    });

    testWidgets('a new customer: the credit limit is sent only with its right', (tester) async {
      var b = await _pump(tester, 'customers');
      await tester.tap(find.byKey(const ValueKey('customers-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('customer-nameEn')), 'Bopha');
      await tester.enterText(find.byKey(const ValueKey('customer-phone')), '099');
      await tester.enterText(find.byKey(const ValueKey('customer-credit-limit')), '200');
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      var body = lastBody(b, 'POST', '/api/customers');
      expect((body['nameEn'], body['phone'], body['type'], body['status'], body['creditLimit'], body['creditHold']), ('Bopha', '099', 'RETAIL', 'ACTIVE', 200.0, false));
      expect(find.byKey(const ValueKey('customers-table')), findsOneWidget, reason: 'back on the list');

      b = await _pump(tester, 'add-customer', permissions: [...ownerPermissions, 'CUSTOMERS_LIST_VIEW', 'CUSTOMERS_LIST_CREATE']);
      expect(find.byKey(const ValueKey('customer-credit-limit')), findsNothing, reason: 'no credit right of any kind: no credit card');
      await tester.enterText(find.byKey(const ValueKey('customer-nameEn')), 'Bopha');
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      body = lastBody(b, 'POST', '/api/customers');
      expect(body.containsKey('creditLimit') || body.containsKey('creditHold'), isFalse, reason: 'the server keeps what it has');
    });

    testWidgets('a row opens the customer: points and their history, adjusted with a reason', (tester) async {
      final b = await _pump(tester, 'customers');
      await tester.tap(find.byKey(const ValueKey('customer-name-5')));
      await tester.pumpAndSettle();
      expect(_text(tester, 'form-title'), 'Edit Sokha Chan');
      expect(_text(tester, 'points-balance'), '120 points');
      expect(find.text('Sale B-9'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('points-adjust')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Take points'));
      await tester.enterText(find.byKey(const ValueKey('points-amount')), '5');
      await tester.enterText(find.byKey(const ValueKey('points-reason')), 'Typo at the till');
      await tester.tap(find.byKey(const ValueKey('points-save')));
      await tester.pumpAndSettle();
      expect(lastBody(b, 'POST', '/api/loyalty/customers/5/points/adjust'), {'points': -5, 'reason': 'Typo at the till'});

      await tester.enterText(find.byKey(const ValueKey('customer-email')), 'sokha@new.kh');
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      final put = lastBody(b, 'PUT', '/api/customers/5');
      expect((put['email'], put['creditLimit']), ('sokha@new.kh', 100.0));
    });

    testWidgets('without the edit right a customer opens read-only', (tester) async {
      await _pump(tester, 'customers', permissions: [...ownerPermissions, 'CUSTOMERS_LIST_VIEW']);
      await tester.tap(find.byKey(const ValueKey('customer-name-5')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('form-save')), findsNothing);
      expect(tester.widget<TextField>(find.byKey(const ValueKey('customer-nameEn'))).enabled, isFalse);
      expect(find.byKey(const ValueKey('points-balance')), findsNothing, reason: 'no loyalty view');
    });

    testWidgets('rewards: the catalogue and a new reward', (tester) async {
      final b = await _pump(tester, 'rewards');
      expect(_text(tester, 'reward-discount-3'), r'$2.50');
      await tester.tap(find.byKey(const ValueKey('rewards-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('reward-name-en')), '10% off');
      await tester.enterText(find.byKey(const ValueKey('reward-cost')), '250');
      await tester.tap(find.text('Percentage'));
      await tester.enterText(find.byKey(const ValueKey('reward-value')), '10');
      await tester.tap(find.byKey(const ValueKey('reward-save')));
      await tester.pumpAndSettle();
      final body = lastBody(b, 'POST', '/api/loyalty/rewards');
      expect((body['pointsCost'], body['discountType'], body['discountValue'], body['minOrderRequired']), (250, 'PERCENT', 10.0, false));
    });
  });

  group('Company settings', () {
    testWidgets('each card saves only what changed, on its own endpoint', (tester) async {
      final b = await _pump(tester, 'settings');
      expect(_text(tester, 'page-title'), 'Company Settings');
      for (final id in ['profile', 'general', 'tax', 'defaults', 'currencies']) {
        expect(find.byKey(ValueKey('settings-card-$id')), findsOneWidget, reason: id);
      }
      await tester.enterText(find.byKey(const ValueKey('setting-tax-taxRate')), '12.5');
      await tester.tap(find.byKey(const ValueKey('settings-save-tax')));
      await tester.pumpAndSettle();
      expect(lastBody(b, 'PUT', '/api/settings/tax'), {'taxRate': 0.125});

      await tester.enterText(find.byKey(const ValueKey('setting-defaults-discountLimitPercent')), '15');
      await tester.tap(find.byKey(const ValueKey('settings-save-defaults')));
      await tester.pumpAndSettle();
      expect(lastBody(b, 'PUT', '/api/settings/company'), {'values': {'discountLimitPercent': 15.0}});

      await tester.tap(find.byKey(const ValueKey('settings-save-general')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('settings-error-general')), findsOneWidget, reason: 'nothing changed: nothing sent');
      expect(b.requests.where((r) => r.method == 'PUT' && r.path == '/api/settings/general'), isEmpty);
    });

    testWidgets('a viewer sees read-only cards; a branch manager never sees the company defaults', (tester) async {
      await _pump(tester, 'settings', permissions: [...ownerPermissions, 'SETTINGS_TAX_VIEW', 'SETTINGS_STORE_VIEW'], allStoresAccess: false,
          myStores: [{'id': 1, 'name': 'Central'}]);
      expect(find.byKey(const ValueKey('settings-card-tax')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-save-tax')), findsNothing);
      expect(find.text('View only'), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-card-defaults')), findsNothing);
      expect(find.byKey(const ValueKey('settings-card-profile')), findsNothing);
    });

    testWidgets('currencies: the list and a new one', (tester) async {
      final b = await _pump(tester, 'settings');
      expect(_text(tester, 'currency-rate-2'), '4100.0');
      await tester.ensureVisible(find.byKey(const ValueKey('currency-add')));
      await tester.tap(find.byKey(const ValueKey('currency-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('currency-code')), 'thb');
      await tester.enterText(find.byKey(const ValueKey('currency-name')), 'Baht');
      await tester.enterText(find.byKey(const ValueKey('currency-symbol')), '฿');
      await tester.enterText(find.byKey(const ValueKey('currency-rate')), '36');
      await tester.tap(find.byKey(const ValueKey('currency-save')));
      await tester.pumpAndSettle();
      final body = lastBody(b, 'POST', '/api/settings/currencies');
      expect((body['code'], body['exchangeRate'], body['defaultCurrency']), ('THB', 36.0, false));
    });

    test('Settings no longer opens for device-only rights (printers, POS layout)', () {
      final printerOnly = AdminUser(id: 1, email: 'p@k', fullName: 'P', roles: const [], permissions: const ['SETTINGS_PRINTERS_VIEW', 'SETTINGS_POS_VIEW']);
      expect(NavRegistry.entryOf('settings')!.visibleTo(printerOnly), isFalse);
      expect(NavRegistry.menuRouteOf(NavRegistry.customerForm), 'customers');
    });
  });

  group('Store settings', () {
    testWidgets('top management: the App Bar\'s store, asked to pick one on "All stores"', (tester) async {
      var b = await _pump(tester, 'store-settings');
      expect(find.byKey(const ValueKey('store-settings-pick')), findsOneWidget);
      expect(b.requests.where((r) => r.path.startsWith('/api/settings/store')), isEmpty);

      b = await _pump(tester, 'store-settings', store: 2);
      expect(b.to('/api/settings/stores/2'), hasLength(1));
      expect(_text(tester, 'form-title'), 'Store settings · Riverside');
      expect(find.text('Use company value: Thank you!'), findsOneWidget);
      // a store value for the footer, and the name back to the company's
      await tester.tap(find.byKey(const ValueKey('store-inherit-receiptFooter')));
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('store-setting-receiptFooter')), 'See you at Riverside');
      await tester.tap(find.byKey(const ValueKey('store-inherit-displayName')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      expect(lastBody(b, 'PUT', '/api/settings/stores/2'), {'values': {'receiptFooter': 'See you at Riverside'}, 'clear': ['displayName']});
    });

    testWidgets('a branch manager is locked to their own store', (tester) async {
      final b = await _pump(tester, 'store-settings', allStoresAccess: false, myStores: [{'id': 1, 'name': 'Central'}]);
      expect(b.to('/api/settings/store'), hasLength(1));
      // (the store's theme colour is a separate read, for any store the user may use)
      expect(b.requests.where((r) => r.path.startsWith('/api/settings/stores/') && !r.path.endsWith('/theme')), isEmpty);
      expect(find.byKey(const ValueKey('store-settings-locked')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('store-inherit-discountLimitPercent')));
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('store-setting-discountLimitPercent')), '5');
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      expect(lastBody(b, 'PUT', '/api/settings/store'), {'values': {'discountLimitPercent': 5.0}});
    });
  });
}
