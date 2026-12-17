// Settings, the granular permissions (RBAC step 6.3): the hub shows a category only to who may view it, the POS settings form locks its security,
// loyalty and kitchen-send fields without their permission, the currency dialog makes the exchange rate read-only without the rate permission,
// the store values screen locks the approval limits - and "top management" is a permission plus the all-stores flag, never a role name.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/utils/settings_access.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/company_provider.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_pos/features/pos/screens/pos_settings_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/settings_modules_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/store_settings_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/settings_service.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/currency_edit_dialog.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_l10n_helper.dart';

final _l10n = AppLocalizationsEn();

User _holding(List<String> permissions, {List<String> roles = const ['STAFF']}) =>
    User(id: 1, email: 'u@k', fullName: 'U', roles: roles, permissions: permissions);

class _Dead implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(options, requestStream, cancelFuture) async => ResponseBody.fromString('{}', 500);
  @override
  void close({bool force = false}) {}
}

ApiService _deadApi() => ApiService.forTesting(Dio(BaseOptions(baseUrl: 'http://pos.test'))..httpClientAdapter = _Dead());

// ───────────────────────────── top management ─────────────────────────────

void main() {
  group('hasGlobalStoreAccessProvider = a permission that writes company data AND the all-stores flag', () {
    bool king(User? user, {required bool allStores}) {
      final c = ProviderContainer(overrides: [
        currentUserProvider.overrideWithValue(user),
        storePolicyProvider.overrideWith((ref) => StorePolicy(allStoresAccess: allStores)),
      ]);
      addTearDown(c.dispose);
      return c.read(hasGlobalStoreAccessProvider);
    }

    test('SETTINGS_COMPANY_DEFAULTS_MANAGE (the purged SETTINGS_MANAGE no longer counts), with every store', () {
      expect(king(_holding(['SETTINGS_COMPANY_DEFAULTS_MANAGE']), allStores: true), isTrue);
      expect(king(_holding(['SETTINGS_MANAGE']), allStores: true), isFalse);
    });

    test('the permission without every store is not top management; every store without the permission is not either', () {
      expect(king(_holding(['SETTINGS_COMPANY_DEFAULTS_MANAGE']), allStores: false), isFalse);
      expect(king(_holding(['SETTINGS_TAX_VIEW', 'SETTINGS_POS_MANAGE']), allStores: true), isFalse);
      expect(king(null, allStores: true), isFalse);
    });

    test('a role name grants nothing: OWNER and SYSTEM_ADMIN without the permission are not top management', () {
      expect(king(_holding(const [], roles: ['OWNER']), allStores: true), isFalse);
      expect(king(_holding(const [], roles: ['SYSTEM_ADMIN']), allStores: true), isFalse);
      expect(king(_holding(const [], roles: ['SYSTEM_ADMIN']), allStores: false), isFalse);
    });

    test('user-store administration is the all-stores flag AND USERS_STORES_MANAGE - no role name', () {
      bool assign(User? user, {required bool allStores}) {
        final c = ProviderContainer(overrides: [
          currentUserProvider.overrideWithValue(user),
          storePolicyProvider.overrideWith((ref) => StorePolicy(allStoresAccess: allStores)),
        ]);
        addTearDown(c.dispose);
        return c.read(canAssignUserStoresProvider);
      }

      expect(assign(_holding(const ['USERS_STORES_MANAGE']), allStores: true), isTrue);
      expect(assign(_holding(const ['USERS_STORES_MANAGE']), allStores: false), isFalse, reason: 'a branch manager is locked to their store');
      expect(assign(_holding(const []), allStores: true), isFalse, reason: 'the flag alone hands out nothing');
      expect(assign(_holding(const [], roles: ['SYSTEM_ADMIN']), allStores: false), isFalse);
      expect(assign(_holding(const [], roles: ['OWNER']), allStores: false), isFalse, reason: 'a role name grants nothing');
    });
  });

  // ───────────────────────────── the hub ─────────────────────────────

  group('the Settings hub offers a category only with its view permission', () {
    late _HubApi api;

    Future<void> pumpHub(WidgetTester tester, User user, {required bool allStores}) async {
      SharedPreferences.setMockInitialValues({'app_language': 'en'});
      StoreScopedReads.reset();
      addTearDown(StoreScopedReads.reset);
      tester.view.physicalSize = const Size(1400, 5000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      api = _HubApi();
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          settingsServiceProvider.overrideWithValue(SettingsService(api)),
          currentUserProvider.overrideWithValue(user),
          storePolicyProvider.overrideWith((ref) => StorePolicy(allStoresAccess: allStores)),
          companyProfileProvider.overrideWith((ref) async => {}),
        ],
        child: const MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: SettingsModulesScreen(),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> open(WidgetTester tester, String category) async {
      await tester.tap(find.byKey(ValueKey('settings-category-$category')));
      await tester.pumpAndSettle();
    }

    List<String> tiles() => [
          for (final c in ['account', 'general', 'business', 'payments', 'hardware', 'network', 'pos'])
            if (find.byKey(ValueKey('settings-category-$c')).evaluate().isNotEmpty) c,
        ];

    testWidgets('every category view with the company-defaults right shows every category; the purged SETTINGS_MANAGE shows only the device sections', (tester) async {
      await pumpHub(tester, _holding(['SETTINGS_COMPANY_DEFAULTS_MANAGE', ...SettingsAccess.views]), allStores: true);
      expect(tiles(), ['account', 'general', 'business', 'payments', 'hardware', 'network', 'pos']);
      await pumpHub(tester, _holding(['SETTINGS_MANAGE']), allStores: true);
      expect(tiles(), ['account', 'hardware', 'network']);
    });

    testWidgets('only SETTINGS_TAX_MANAGE: Business (the tax card) and the device sections remain; nothing else is read', (tester) async {
      await pumpHub(tester, _holding(['SETTINGS_TAX_MANAGE']), allStores: true);
      expect(tiles(), ['account', 'business', 'network']);
      expect(api.gets, unorderedEquals(['/api/settings/tax', '/api/settings/currencies']), reason: 'no read the server would refuse with 403');
      await open(tester, 'business');
      // Business shows Tax, not the company profile
      expect(find.text(_l10n.settingsTax), findsWidgets);
      expect(find.text(_l10n.settingsCompanyProfile), findsNothing);
    });

    testWidgets('Payments & Currencies appears with either payment methods or currencies view', (tester) async {
      await pumpHub(tester, _holding(['SETTINGS_CURRENCIES_VIEW']), allStores: true);
      // not top management (no permission that writes company data): the store layout, which has no Payments category
      expect(tiles(), isNot(contains('payments')));
      await pumpHub(tester, _holding(['SETTINGS_CURRENCIES_MANAGE']), allStores: true);
      expect(tiles(), contains('payments'));
      expect(tiles(), isNot(contains('general')));
      expect(tiles(), isNot(contains('hardware')));
      expect(tiles(), isNot(contains('pos')));
    });

    testWidgets('the POS tile needs SETTINGS_POS_VIEW (for top management); without it only the register entries remain', (tester) async {
      await pumpHub(tester, _holding(['SETTINGS_COMPANY_DEFAULTS_MANAGE', 'SETTINGS_POS_VIEW']), allStores: true);
      expect(tiles(), contains('pos'));
      await pumpHub(tester, _holding(['SETTINGS_COMPANY_DEFAULTS_MANAGE']), allStores: true);
      expect(tiles(), isNot(contains('pos')), reason: 'no POS view and no register view');
      await pumpHub(tester, _holding(['SETTINGS_COMPANY_DEFAULTS_MANAGE', 'SHIFTS_REGISTERS_VIEW']), allStores: true);
      expect(tiles(), contains('pos'), reason: 'the register entries keep their own permission');
      await open(tester, 'pos');
      expect(find.text(_l10n.settingsPosSettings), findsNothing);
      expect(find.byKey(const ValueKey('settings-register-device')), findsOneWidget);
    });

    testWidgets('the Rewards card of the POS category needs CUSTOMERS_REWARDS_VIEW (LOYALTY_MANAGE and SETTINGS_MANAGE no longer show it)', (tester) async {
      final rewards = find.text(_l10n.rewardsManagementTitle);
      await pumpHub(tester, _holding(['SETTINGS_COMPANY_DEFAULTS_MANAGE', 'SETTINGS_POS_VIEW', 'CUSTOMERS_REWARDS_VIEW']), allStores: true);
      await open(tester, 'pos');
      expect(rewards, findsWidgets);
      await pumpHub(tester, _holding(['SETTINGS_COMPANY_DEFAULTS_MANAGE', 'SETTINGS_POS_VIEW', 'LOYALTY_MANAGE']), allStores: true);
      await open(tester, 'pos');
      expect(rewards, findsNothing, reason: 'LOYALTY_MANAGE was purged');
      await pumpHub(tester, _holding(['SETTINGS_COMPANY_DEFAULTS_MANAGE', 'SETTINGS_POS_VIEW', 'SETTINGS_MANAGE']), allStores: true);
      await open(tester, 'pos');
      expect(rewards, findsNothing, reason: 'the rewards endpoints refuse a caller without a customers permission');
      await pumpHub(tester, _holding(['SETTINGS_COMPANY_DEFAULTS_MANAGE', 'SETTINGS_POS_VIEW', 'CUSTOMERS_LOYALTY_VIEW']), allStores: true);
      await open(tester, 'pos');
      expect(rewards, findsNothing, reason: 'the loyalty view is not the rewards view');
    });

    testWidgets('a user who is not top management gets the store layout: SETTINGS_POS_VIEW does not add company-wide tiles, and no store view means no store read', (tester) async {
      await pumpHub(tester, _holding(['SETTINGS_POS_VIEW', 'SETTINGS_TAX_VIEW']), allStores: true);
      expect(tiles(), isNot(contains('general')));
      expect(tiles(), isNot(contains('business')));
      expect(tiles(), isNot(contains('payments')));
      expect(api.gets.where((g) => g.startsWith('/api/settings/stores/')), isEmpty);
    });

    testWidgets('a view-only user sees the card but cannot save it: the fields are locked and the save button is replaced by a note', (tester) async {
      await pumpHub(tester, _holding(['SETTINGS_TAX_VIEW', 'SETTINGS_COMPANY_DEFAULTS_MANAGE']), allStores: true);
      expect(tiles(), contains('business'));
      await open(tester, 'business');
      expect(find.text(_l10n.settingsSaveTax), findsNothing);
      expect(find.byKey(const ValueKey('settings-read-only-hint')), findsOneWidget);
    });
  });

  // ───────────────────────────── the POS settings form ─────────────────────────────

  group('POS settings form: security, loyalty and kitchen-send fields need their own permission', () {
    Future<_PosSettings> pumpPos(WidgetTester tester, List<String> permissions) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1000, 7000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fake = _PosSettings();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          settingsServiceProvider.overrideWithValue(fake),
          currentUserProvider.overrideWithValue(_holding(permissions)),
          apiServiceProvider.overrideWithValue(_deadApi()),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: PosSettingsScreen(),
        ),
      ));
      await tester.pumpAndSettle();
      return fake;
    }

    Finder tile(String title) => find.widgetWithText(SwitchListTile, title);
    bool value(WidgetTester tester, String title) => tester.widget<SwitchListTile>(tile(title)).value;

    Future<void> tapTile(WidgetTester tester, String title) async {
      await tester.tap(tile(title), warnIfMissed: false);
      await tester.pump();
    }

    Future<void> save(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('pos-settings-save')));
      await tester.pumpAndSettle();
    }

    testWidgets('POS_MANAGE alone: the PIN, discount-reason and loyalty switches do not change, and none of those fields is sent', (tester) async {
      final fake = await pumpPos(tester, ['SETTINGS_POS_MANAGE']);
      for (final title in [_l10n.posSettingsScreenRequirePin, _l10n.posSettingsScreenRequireDiscountReason, _l10n.posSettingsScreenLoyaltyEnabled]) {
        final before = value(tester, title);
        await tapTile(tester, title);
        expect(value(tester, title), before, reason: '$title is locked');
      }
      // the lock says why
      expect(find.descendant(of: find.byKey(const ValueKey('pos-settings-security-card')), matching: find.text(_l10n.settingsNoPermissionToChange)), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('pos-settings-loyalty-card')), matching: find.text(_l10n.settingsNoPermissionToChange)), findsOneWidget);
      // an ordinary POS field is still theirs
      await tapTile(tester, _l10n.posSettingsScreenAutoPrint);
      await save(tester);
      expect(fake.updates, hasLength(1));
      final sent = fake.updates.single;
      for (final key in ['requirePinForPos', 'requireDiscountReason', 'loyaltyEnabled', 'loyaltyEarnRate', 'loyaltyMinRedeemPoints', 'loyaltyCombinedRedeemEnabled']) {
        expect(sent.containsKey(key), isFalse, reason: key);
      }
      expect(sent['autoPrintReceipt'], isTrue);
      // the limits are not part of this form at all
      for (final key in ['discountLimitPercent', 'cashOutLimit', 'refundApprovalLimit']) {
        expect(sent.containsKey(key), isFalse, reason: key);
      }
      // and the general update for the kitchen switch is not attempted without a general right
      expect(fake.generalUpdates, isEmpty);
    });

    testWidgets('POS_MANAGE + SETTINGS_POS_SECURITY_MANAGE: the security fields change and are sent; loyalty stays locked', (tester) async {
      final fake = await pumpPos(tester, ['SETTINGS_POS_MANAGE', 'SETTINGS_POS_SECURITY_MANAGE']);
      await tapTile(tester, _l10n.posSettingsScreenRequirePin);
      await tapTile(tester, _l10n.posSettingsScreenRequireDiscountReason);
      expect(value(tester, _l10n.posSettingsScreenRequirePin), isTrue);
      expect(value(tester, _l10n.posSettingsScreenRequireDiscountReason), isTrue);
      final loyalty = value(tester, _l10n.posSettingsScreenLoyaltyEnabled);
      await tapTile(tester, _l10n.posSettingsScreenLoyaltyEnabled);
      expect(value(tester, _l10n.posSettingsScreenLoyaltyEnabled), loyalty);
      await save(tester);
      final sent = fake.updates.single;
      expect(sent['requirePinForPos'], isTrue);
      expect(sent['requireDiscountReason'], isTrue);
      expect(sent.containsKey('loyaltyEnabled'), isFalse);
    });

    testWidgets('POS_MANAGE + the purged LOYALTY_MANAGE: the loyalty fields stay locked', (tester) async {
      final fake = await pumpPos(tester, ['SETTINGS_POS_MANAGE', 'LOYALTY_MANAGE']);
      await tapTile(tester, _l10n.posSettingsScreenLoyaltyEnabled);
      expect(value(tester, _l10n.posSettingsScreenLoyaltyEnabled), isTrue, reason: 'unchanged');
      await save(tester);
      expect(fake.updates.single.containsKey('loyaltyEnabled'), isFalse);
    });

    testWidgets('POS_MANAGE + CUSTOMERS_REWARDS_MANAGE (the Customers menu permission) also unlocks the loyalty fields; security stays locked', (tester) async {
      final fake = await pumpPos(tester, ['SETTINGS_POS_MANAGE', 'CUSTOMERS_REWARDS_MANAGE']);
      await tapTile(tester, _l10n.posSettingsScreenLoyaltyEnabled);
      expect(value(tester, _l10n.posSettingsScreenLoyaltyEnabled), isFalse);
      await tapTile(tester, _l10n.posSettingsScreenRequirePin);
      expect(value(tester, _l10n.posSettingsScreenRequirePin), isFalse);
      await save(tester);
      expect(fake.updates.single['loyaltyEnabled'], isFalse);
      expect(fake.updates.single.containsKey('requirePinForPos'), isFalse);
    });

    testWidgets('POS_MANAGE + POS_SECURITY_MANAGE + REWARDS_MANAGE + GENERAL_MANAGE unlock every field, the kitchen-send switch included; the purged SETTINGS_MANAGE unlocks none', (tester) async {
      final fake = await pumpPos(tester, ['SETTINGS_POS_MANAGE', 'SETTINGS_POS_SECURITY_MANAGE', 'CUSTOMERS_REWARDS_MANAGE', 'SETTINGS_GENERAL_MANAGE']);
      await tapTile(tester, _l10n.posSettingsScreenRequirePin);
      await tapTile(tester, _l10n.posSettingsScreenLoyaltyEnabled);
      await tapTile(tester, _l10n.settingsKitchenSendTitle);
      await save(tester);
      final sent = fake.updates.single;
      expect(sent['requirePinForPos'], isTrue);
      expect(sent['loyaltyEnabled'], isFalse);
      expect(fake.generalUpdates, [
        {'kitchenSendEnabled': true}
      ]);
    });

    testWidgets('POS_MANAGE alone cannot flip the kitchen-send switch (it is a general setting) and does not try to save it', (tester) async {
      final fake = await pumpPos(tester, ['SETTINGS_POS_MANAGE']);
      await tapTile(tester, _l10n.settingsKitchenSendTitle);
      expect(value(tester, _l10n.settingsKitchenSendTitle), isFalse);
      await save(tester);
      expect(fake.generalUpdates, isEmpty);
    });

    testWidgets('a view-only user (SETTINGS_POS_VIEW) cannot save at all', (tester) async {
      final fake = await pumpPos(tester, ['SETTINGS_POS_VIEW']);
      final button = tester.widget<ElevatedButton>(find.byKey(const ValueKey('pos-settings-save')));
      expect(button.onPressed, isNull);
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('pos-settings-save-icon'))).onPressed, isNull);
      expect(fake.updates, isEmpty);
    });
  });

  // ───────────────────────────── currencies ─────────────────────────────

  group('Currencies: the exchange rate is read-only without SETTINGS_CURRENCIES_RATE_MANAGE', () {
    TextField field(WidgetTester tester, String key) => tester.widget<TextField>(find.byKey(ValueKey(key)));

    testWidgets('without the right: the rate field is disabled and says why; name and symbol still edit; Save returns the rate unchanged', (tester) async {
      CurrencyEdit? result;
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showDialog<CurrencyEdit>(
              context: context,
              builder: (_) => const CurrencyEditDialog(
                currency: {'id': 3, 'code': 'KHR', 'name': 'Riel', 'symbol': '៛', 'exchangeRate': 4000.0},
                canEditRate: false,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(field(tester, 'currency-rate-field').enabled, isFalse);
      expect(field(tester, 'currency-rate-field').readOnly, isTrue);
      expect(find.text(_l10n.settingsNoPermissionToChange), findsOneWidget);
      expect(field(tester, 'currency-name-field').enabled, isTrue);
      await tester.enterText(find.byKey(const ValueKey('currency-name-field')), 'Cambodian Riel');
      await tester.tap(find.byKey(const ValueKey('currency-rate-field')), warnIfMissed: false);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('currency-save')));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.name, 'Cambodian Riel');
      expect(result!.rateText, '4000.0', reason: 'the rate is the currency\'s own, untouched');
    });

    testWidgets('with the right: the rate is editable and comes back as typed', (tester) async {
      CurrencyEdit? result;
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showDialog<CurrencyEdit>(
              context: context,
              builder: (_) => const CurrencyEditDialog(
                currency: {'id': 3, 'code': 'KHR', 'name': 'Riel', 'symbol': '៛', 'exchangeRate': 4000.0},
                canEditRate: true,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(field(tester, 'currency-rate-field').enabled, isTrue);
      expect(find.text(_l10n.settingsNoPermissionToChange), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('currency-rate-field')), '4100');
      await tester.tap(find.byKey(const ValueKey('currency-save')));
      await tester.pumpAndSettle();
      expect(result!.rateText, '4100');
    });

    Future<_HubApi> pumpPayments(WidgetTester tester, List<String> permissions) async {
      SharedPreferences.setMockInitialValues({'app_language': 'en'});
      tester.view.physicalSize = const Size(1400, 5000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _HubApi();
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          settingsServiceProvider.overrideWithValue(SettingsService(api)),
          currentUserProvider.overrideWithValue(_holding(permissions)),
          storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
          companyProfileProvider.overrideWith((ref) async => {}),
        ],
        child: const MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: SettingsModulesScreen(),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-category-payments')));
      await tester.pumpAndSettle();
      return api;
    }

    testWidgets('in Settings: with only SETTINGS_CURRENCIES_MANAGE the PUT carries the rate unchanged; with the rate permission it carries the new one', (tester) async {
      var api = await pumpPayments(tester, ['SETTINGS_CURRENCIES_MANAGE']);
      await tester.tap(find.byKey(const ValueKey('currency-edit-KHR')));
      await tester.pumpAndSettle();
      expect(field(tester, 'currency-rate-field').enabled, isFalse);
      await tester.enterText(find.byKey(const ValueKey('currency-name-field')), 'Riel 2');
      await tester.tap(find.byKey(const ValueKey('currency-save')));
      await tester.pumpAndSettle();
      var put = api.puts.single;
      expect(put.path, '/api/settings/currencies/3');
      expect(put.data['exchangeRate'], 4000.0);
      expect(put.data['name'], 'Riel 2');

      api = await pumpPayments(tester, ['SETTINGS_CURRENCIES_MANAGE', 'SETTINGS_CURRENCIES_RATE_MANAGE']);
      await tester.tap(find.byKey(const ValueKey('currency-edit-KHR')));
      await tester.pumpAndSettle();
      expect(field(tester, 'currency-rate-field').enabled, isTrue);
      await tester.enterText(find.byKey(const ValueKey('currency-rate-field')), '4150');
      await tester.tap(find.byKey(const ValueKey('currency-save')));
      await tester.pumpAndSettle();
      put = api.puts.single;
      expect(put.data['exchangeRate'], 4150.0);
    });

    testWidgets('in Settings: with only the view permission the currency cannot be edited or switched', (tester) async {
      await pumpPayments(tester, ['SETTINGS_CURRENCIES_VIEW', 'SETTINGS_COMPANY_DEFAULTS_MANAGE']);
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('currency-edit-KHR'))).onPressed, isNull);
      expect(tester.widget<Switch>(find.descendant(of: find.byType(ListTile), matching: find.byType(Switch)).first).onChanged, isNull);
    });
  });

  // ───────────────────────────── company & store values ─────────────────────────────

  group('Company & store values: the approval limits need SETTINGS_LIMITS_MANAGE', () {
    Future<_StoreApi> pumpStore(WidgetTester tester, List<String> permissions, {bool allStores = false}) async {
      SharedPreferences.setMockInitialValues({});
      StoreScopedReads.reset();
      addTearDown(StoreScopedReads.reset);
      tester.view.physicalSize = const Size(900, 3600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _StoreApi();
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          apiServiceProvider.overrideWithValue(api),
          currentUserProvider.overrideWithValue(_holding(permissions)),
          storePolicyProvider.overrideWith((ref) => StorePolicy(allStoresAccess: allStores)),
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

    bool locked(WidgetTester tester, String key) =>
        find.ancestor(of: find.byKey(ValueKey(key)), matching: find.byType(IgnorePointer)).evaluate().any((e) => (e.widget as IgnorePointer).ignoring);

    testWidgets('STORE_MANAGE alone: the three limits are locked (with a note), the other store values are editable', (tester) async {
      final api = await pumpStore(tester, ['SETTINGS_STORE_MANAGE']);
      for (final k in ['discountLimitPercent', 'cashOutLimit', 'refundApprovalLimit']) {
        expect(locked(tester, 'store-setting-$k'), isTrue, reason: k);
        expect(find.byKey(ValueKey('store-setting-locked-$k')), findsOneWidget, reason: k);
      }
      for (final k in ['address', 'phone', 'receiptFooter', 'unassignedTicketAlertHours']) {
        expect(locked(tester, 'store-setting-$k'), isFalse, reason: k);
      }
      await tester.enterText(find.byKey(const ValueKey('store-setting-address')), 'New road 9');
      await tester.tap(find.byKey(const ValueKey('store-settings-save')));
      await tester.pumpAndSettle();
      final values = (api.putBodies.single['values'] as Map);
      expect(values.keys, ['address']);
    });

    testWidgets('STORE_MANAGE + LIMITS_MANAGE: a limit is editable and saved', (tester) async {
      final api = await pumpStore(tester, ['SETTINGS_STORE_MANAGE', 'SETTINGS_LIMITS_MANAGE']);
      expect(locked(tester, 'store-setting-discountLimitPercent'), isFalse);
      expect(find.byKey(const ValueKey('store-setting-locked-discountLimitPercent')), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('store-setting-discountLimitPercent')), '5');
      await tester.tap(find.byKey(const ValueKey('store-settings-save')));
      await tester.pumpAndSettle();
      expect((api.putBodies.single['values'] as Map)['discountLimitPercent'], 5);
    });

    testWidgets('the purged SETTINGS_MANAGE no longer unlocks the limits', (tester) async {
      await pumpStore(tester, ['SETTINGS_STORE_VIEW', 'SETTINGS_MANAGE']);
      expect(locked(tester, 'store-setting-cashOutLimit'), isTrue);
    });

    testWidgets('a view-only user (SETTINGS_STORE_VIEW) sees the values but cannot save', (tester) async {
      await pumpStore(tester, ['SETTINGS_STORE_VIEW']);
      expect(locked(tester, 'store-setting-address'), isTrue);
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('store-settings-save'))).onPressed, isNull);
    });

    testWidgets('the company section needs SETTINGS_COMPANY_DEFAULTS_MANAGE and every store; its limits need LIMITS_MANAGE', (tester) async {
      await pumpStore(tester, ['SETTINGS_STORE_MANAGE'], allStores: true);
      expect(find.byKey(const ValueKey('company-settings-section')), findsNothing, reason: 'every store but no company-defaults permission');
      await pumpStore(tester, ['SETTINGS_COMPANY_DEFAULTS_MANAGE'], allStores: false);
      expect(find.byKey(const ValueKey('company-settings-section')), findsNothing, reason: 'the permission but not every store');
      final api = await pumpStore(tester, ['SETTINGS_COMPANY_DEFAULTS_MANAGE'], allStores: true);
      expect(find.byKey(const ValueKey('company-settings-section')), findsOneWidget);
      expect(locked(tester, 'company-setting-cashOutLimit'), isTrue);
      expect(find.byKey(const ValueKey('company-setting-locked-cashOutLimit')), findsOneWidget);
      expect(locked(tester, 'company-setting-address'), isFalse);
      await tester.enterText(find.byKey(const ValueKey('company-setting-address')), 'HQ road');
      await tester.ensureVisible(find.byKey(const ValueKey('company-settings-save')));
      await tester.tap(find.byKey(const ValueKey('company-settings-save')));
      await tester.pumpAndSettle();
      expect((api.putBodies.single['values'] as Map).keys, ['address']);
    });
  });
}

// ───────────────────────────── fakes ─────────────────────────────

class _Put {
  _Put(this.path, this.data);
  final String path;
  final Map<String, dynamic> data;
}

/// The company-wide endpoints the hub reads (and the currency PUT), recording every call.
class _HubApi extends ApiService {
  final List<String> gets = [];
  final List<_Put> puts = [];

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async {
    gets.add(path);
    switch (path) {
      case '/api/settings/payment-methods':
        return {
          'content': [
            {'id': 1, 'code': 'CASH', 'name': 'Cash', 'active': true},
          ]
        } as T;
      case '/api/settings/currencies':
        return {
          'content': [
            {'id': 2, 'code': 'USD', 'symbol': r'$', 'name': 'US Dollar', 'active': true, 'defaultCurrency': true, 'exchangeRate': 1.0},
            {'id': 3, 'code': 'KHR', 'symbol': '៛', 'name': 'Riel', 'active': true, 'defaultCurrency': false, 'exchangeRate': 4000.0},
          ]
        } as T;
      case '/api/settings/tax':
        return {'itemTaxModeEnabled': true, 'globalTaxModeEnabled': false, 'taxRate': 0.0} as T;
      case '/api/settings/general':
        return {'defaultLanguage': 'en', 'currency': 'USD', 'receiptFooter': 'Thanks', 'showKhqr': false, 'requireShiftForSales': false} as T;
      case '/api/settings/company-profile':
        return {'businessName': 'Kaknnea Cafe'} as T;
      case '/api/settings/printers':
        return {'invoiceFooter': 'Footer'} as T;
    }
    return <String, dynamic>{} as T;
  }

  @override
  Future<T> put<T>(String path, {Object? data, Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async {
    puts.add(_Put(path, (data as Map).cast<String, dynamic>()));
    return data.cast<String, dynamic>() as T;
  }
}

class _PosSettings extends SettingsService {
  _PosSettings() : super(ApiService());
  final List<Map<String, dynamic>> updates = [];
  final List<Map<String, dynamic>> generalUpdates = [];

  @override
  Future<Map<String, dynamic>> getPosSettings() async => {
        'currency': 'KHR',
        'requirePinForPos': false,
        'requireDiscountReason': false,
        'loyaltyEnabled': true,
        'loyaltyEarnRate': 1000,
        'loyaltyMinRedeemPoints': 0,
        'loyaltyCombinedRedeemEnabled': true,
        'autoPrintReceipt': false,
      };
  @override
  Future<Map<String, dynamic>> getDiscountPresets() async => {'presets': []};
  @override
  Future<Map<String, dynamic>> getGeneral() async => {'kitchenSendEnabled': false};
  @override
  Future<Map<String, dynamic>> updateGeneral(Map<String, dynamic> request) async {
    generalUpdates.add(request);
    return request;
  }

  @override
  Future<Map<String, dynamic>> updatePosSettings(Map<String, dynamic> request) async {
    updates.add(request);
    return request;
  }
}

Map<String, dynamic> _f(Object? own, Object? company) => {'value': own, 'inherited': own == null, 'company': company, 'effective': own ?? company};

class _StoreApi extends ApiService {
  final List<Map<String, dynamic>> putBodies = [];

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async {
    if (path == '/api/settings/store') {
      return {
        'storeId': 1,
        'storeName': 'Branch A',
        'fields': {
          'discountLimitPercent': _f(null, 10),
          'cashOutLimit': _f(null, 100),
          'refundApprovalLimit': _f(null, 50),
          'unassignedTicketAlertHours': _f(null, 4),
          'heldTicketStaleTimeoutMinutes': _f(null, 30),
          'requireShiftForSales': _f(null, true),
          'displayName': _f(null, 'Company Cafe'),
          'address': _f('A road 7', 'Company street 1'),
          'phone': _f(null, '011 111'),
          'taxIdLine': _f(null, null),
          'receiptFooter': _f(null, 'Thanks'),
          'invoicePrefix': _f(null, null),
          'primaryColor': _f(null, null),
        },
      } as T;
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
    putBodies.add((data as Map).cast<String, dynamic>());
    if (path == '/api/settings/store') {
      return (await get<Map<String, dynamic>>('/api/settings/store')) as T;
    }
    return {'values': data['values']} as T;
  }
}
