// Settings per store (POS): a "Company" section (only for users who may edit it) and a "This store: <name>" section whose fields show
// whether they are inherited or overridden, with a "use company value" option.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/screens/store_settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/role_permissions.dart';
import 'test_l10n_helper.dart';

Map<String, dynamic> _field(Object? own, Object? company) => {
      'value': own,
      'inherited': own == null,
      'company': company,
      'effective': own ?? company,
    };

class _FakeApi extends ApiService {
  final List<String> puts = [];
  final List<Object?> bodies = [];
  Map<String, dynamic> storeFields = {
    'discountLimitPercent': _field(null, 10),
    'cashOutLimit': _field(null, 100),
    'refundApprovalLimit': _field(null, 50),
    'unassignedTicketAlertHours': _field(null, 4),
    'heldTicketStaleTimeoutMinutes': _field(null, 30),
    'requireShiftForSales': _field(null, true),
    'displayName': _field(null, 'Company Cafe'),
    'address': _field('A road 7', 'Company street 1'),
    'phone': _field(null, '011 111'),
    'taxIdLine': _field(null, null),
    'receiptFooter': _field(null, 'Thanks'),
    'invoicePrefix': _field(null, null),
  };

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async {
    if (path == '/api/settings/store') {
      return {'storeId': 1, 'storeName': 'Branch A', 'fields': storeFields} as T;
    }
    if (path == '/api/settings/company') {
      return {
        'values': {
          'discountLimitPercent': 10,
          'cashOutLimit': 100,
          'refundApprovalLimit': 50,
          'unassignedTicketAlertHours': 4,
          'heldTicketStaleTimeoutMinutes': 30,
          'requireShiftForSales': true,
          'displayName': 'Company Cafe',
          'address': 'Company street 1',
          'phone': '011 111',
          'receiptFooter': 'Thanks',
        }
      } as T;
    }
    fail('unexpected GET $path');
  }

  @override
  Future<T> put<T>(String path, {Object? data, Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async {
    puts.add(path);
    bodies.add(data);
    if (path == '/api/settings/store' && data is Map && ((data['values'] as Map?)?['invoicePrefix'] == 'INV-')) {
      throw ApiException('"INV-" is already the start of another kind of document number', statusCode: 400);
    }
    if (path == '/api/settings/store' && data is Map) {
      final values = (data['values'] as Map?) ?? const {};
      for (final e in values.entries) {
        storeFields[e.key as String] = _field(e.value, storeFields[e.key]['company']);
      }
      for (final k in ((data['clear'] as List?) ?? const [])) {
        storeFields[k as String] = _field(null, storeFields[k]['company']);
      }
      return {'storeId': 1, 'storeName': 'Branch A', 'fields': storeFields} as T;
    }
    return {'values': (data as Map)['values']} as T;
  }
}

Future<_FakeApi> _pump(WidgetTester tester, {required bool allStores}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(900, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final api = _FakeApi();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      apiServiceProvider.overrideWithValue(api),
      storePolicyProvider.overrideWith((ref) => StorePolicy(allStoresAccess: allStores)),
      currentUserProvider.overrideWithValue(const User(id: 1, email: 'o@k', fullName: 'O', roles: ['OWNER'], permissions: kOwnerPermissions)),
    ],
    child: const MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: StoreSettingsScreen(),
    ),
  ));
  await tester.pumpAndSettle();
  return api;
}

void main() {
  testWidgets('shows a Company section and a "This store" section with inherited / overridden fields', (tester) async {
    await _pump(tester, allStores: true);
    expect(find.byKey(const ValueKey('company-settings-section')), findsOneWidget);
    expect(find.text('This store: Branch A'), findsOneWidget);
    expect(find.byKey(const ValueKey('store-setting-status-discountLimitPercent')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('store-setting-status-discountLimitPercent')), matching: find.text('Company value: 10')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('store-setting-status-address')), matching: find.text("This store's own value")), findsOneWidget);
    // only an overridden field offers "use company value"
    expect(find.byKey(const ValueKey('store-setting-clear-address')), findsOneWidget);
    expect(find.byKey(const ValueKey('store-setting-clear-discountLimitPercent')), findsNothing);
    // the alert-hours field is here
    expect(find.byKey(const ValueKey('store-setting-unassignedTicketAlertHours')), findsOneWidget);
  });

  testWidgets('a user who may not edit the company settings does not see that section', (tester) async {
    await _pump(tester, allStores: false);
    expect(find.byKey(const ValueKey('company-settings-section')), findsNothing);
    expect(find.text('This store: Branch A'), findsOneWidget);
  });

  testWidgets('saving a store value sends only what changed; "use company value" clears one', (tester) async {
    final api = await _pump(tester, allStores: true);
    await tester.enterText(find.byKey(const ValueKey('store-setting-discountLimitPercent')), '5');
    await tester.tap(find.byKey(const ValueKey('store-settings-save')));
    await tester.pumpAndSettle();
    expect(api.puts.last, '/api/settings/store');
    final body = api.bodies.last as Map;
    expect((body['values'] as Map).keys.toList(), ['discountLimitPercent']);
    expect(num.parse('${(body['values'] as Map)['discountLimitPercent']}'), 5);
    expect(find.descendant(of: find.byKey(const ValueKey('store-setting-status-discountLimitPercent')), matching: find.text("This store's own value")), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('store-setting-clear-address')));
    await tester.pumpAndSettle();
    expect((api.bodies.last as Map)['clear'], ['address']);
    expect(find.byKey(const ValueKey('store-setting-clear-address')), findsNothing, reason: 'back to inheriting');
  });

  testWidgets('saving the company section sends the changed company values', (tester) async {
    final api = await _pump(tester, allStores: true);
    await tester.enterText(find.byKey(const ValueKey('company-setting-cashOutLimit')), '90');
    await tester.tap(find.byKey(const ValueKey('company-settings-save')));
    await tester.pumpAndSettle();
    expect(api.puts.last, '/api/settings/company');
    final values = (api.bodies.last as Map)['values'] as Map;
    expect(values.keys.toList(), ['cashOutLimit']);
    expect(num.parse('${values['cashOutLimit']}'), 90);
  });

  testWidgets('the store can set the prefix of its document numbers; it is shown as "not set" until it does', (tester) async {
    final api = await _pump(tester, allStores: true);
    expect(find.byKey(const ValueKey('store-setting-invoicePrefix')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('store-setting-status-invoicePrefix')), matching: find.text('Not set (standard number format)')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('company-setting-invoicePrefix')), findsNothing, reason: 'a prefix belongs to a store; the company has none');
    await tester.enterText(find.byKey(const ValueKey('store-setting-invoicePrefix')), 'A-');
    await tester.tap(find.byKey(const ValueKey('store-settings-save')));
    await tester.pumpAndSettle();
    final values = (api.bodies.last as Map)['values'] as Map;
    expect(values, {'invoicePrefix': 'A-'});
    expect(find.descendant(of: find.byKey(const ValueKey('store-setting-status-invoicePrefix')), matching: find.text("This store's own value")), findsOneWidget);
  });

  testWidgets('a refused prefix shows the reason', (tester) async {
    await _pump(tester, allStores: true);
    await tester.enterText(find.byKey(const ValueKey('store-setting-invoicePrefix')), 'INV-');
    await tester.tap(find.byKey(const ValueKey('store-settings-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('another kind of document number'), findsOneWidget);
  });
}
