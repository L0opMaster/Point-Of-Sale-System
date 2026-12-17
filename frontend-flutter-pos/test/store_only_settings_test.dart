// "King vs. General" in Settings: a branch manager only ever reads and writes THEIR store (`/api/settings/stores/{activeStoreId}`) and
// never sees the company-wide sections; an owner keeps the company-wide settings. The saved printer setup is kept per store.
import 'package:flutter/material.dart';
import 'package:frontend_flutter_pos/core/providers/my_stores_provider.dart';
import 'package:frontend_flutter_pos/core/models/permitted_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/company_provider.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_pos/features/pos/screens/settings_modules_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/printer_profile.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/thermal_printer_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/role_permissions.dart';
import 'fixtures/idle_device_register.dart';
import 'test_l10n_helper.dart';

class _FakeApi extends ApiService {
  final List<String> gets = [];
  final List<({String path, Object? data})> puts = [];

  Map<String, dynamic> _field(Object? own, [Object? company]) =>
      {'value': own, 'inherited': own == null, 'company': company, 'effective': own ?? company};

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async {
    gets.add(path);
    if (path.startsWith('/api/settings/stores/')) {
      final id = int.parse(path.split('/').last);
      return {
        'storeId': id,
        'storeName': 'Store $id',
        'fields': {
          'displayName': _field('Store $id Cafe'),
          'address': _field('Road $id'),
          'phone': _field(null, '000'),
          'taxIdLine': _field(null),
          'receiptFooter': _field('Thanks from $id'),
          'requireShiftForSales': _field(null, true),
        },
      } as T;
    }
    // everything else is a company-wide endpoint
    if (path == '/api/settings/payment-methods' || path == '/api/settings/currencies') return {'content': <dynamic>[]} as T;
    return <String, dynamic>{} as T;
  }

  @override
  Future<T> put<T>(String path, {Object? data, Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async {
    puts.add((path: path, data: data));
    return <String, dynamic>{} as T;
  }
}

// the seeded MANAGER holds SETTINGS_MANAGE (V194 copied it into the granular Settings permissions); the OWNER holds everything
User _user(String role) => User(
    id: 1,
    email: '$role@k',
    fullName: role,
    roles: [role],
    permissions: role == 'OWNER' ? kOwnerPermissions : [...kManagerPermissions, 'SETTINGS_MANAGE', 'SETTINGS_STORE_VIEW', 'SETTINGS_STORE_MANAGE']);

Future<_FakeApi> _pump(WidgetTester tester, User user, {int? store, List<PermittedStore>? myStores}) async {
  SharedPreferences.setMockInitialValues({'app_language': 'en'});
  StoreScopedReads.reset();
  StoreScopedReads.deviceStoreId = store;
  addTearDown(StoreScopedReads.reset);
  tester.view.physicalSize = const Size(800, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final api = _FakeApi();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      idleDeviceRegister,
      settingsServiceProvider.overrideWithValue(SettingsService(api)),
      currentUserProvider.overrideWithValue(user),
      // /api/auth/me: the owner may use every store (a branch manager may not)
      storePolicyProvider.overrideWith((ref) => StorePolicy(allStoresAccess: user.roles.contains('OWNER'))),
      companyProfileProvider.overrideWith((ref) async => {}),
      if (myStores != null) myStoresProvider.overrideWith((ref) async => myStores),
    ],
    child: const MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: SettingsModulesScreen(),
    ),
  ));
  await tester.pumpAndSettle();
  return api;
}

Future<void> _open(WidgetTester tester, String category) async {
  await tester.tap(find.byKey(ValueKey('settings-category-$category')));
  await tester.pumpAndSettle();
}

const _companyWide = [
  '/api/settings/general',
  '/api/settings/company-profile',
  '/api/settings/tax',
  '/api/settings/printers',
  '/api/settings/payment-methods',
  '/api/settings/currencies',
];

void main() {
  group('a branch manager (general)', () {
    testWidgets('reads only their store: no company-wide endpoint is called', (tester) async {
      final api = await _pump(tester, _user('MANAGER'), store: 2);
      expect(api.gets, ['/api/settings/stores/2']);
      for (final path in _companyWide) {
        expect(api.gets, isNot(contains(path)), reason: path);
      }
    });

    testWidgets('the hub offers store operations only: no Payments & Currency, and "Store profile" instead of Business & Tax',
        (tester) async {
      await _pump(tester, _user('MANAGER'), store: 2);
      for (final key in ['account', 'general', 'business', 'hardware', 'network', 'pos']) {
        expect(find.byKey(ValueKey('settings-category-$key')), findsOneWidget, reason: key);
      }
      expect(find.byKey(const ValueKey('settings-category-payments')), findsNothing);
      expect(find.text('Store profile'), findsOneWidget);
      expect(find.text('Business & Tax'), findsNothing);
    });

    testWidgets('no company profile, tax, exchange rate, POS settings, stores & registers or rewards', (tester) async {
      await _pump(tester, _user('MANAGER'), store: 2);
      await _open(tester, 'business');
      expect(find.text('Company profile'), findsNothing);
      expect(find.text('Tax'), findsNothing);
      expect(find.text('Save Tax'), findsNothing);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await _open(tester, 'pos');
      expect(find.byKey(const ValueKey('settings-register-device')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-stores-registers')), findsNothing);
      expect(find.text('POS Settings'), findsNothing);
      expect(find.text('Rewards'), findsNothing);
    });

    testWidgets('the store profile is saved to THEIR store only', (tester) async {
      final api = await _pump(tester, _user('MANAGER'), store: 2);
      await _open(tester, 'business');
      expect(find.text('These settings apply to your store only: Store 2'), findsOneWidget);
      expect(find.text('Store 2 Cafe'), findsOneWidget, reason: 'preloaded from the store');

      await tester.enterText(find.widgetWithText(TextField, 'Receipt: shop name'), 'Riverside');
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final put = api.puts.single;
      expect(put.path, '/api/settings/stores/2');
      expect((put.data as Map)['values'], containsPair('displayName', 'Riverside'));
      expect((put.data as Map)['values'], containsPair('address', 'Road 2'));
    });

    testWidgets('the shift rule and the receipt footer go to the store too', (tester) async {
      final api = await _pump(tester, _user('MANAGER'), store: 1);

      await _open(tester, 'general');
      await tester.tap(find.byKey(const ValueKey('store-require-shift')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(api.puts.last.path, '/api/settings/stores/1');
      expect((api.puts.last.data as Map)['values'], {'requireShiftForSales': false});

      await tester.pageBack();
      await tester.pumpAndSettle();
      await _open(tester, 'hardware');
      await tester.enterText(find.widgetWithText(TextField, 'Receipt footer'), 'See you');
      await tester.tap(find.text('Save').first);
      await tester.pumpAndSettle();
      expect(api.puts.last.path, '/api/settings/stores/1');
      expect((api.puts.last.data as Map)['values'], {'receiptFooter': 'See you'});
      expect(api.puts.where((p) => !p.path.startsWith('/api/settings/stores/')), isEmpty, reason: 'nothing company-wide was written');
    });

    testWidgets('a manager of exactly one store, on a device with no register, works in that store (not "no store assigned")', (tester) async {
      final api = await _pump(tester, _user('MANAGER'), myStores: const [PermittedStore(id: 2, name: 'Sub 1')]);
      expect(api.gets, ['/api/settings/stores/2']);
      expect(find.textContaining('nothing to configure'), findsNothing);
      for (final path in _companyWide) {
        expect(api.gets, isNot(contains(path)), reason: path);
      }
    });

    testWidgets('a manager of several stores and no register still has to choose: nothing is guessed', (tester) async {
      final api = await _pump(tester, _user('MANAGER'),
          myStores: const [PermittedStore(id: 2, name: 'Sub 1'), PermittedStore(id: 3, name: 'Sub 2')]);
      expect(api.gets, isEmpty);
      expect(find.textContaining('nothing to configure'), findsOneWidget);
    });

    testWidgets('with no store known there is nothing to configure, and no request is made', (tester) async {
      final api = await _pump(tester, _user('MANAGER'));
      expect(api.gets, isEmpty);
      expect(find.textContaining('nothing to configure'), findsOneWidget);
    });
  });

  group('an owner (king)', () {
    testWidgets('keeps the company-wide settings and every category', (tester) async {
      final api = await _pump(tester, _user('OWNER'), store: 1);
      for (final path in _companyWide) {
        expect(api.gets, contains(path), reason: path);
      }
      expect(find.byKey(const ValueKey('settings-category-payments')), findsOneWidget);
      expect(find.text('Business & Tax'), findsOneWidget);
    });
  });

  group('printer setup per store', () {
    PrinterConfig usb(int vid) =>
        PrinterConfig(transportType: PrinterTransportType.usb, paperSize: PrinterPaperSize.mm80, usbVendorId: vid);

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      StoreScopedReads.reset();
    });
    tearDown(StoreScopedReads.reset);

    test('Store 1 and Store 2 keep completely different setups', () async {
      final service = ThermalPrinterService();
      StoreScopedReads.deviceStoreId = 1;
      await service.saveConfig(usb(111));
      StoreScopedReads.deviceStoreId = 2;
      await service.saveConfig(PrinterConfig(transportType: PrinterTransportType.network, paperSize: PrinterPaperSize.mm58, networkHost: '10.0.0.2'));

      StoreScopedReads.deviceStoreId = 1;
      final one = await service.loadConfig();
      expect([one.transportType, one.usbVendorId, one.paperSize], [PrinterTransportType.usb, 111, PrinterPaperSize.mm80]);
      StoreScopedReads.deviceStoreId = 2;
      final two = await service.loadConfig();
      expect([two.transportType, two.networkHost, two.paperSize], [PrinterTransportType.network, '10.0.0.2', PrinterPaperSize.mm58]);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('thermal_printer_config_1'), isTrue);
      expect(prefs.containsKey('thermal_printer_config_2'), isTrue);
    });

    test('a setup saved before stores existed is still found by a store with none of its own', () async {
      final service = ThermalPrinterService();
      await service.saveConfig(usb(7)); // no store known: the original key
      StoreScopedReads.deviceStoreId = 3;
      expect((await service.loadConfig()).usbVendorId, 7);
      await service.saveConfig(usb(8)); // now Store 3 has its own
      StoreScopedReads.deviceStoreId = null;
      expect((await service.loadConfig()).usbVendorId, 7, reason: 'the shared original is untouched');
    });
  });
}
