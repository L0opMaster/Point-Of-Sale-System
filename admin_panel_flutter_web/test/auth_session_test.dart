// The admin panel signs in as the web client (no device), and its session survives a page reload: the token and the user are saved,
// read back when the panel starts, forgotten when expired, and dropped when the server answers 401.
import 'package:admin_panel_flutter_web/core/api/web_client_interceptor.dart';
import 'package:admin_panel_flutter_web/core/auth/auth_service.dart';
import 'package:admin_panel_flutter_web/core/auth/session_provider.dart';
import 'package:admin_panel_flutter_web/core/auth/session_store.dart';
import 'package:admin_panel_flutter_web/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_backend.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the web client identity', () {
    test('a login declares the web client by header and by payload, and sends no terminal id', () async {
      final backend = FakeBackend(backendRoutes());
      final user = await authWith(backend).login(' owner@k ', 'pw');

      final login = backend.to('/api/auth/login').single;
      expect(login.headers[WebClientIdentity.header], 'web');
      expect(WebClientIdentity.header, 'X-Client');
      expect(login.data, {'email': 'owner@k', 'password': 'pw', 'clientType': 'web'});
      expect(user.displayName, 'Owner');
      expect(user.allStoresAccess, isTrue, reason: 'the store scope comes from /me, the login answer has none');
      expect(user.can('USERS_VIEW'), isTrue);
    });

    test('after sign-in every call carries the web client header and the bearer token', () async {
      final backend = FakeBackend(backendRoutes());
      final auth = authWith(backend);
      await auth.login('owner@k', 'pw');
      await auth.client.get<dynamic>('/api/settings/general');
      expect(backend.requests.last.headers['Authorization'], 'Bearer $validToken');
      expect(backend.requests.last.headers[WebClientIdentity.header], 'web');
    });

    test('a refused sign-in surfaces the server\'s message and code, and saves nothing', () async {
      final store = MemorySessionStore();
      final backend = FakeBackend({
        '/api/auth/login': const FakeReply(400, {'code': 'TERMINAL_ID_REQUIRED', 'message': 'This app must identify its device'}),
      });
      await expectLater(
        authWith(backend, store).login('owner@k', 'pw'),
        throwsA(isA<AuthException>()
            .having((e) => e.code, 'code', 'TERMINAL_ID_REQUIRED')
            .having((e) => e.statusCode, 'statusCode', 400)
            .having((e) => e.message, 'message', 'This app must identify its device')),
      );
      expect(store.session, isNull);
    });
  });

  group('the session survives a page reload', () {
    test('a sign-in is saved, and a fresh start (F5) restores it', () async {
      final store = MemorySessionStore();
      await authWith(FakeBackend(backendRoutes()), store).login('owner@k', 'pw');
      expect(store.session?.token, validToken);
      expect(store.session?.user['allStoresAccess'], isTrue);

      final backend = FakeBackend(backendRoutes());
      final reloaded = authWith(backend, store);
      final user = await reloaded.restore();
      expect(user?.email, 'owner@k');
      expect(reloaded.currentUser?.allStoresAccess, isTrue);
      await reloaded.client.get<dynamic>('/api/settings/general');
      expect(backend.requests.single.headers['Authorization'], 'Bearer $validToken', reason: 'no new sign-in needed');
    });

    test('an expired saved token is forgotten, not used', () async {
      final store = MemorySessionStore(SavedSession(expiredToken, userJson()));
      expect(await authWith(FakeBackend({}), store).restore(), isNull);
      expect(store.session, isNull);
    });

    test('the browser storage round-trips the session (shared_preferences / localStorage)', () async {
      final store = SharedPrefsSessionStore();
      await store.write(SavedSession(validToken, userJson()));
      final read = await SharedPrefsSessionStore().read();
      expect(read?.token, validToken);
      expect(read?.user['email'], 'owner@k');
      await store.clear();
      expect(await store.read(), isNull);
    });

    test('a 401 on a signed-in request signs out; a wrong password at login does not count as one', () async {
      final backend = FakeBackend({...backendRoutes(), '/api/settings/general': const FakeReply(401, {'code': 'SESSION_REVOKED'})});
      final auth = authWith(backend);
      var unauthorized = 0;
      auth.onUnauthorized = () => unauthorized++;
      await auth.login('owner@k', 'pw');
      await expectLater(auth.client.get<dynamic>('/api/settings/general'), throwsA(anything));
      expect(unauthorized, 1);

      final wrongPassword = authWith(FakeBackend({'/api/auth/login': const FakeReply(401, {'message': 'Bad credentials'})}));
      wrongPassword.onUnauthorized = () => unauthorized++;
      await expectLater(wrongPassword.login('owner@k', 'nope'), throwsA(isA<AuthException>()));
      expect(unauthorized, 1);
    });
  });

  group('AuthGate', () {
    Future<(FakeBackend, MemorySessionStore)> pumpApp(WidgetTester tester, {SavedSession? saved, Map<String, Object>? routes}) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final backend = FakeBackend(routes ?? backendRoutes());
      final store = MemorySessionStore(saved);
      await tester.pumpWidget(ProviderScope(
        overrides: [authServiceProvider.overrideWithValue(authWith(backend, store))],
        child: const AdminPanelApp(),
      ));
      await tester.pumpAndSettle();
      return (backend, store);
    }

    testWidgets('a saved session opens the dashboard shell after a reload, without the sign-in page', (tester) async {
      final (backend, _) = await pumpApp(tester, saved: SavedSession(validToken, userJson()));
      expect(find.byKey(const ValueKey('login-submit')), findsNothing);
      expect(find.byKey(const ValueKey('side-menu')), findsOneWidget);
      expect(backend.to('/api/auth/me'), isNotEmpty, reason: 'permissions are refreshed behind the restored session');
      expect(backend.to('/api/auth/login'), isEmpty);
    });

    testWidgets('a revoked session (401 on /me) lands on the sign-in page and is forgotten', (tester) async {
      final (_, store) = await pumpApp(
        tester,
        saved: SavedSession(validToken, userJson()),
        routes: {...backendRoutes(), '/api/auth/me': const FakeReply(401, {'code': 'SESSION_REVOKED'})},
      );
      expect(find.byKey(const ValueKey('login-submit')), findsOneWidget);
      expect(store.session, isNull);
    });

    testWidgets('signing in opens the shell and saves the session; signing out clears it', (tester) async {
      final (_, store) = await pumpApp(tester);
      await tester.tap(find.byKey(const ValueKey('login-submit')));
      await tester.pump();
      expect(find.text('Required'), findsNWidgets(2));

      await tester.enterText(find.byKey(const ValueKey('login-email')), 'owner@k');
      await tester.enterText(find.byKey(const ValueKey('login-password')), 'pw');
      await tester.tap(find.byKey(const ValueKey('login-submit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('side-menu')), findsOneWidget);
      expect(store.session?.token, validToken);

      await tester.tap(find.byKey(const ValueKey('user-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('sign-out')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('login-submit')), findsOneWidget);
      expect(store.session, isNull);
    });
  });
}
