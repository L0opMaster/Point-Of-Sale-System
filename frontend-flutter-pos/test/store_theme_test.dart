// Per-store theme colour: the colour parsing, the provider that follows the active store (with a startup cache), the effective colour
// main.dart applies, and the Theme Color selector in the store settings screen.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/models/permitted_store.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/main_color_provider.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/providers/my_stores_provider.dart';
import 'package:frontend_flutter_pos/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_pos/core/providers/store_theme_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_pos/features/pos/screens/store_settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/role_permissions.dart';
import 'test_l10n_helper.dart';

/// Serves a colour per store for `/api/settings/stores/{id}/theme`, plus the store-settings endpoints; records the calls.
class _FakeApi extends ApiService {
  final Map<int, String?> colors = {1: '#E53935', 2: '#1E88E5', 3: '#00897B'};
  final List<String> gets = [];
  final List<Map<String, dynamic>> storePuts = [];
  bool failThemeGet = false;
  bool forbidThemeGet = false;

  Map<String, dynamic> _fields(String? color) => {
        'primaryColor': {'value': color, 'inherited': color == null, 'company': null, 'effective': color},
        'displayName': {'value': null, 'inherited': true, 'company': 'Cafe', 'effective': 'Cafe'},
      };

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async {
    gets.add(path);
    final m = RegExp(r'/api/settings/stores/(\d+)/theme').firstMatch(path);
    if (m != null) {
      if (failThemeGet) throw ApiException('offline');
      if (forbidThemeGet) throw ApiException('Forbidden', statusCode: 403);
      final id = int.parse(m.group(1)!);
      return {'storeId': id, 'primaryColor': colors[id]} as T;
    }
    if (path == '/api/settings/store') {
      final id = (queryParameters?['storeId'] as int?) ?? 1;
      return {'storeId': id, 'storeName': 'Store $id', 'fields': _fields(colors[id])} as T;
    }
    return <String, dynamic>{} as T;
  }

  @override
  Future<T> put<T>(String path, {Object? data, Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async {
    storePuts.add({'path': path, 'data': data, 'query': queryParameters});
    final id = (queryParameters?['storeId'] as int?) ?? 1;
    final values = ((data as Map)['values'] as Map?) ?? const {};
    if (values.containsKey('primaryColor')) colors[id] = values['primaryColor'] as String?;
    for (final k in ((data['clear'] as List?) ?? const [])) {
      if (k == 'primaryColor') colors[id] = null;
    }
    return {'storeId': id, 'storeName': 'Store $id', 'fields': _fields(colors[id])} as T;
  }
}

User _user(List<String> roles) => User(id: 1, email: 'u@k', fullName: 'U', roles: roles, permissions: kOwnerPermissions);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StoreScopedReads.reset();
    PosTheme.applyMainColor(const Color(0xFF009688));
  });
  tearDown(StoreScopedReads.reset);

  group('hex colours', () {
    test('parse "#RRGGBB" (with or without #), reject the rest, and format back', () {
      expect(parseHexColor('#E53935'), const Color(0xFFE53935));
      expect(parseHexColor('e53935'), const Color(0xFFE53935));
      expect(parseHexColor(' #00897b '), const Color(0xFF00897B));
      for (final bad in [null, '', '#FFF', '#GGGGGG', 'red', '#12345678']) {
        expect(parseHexColor(bad), isNull, reason: '$bad');
      }
      expect(colorToHex(const Color(0xFF1E88E5)), '#1E88E5');
    });
  });

  group('StoreThemeNotifier', () {
    test('loads the store colour, applies it and caches it', () async {
      final api = _FakeApi();
      final notifier = StoreThemeNotifier(api);
      await notifier.loadFor(1);
      expect(notifier.state, const Color(0xFFE53935));
      expect(api.gets, contains('/api/settings/stores/1/theme'));
      expect((await SharedPreferences.getInstance()).getString('store_theme_primary_color'), '#E53935');
    });

    test('a terminal paints its cached colour at once on startup, before the network answers', () async {
      SharedPreferences.setMockInitialValues({'store_theme_primary_color': '#8E24AA'});
      final notifier = StoreThemeNotifier(_FakeApi());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(notifier.state, const Color(0xFF8E24AA));
    });

    test('offline keeps the colour that is showing; a store with no colour clears it', () async {
      final api = _FakeApi();
      final notifier = StoreThemeNotifier(api);
      await notifier.loadFor(2);
      expect(notifier.state, const Color(0xFF1E88E5));

      api.failThemeGet = true;
      await notifier.loadFor(1);
      expect(notifier.state, const Color(0xFF1E88E5), reason: 'the failed load changes nothing');

      api.failThemeGet = false;
      api.colors[1] = null;
      await notifier.loadFor(1);
      expect(notifier.state, isNull);
      expect((await SharedPreferences.getInstance()).getString('store_theme_primary_color'), isNull);
    });

    test('a 403 on the theme read is swallowed: no colour for that store, the cached colour stays for the next start', () async {
      final api = _FakeApi();
      final notifier = StoreThemeNotifier(api);
      await notifier.loadFor(2);
      expect(notifier.state, const Color(0xFF1E88E5));

      api.forbidThemeGet = true;
      await expectLater(notifier.loadFor(1), completes);
      expect(notifier.state, isNull, reason: 'falls back to the device colour instead of showing another store\'s');
      expect((await SharedPreferences.getInstance()).getString('store_theme_primary_color'), '#1E88E5', reason: 'the cache is untouched');
    });

    test('no store, no request', () async {
      final api = _FakeApi();
      await StoreThemeNotifier(api).loadFor(null);
      expect(api.gets, isEmpty);
    });
  });

  group('following the active store', () {
    ProviderContainer container(_FakeApi api, User? user, {List<String> roles = const ['OWNER']}) {
      final c = ProviderContainer(overrides: [
        apiServiceProvider.overrideWithValue(api),
        if (user != null && user.roles.contains('OWNER')) storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
        currentUserProvider.overrideWithValue(user),
        myStoresProvider.overrideWith((ref) async => const [
              PermittedStore(id: 1, name: 'Store 1'),
              PermittedStore(id: 2, name: 'Store 2'),
            ]),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('a king switching store loads that store\'s colour', () async {
      final api = _FakeApi();
      final c = container(api, _user(['OWNER']));
      c.read(storeThemeColorProvider);
      c.read(storeContextProvider.notifier).select(1);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.read(storeThemeColorProvider), const Color(0xFFE53935));

      c.read(storeContextProvider.notifier).select(2);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.read(storeThemeColorProvider), const Color(0xFF1E88E5));
      expect(api.gets.where((g) => g.contains('/theme')), containsAll(['/api/settings/stores/1/theme', '/api/settings/stores/2/theme']));
    });

    test('nobody signed in = no request (a 401 would bounce the app to login)', () async {
      final api = _FakeApi();
      final c = container(api, null);
      c.read(storeThemeColorProvider);
      StoreScopedReads.deviceStoreId = 1;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(api.gets, isEmpty);
    });
  });

  group('effective colour', () {
    Future<Color> effective({Color? store, Color device = const Color(0xFF4CAF50)}) async {
      SharedPreferences.setMockInitialValues({'app_main_color': device.toARGB32()});
      final c = ProviderContainer(overrides: [
        storeThemeColorProvider.overrideWith((ref) => StoreThemeNotifier(_FakeApi())..state = store),
      ]);
      addTearDown(c.dispose);
      c.read(mainColorProvider.notifier).state = device;
      return c.read(effectiveMainColorProvider);
    }

    test('a store colour wins over the device choice', () async {
      expect(await effective(store: const Color(0xFFE53935)), const Color(0xFFE53935));
    });

    test('no store colour, or the default teal, leaves the device choice alone', () async {
      expect(await effective(store: null), const Color(0xFF4CAF50));
      expect(await effective(store: const Color(0xFF00897B)), const Color(0xFF4CAF50));
    });
  });

  group('Store Settings: Theme Color', () {
    Future<_FakeApi> pump(WidgetTester tester, {int? deviceStore, User? user, bool allStores = false, int? switcherStore}) async {
      tester.view.physicalSize = const Size(900, 3200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      StoreScopedReads.deviceStoreId = deviceStore;
      StoreScopedReads.switcherStoreId = switcherStore;
      final api = _FakeApi();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          apiServiceProvider.overrideWithValue(api),
          // a signed-in user with the Settings permissions unless a test says otherwise (the screen's fields need SETTINGS_STORE_MANAGE)
          currentUserProvider.overrideWithValue(user ?? _user(const ['OWNER'])),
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

    testWidgets('shows the store\'s colour in the selector and the hex box', (tester) async {
      await pump(tester, deviceStore: 1);
      expect(find.text('Theme Color'), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const ValueKey('store-setting-primaryColor'))).controller!.text, '#E53935');
      expect(find.text('Red'), findsWidgets);
    });

    testWidgets('picking a preset and saving sends it for the active store and applies it at once', (tester) async {
      final api = await pump(tester, deviceStore: 2, user: _user(['MANAGER']));
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Purple').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('store-settings-save')));
      await tester.tap(find.byKey(const ValueKey('store-settings-save')));
      await tester.pumpAndSettle();

      final put = api.storePuts.single;
      expect((put['data'] as Map)['values'], {'primaryColor': '#8E24AA'});
      expect((put['query'] as Map)['storeId'], 2, reason: 'a general edits only their own (device) store');
      final container = ProviderScope.containerOf(tester.element(find.byType(StoreSettingsScreen)));
      expect(container.read(storeThemeColorProvider), const Color(0xFF8E24AA));
    });

    testWidgets('a typed hex colour is normalised; an invalid one is refused and nothing is sent', (tester) async {
      final api = await pump(tester, deviceStore: 1);
      final field = find.byKey(const ValueKey('store-setting-primaryColor'));

      await tester.enterText(field, 'red');
      await tester.ensureVisible(find.byKey(const ValueKey('store-settings-save')));
      await tester.tap(find.byKey(const ValueKey('store-settings-save')));
      await tester.pumpAndSettle();
      expect(api.storePuts, isEmpty);
      expect(find.text('Enter a colour like #00897B (six hex digits).'), findsOneWidget);

      await tester.enterText(field, '3949ab');
      await tester.tap(find.byKey(const ValueKey('store-settings-save')));
      await tester.pumpAndSettle();
      expect(((api.storePuts.single['data'] as Map)['values'] as Map)['primaryColor'], '#3949AB');
    });

    testWidgets('a king sees the store picked in the switcher', (tester) async {
      final api = await pump(tester, switcherStore: 2, user: _user(['OWNER']), allStores: true);
      expect(find.text('This store: Store 2'), findsOneWidget);
      expect(api.gets, contains('/api/settings/store'));
      expect(tester.widget<TextField>(find.byKey(const ValueKey('store-setting-primaryColor'))).controller!.text, '#1E88E5');
    });

    testWidgets('emptying the colour puts it back to the default (cleared)', (tester) async {
      final api = await pump(tester, deviceStore: 1);
      await tester.enterText(find.byKey(const ValueKey('store-setting-primaryColor')), '');
      await tester.ensureVisible(find.byKey(const ValueKey('store-settings-save')));
      await tester.tap(find.byKey(const ValueKey('store-settings-save')));
      await tester.pumpAndSettle();
      expect((api.storePuts.single['data'] as Map)['clear'], ['primaryColor']);
    });
  });
}
