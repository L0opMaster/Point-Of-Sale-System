import 'dart:typed_data';

import 'package:admin_panel_flutter_web/core/api/local_api_cache.dart';
import 'package:admin_panel_flutter_web/core/auth/auth_service.dart';
import 'package:admin_panel_flutter_web/core/auth/session_provider.dart';
import 'package:admin_panel_flutter_web/core/auth/session_store.dart';
import 'package:admin_panel_flutter_web/main.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_backend.dart';

class _OfflineErrorBackend extends FakeBackend {
  _OfflineErrorBackend(super.routes);

  bool failWithConnectionError = false;

  @override
  Future<ResponseBody> fetch(
    final RequestOptions options,
    final Stream<Uint8List>? requestStream,
    final Future<void>? cancelFuture,
  ) {
    if (failWithConnectionError && options.method == 'GET') {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        message: 'offline',
      );
    }
    return super.fetch(options, requestStream, cancelFuture);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('Admin Web LocalApiCache', () {
    test('always reflects server updates online, serves persisted fallback offline, and invalidates on mutations', () async {
      final Map<String, Object> routes = <String, Object>{
        '/api/auth/login': <String, Object>{
          'token': validToken,
          'user': userJson()..remove('allStoresAccess'),
        },
        '/api/auth/me': userJson(),
        'GET /api/stores': <Map<String, Object>>[
          <String, Object>{'id': 1, 'name': 'Central'},
        ],
        'POST /api/stores': <String, Object>{'id': 2, 'name': 'Riverside'},
        'GET /api/users/me/stores': <Map<String, Object>>[
          <String, Object>{'id': 1, 'name': 'Central'},
        ],
      };
      final _OfflineErrorBackend backend = _OfflineErrorBackend(routes);
      final AuthService auth = AuthService(
        dio: Dio()..httpClientAdapter = backend,
        store: MemorySessionStore(),
        cache: LocalApiCache(persistToPrefs: true),
      );
      await auth.login('owner@k', 'pw');

      final Response<dynamic> r1 = await auth.client.get<dynamic>('/api/stores');
      expect((r1.data as List<dynamic>).single['name'], 'Central');

      // When server data changes externally, next online GET reflects it immediately and updates local cache.
      routes['GET /api/stores'] = <Map<String, Object>>[
        <String, Object>{'id': 1, 'name': 'Central Updated'},
      ];
      final Response<dynamic> r2 = await auth.client.get<dynamic>('/api/stores');
      expect((r2.data as List<dynamic>).single['name'], 'Central Updated');
      expect(r2.headers.value('x-local-cache'), isNull);

      // Simulated fresh reload while offline: serves persisted local cache seamlessly.
      backend.failWithConnectionError = true;
      final AuthService reloadedOffline = AuthService(
        dio: Dio()..httpClientAdapter = backend,
        store: MemorySessionStore(SavedSession(validToken, userJson())),
        cache: LocalApiCache(persistToPrefs: true),
      );
      await reloadedOffline.restore();
      final Response<dynamic> offlineFallback = await reloadedOffline.client.get<dynamic>('/api/stores');
      expect(offlineFallback.headers.value('x-local-cache'), 'STALE');
      expect((offlineFallback.data as List<dynamic>).single['name'], 'Central Updated');

      // Back online: mutating /api/stores invalidates /api/stores and dependent /api/users/me/stores.
      backend.failWithConnectionError = false;
      await reloadedOffline.client.get<dynamic>('/api/users/me/stores');
      await reloadedOffline.client.post<dynamic>('/api/stores', data: <String, Object>{'name': 'Riverside'});
      backend.failWithConnectionError = true;
      await expectLater(
        () => reloadedOffline.client.get<dynamic>('/api/stores'),
        throwsA(isA<DioException>()),
        reason: 'stale cache was evicted by POST /api/stores so deleted/outdated store list is not served',
      );
      await expectLater(
        () => reloadedOffline.client.get<dynamic>('/api/users/me/stores'),
        throwsA(isA<DioException>()),
      );

      // Re-warm cache and verify logout clears persisted entries.
      backend.failWithConnectionError = false;
      await reloadedOffline.client.get<dynamic>('/api/stores');
      await reloadedOffline.logout();
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys().where((k) => k.startsWith('admin_api_cache_v1:')), isEmpty);
    });

    test('serves stale cached GET response when network is temporarily unavailable', () async {
      DateTime clock = DateTime.utc(2026, 12, 21, 10, 0, 0);
      final LocalApiCache cache = LocalApiCache(now: () => clock);
      final _OfflineErrorBackend backend = _OfflineErrorBackend(<String, Object>{
        '/api/auth/login': <String, Object>{
          'token': validToken,
          'user': userJson()..remove('allStoresAccess'),
        },
        '/api/auth/me': userJson(),
        'GET /api/categories': <Map<String, Object>>[
          <String, Object>{'id': 10, 'nameEn': 'Coffee'},
        ],
      });
      final AuthService auth = AuthService(
        dio: Dio()..httpClientAdapter = backend,
        store: MemorySessionStore(),
        cache: cache,
      );
      await auth.login('owner@k', 'pw');

      await auth.client.get<dynamic>('/api/categories');
      clock = clock.add(const Duration(minutes: 10)); // expired past 180s TTL
      backend.failWithConnectionError = true;

      final Response<dynamic> stale = await auth.client.get<dynamic>('/api/categories');
      expect(stale.headers.value('x-local-cache'), 'STALE');
      expect((stale.data as List<dynamic>).single['nameEn'], 'Coffee');
    });
  });

  group('Admin Web Logo', () {
    testWidgets('shows KAKNNEA app_icon asset on login screen and sidebar header', (final WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final FakeBackend backend = FakeBackend(backendRoutes());
      final AuthService loggedOut = AuthService(dio: Dio()..httpClientAdapter = backend, store: MemorySessionStore());
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[authServiceProvider.overrideWithValue(loggedOut)],
          child: const AdminPanelApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('admin-login-logo')), findsOneWidget);
      final Image loginImg = tester.widget<Image>(find.descendant(
        of: find.byKey(const ValueKey('admin-login-logo')),
        matching: find.byType(Image),
      ));
      expect((loginImg.image as AssetImage).assetName, 'assets/icons/app_icon.png');

      // Signed-in shell shows brand mark in sidebar header.
      final AuthService loggedIn = AuthService(
        dio: Dio()..httpClientAdapter = backend,
        store: MemorySessionStore(SavedSession(validToken, userJson())),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[authServiceProvider.overrideWithValue(loggedIn)],
          child: const AdminPanelApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('side-menu-logo')), findsOneWidget);
      expect(find.text('KAKNNEA Admin'), findsOneWidget);
    });
  });
}
