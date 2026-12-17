import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/models/auth_models.dart';
import 'package:frontend_flutter_mobile_app/core/providers/auth_provider.dart';
import 'package:frontend_flutter_mobile_app/core/providers/me_provider.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:frontend_flutter_mobile_app/core/services/approval_coordinator.dart';
import 'package:frontend_flutter_mobile_app/core/services/auth_service.dart';
import 'package:frontend_flutter_mobile_app/core/utils/api_error_text.dart';
import 'package:frontend_flutter_mobile_app/features/auth/screens/login_screen.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';

class _Server implements HttpClientAdapter {
  _Server(this.status, this.body);
  final int status;
  final Object body;
  int calls = 0;
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    calls++;
    return ResponseBody.fromString(jsonEncode(body), status, headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

ApiService _api(_Server s) => ApiService.forTesting(Dio(BaseOptions(baseUrl: 'http://pos.test'))..httpClientAdapter = s);

class _FakeAuth extends AuthService {
  _FakeAuth(this.user) : super(ApiService());
  User? user;
  User? saved;
  bool loggedOut = false;
  @override
  Future<String?> getToken() async => 'x.${base64Url.encode(utf8.encode('{"exp":99999999999}')).replaceAll('=', '')}.y';
  @override
  Future<User?> getCurrentUser() async => user;
  @override
  Future<void> saveUser(User u) async => saved = u;
  @override
  Future<void> logout() async => loggedOut = true;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final l10n = AppLocalizationsEn();

  group('401 SESSION_REVOKED -> log out and say why', () {
    test('the API tells the app first (revoked), then the usual unauthorized hook runs', () async {
      final order = <String>[];
      ApiService.onSessionRevoked = () => order.add('revoked');
      ApiService.onUnauthorized = () => order.add('unauthorized');
      addTearDown(() {
        ApiService.onSessionRevoked = null;
        ApiService.onUnauthorized = null;
      });
      final api = _api(_Server(401, {'message': 'Your session ended', 'code': 'SESSION_REVOKED'}));
      await expectLater(
        api.get<Map<String, dynamic>>('/api/pos/sales'),
        throwsA(isA<ApiException>().having((e) => e.isSessionRevoked, 'revoked', isTrue)),
      );
      expect(order, ['revoked', 'unauthorized']);
    });

    test('an ordinary 401 does not claim the session was revoked', () async {
      final order = <String>[];
      ApiService.onSessionRevoked = () => order.add('revoked');
      ApiService.onUnauthorized = () => order.add('unauthorized');
      addTearDown(() {
        ApiService.onSessionRevoked = null;
        ApiService.onUnauthorized = null;
      });
      final api = _api(_Server(401, {'message': 'Unauthorized'}));
      await expectLater(api.get<Map<String, dynamic>>('/api/pos/sales'), throwsA(isA<ApiException>()));
      expect(order, ['unauthorized']);
    });

    test('the unauthorized hook logs the user out (auth state becomes signed-out)', () async {
      final auth = _FakeAuth(const User(id: 1, email: 'c@k', fullName: 'C', roles: ['CASHIER'], permissions: ['POS_SALE']));
      final container = ProviderContainer(overrides: [authServiceProvider.overrideWithValue(auth)]);
      addTearDown(container.dispose);
      for (var i = 0; i < 50 && container.read(authProvider).isLoading; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(container.read(currentUserProvider), isNotNull);
      ApiService.onSessionRevoked = () => container.read(sessionEndedNoticeProvider.notifier).state = true;
      ApiService.onUnauthorized = () => container.read(authProvider.notifier).logout();
      addTearDown(() {
        ApiService.onSessionRevoked = null;
        ApiService.onUnauthorized = null;
      });
      await expectLater(
        _api(_Server(401, {'code': 'SESSION_REVOKED', 'message': 'Your session ended'})).get<Map<String, dynamic>>('/api/x'),
        throwsA(isA<ApiException>()),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(currentUserProvider), isNull);
      expect(auth.loggedOut, isTrue);
      expect(container.read(sessionEndedNoticeProvider), isTrue);
    });

    testWidgets('the login screen says "your session ended, please log in again"', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authServiceProvider.overrideWithValue(_FakeAuth(null)),
          sessionEndedNoticeProvider.overrideWith((ref) => true),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: LoginScreen(),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const ValueKey('session-ended-notice')), findsOneWidget);
      expect(find.text(l10n.sessionEndedNotice), findsOneWidget);
      tester.takeException(); // the banner image is a network image, unreachable in tests
    });
  });

  group('403 FORBIDDEN -> a clear permission message', () {
    test('the server\'s own explanation is kept', () async {
      final api = _api(_Server(403, {'message': 'Only an owner can edit the SYSTEM_ADMIN role', 'code': 'FORBIDDEN'}));
      try {
        await api.put<Map<String, dynamic>>('/api/roles/3/permissions', data: {});
        fail('should throw');
      } on ApiException catch (e) {
        expect(e.isForbidden, isTrue);
        expect(e.isApprovalRequired, isFalse);
        expect(e.message, 'Only an owner can edit the SYSTEM_ADMIN role');
      }
    });

    test('a bare 403 gets the plain sentence', () async {
      final api = _api(_Server(403, {'error': 'Forbidden'}));
      try {
        await api.get<Map<String, dynamic>>('/api/roles');
        fail('should throw');
      } on ApiException catch (e) {
        expect(e.isForbidden, isTrue);
        expect(e.message, 'You do not have permission to do this');
      }
    });

    test('the app is told to refresh its permissions', () async {
      var refreshed = 0;
      ApiService.onForbidden = () => refreshed++;
      addTearDown(() => ApiService.onForbidden = null);
      await expectLater(_api(_Server(403, {'code': 'FORBIDDEN', 'message': 'no'})).get<Map<String, dynamic>>('/x'), throwsA(isA<ApiException>()));
      expect(refreshed, 1);
      // an approval request is not a "you may not": no refresh
      await expectLater(
          _api(_Server(403, {'code': 'APPROVAL_REQUIRED', 'message': 'needs approval', 'actionType': 'VOID_SALE'})).get<Map<String, dynamic>>('/x'),
          throwsA(isA<ApiException>()));
      expect(refreshed, 1);
    });

    testWidgets('apiErrorText shows the permission sentence in the user\'s language', (tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(builder: (c) {
          ctx = c;
          return const SizedBox();
        }),
      ));
      expect(apiErrorText(ctx, ApiException('Access forbidden', statusCode: 403)), l10n.permissionDeniedMessage);
      expect(apiErrorText(ctx, ApiException('Only an owner can...', statusCode: 403, code: 'FORBIDDEN')), 'Only an owner can...');
      expect(apiErrorText(ctx, const ApprovalCancelled()), l10n.approvalCancelled);
      expect(apiErrorText(ctx, ApiException('Resource not found', statusCode: 404)), 'Resource not found');
    });
  });

  group('permissions follow the server (GET /api/auth/me)', () {
    test('refreshNow replaces the cached permissions and reads the limits from the server', () async {
      final auth = _FakeAuth(const User(id: 1, email: 'c@k', fullName: 'C', roles: ['CASHIER'], permissions: ['POS_SALE']));
      final server = _Server(200, {
        'id': 1,
        'email': 'c@k',
        'fullName': 'C',
        'roles': ['MANAGER'],
        'permissions': ['POS_SALE', 'VOID_SALE'],
        'effectivePermissions': ['POS_SALE', 'VOID_SALE'],
        'enforcementMode': 'AUDIT',
        'discountLimitPercent': 12.5,
        'cashEventLimit': 400000,
      });
      final container = ProviderContainer(overrides: [
        authServiceProvider.overrideWithValue(auth),
        apiServiceProvider.overrideWithValue(_api(server)),
      ]);
      addTearDown(container.dispose);
      for (var i = 0; i < 50 && container.read(authProvider).isLoading; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await container.read(permissionSyncProvider).refreshNow(force: true);
      final user = container.read(currentUserProvider)!;
      expect(user.permissions, ['POS_SALE', 'VOID_SALE']);
      expect(user.roles, ['MANAGER']);
      expect(auth.saved?.permissions, ['POS_SALE', 'VOID_SALE'], reason: 'the cached copy is updated too');
      final policy = container.read(storePolicyProvider);
      expect(policy.discountLimitPercent, 12.5);
      expect(policy.cashEventLimit, 400000);
      expect(policy.enforcementMode, 'AUDIT');
    });

    test('a failing refresh (offline, 500) leaves the permissions as they were', () async {
      final auth = _FakeAuth(const User(id: 1, email: 'c@k', fullName: 'C', roles: ['CASHIER'], permissions: ['POS_SALE']));
      final container = ProviderContainer(overrides: [
        authServiceProvider.overrideWithValue(auth),
        apiServiceProvider.overrideWithValue(_api(_Server(500, {'message': 'down'}))),
      ]);
      addTearDown(container.dispose);
      for (var i = 0; i < 50 && container.read(authProvider).isLoading; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await container.read(permissionSyncProvider).refreshNow(force: true);
      expect(container.read(currentUserProvider)!.permissions, ['POS_SALE']);
    });

    test('a /me answer for a different account is ignored', () async {
      final auth = _FakeAuth(const User(id: 1, email: 'c@k', fullName: 'C', roles: ['CASHIER'], permissions: ['POS_SALE']));
      final container = ProviderContainer(overrides: [
        authServiceProvider.overrideWithValue(auth),
        apiServiceProvider.overrideWithValue(_api(_Server(200, {'id': 99, 'email': 'o@k', 'fullName': 'O', 'roles': ['OWNER'], 'permissions': ['USERS_MANAGE']}))),
      ]);
      addTearDown(container.dispose);
      for (var i = 0; i < 50 && container.read(authProvider).isLoading; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await container.read(permissionSyncProvider).refreshNow(force: true);
      expect(container.read(currentUserProvider)!.id, 1);
      expect(container.read(currentUserProvider)!.permissions, ['POS_SALE']);
    });

    test('the periodic sync asks again after the interval', () async {
      final server = _Server(200, {'id': 1, 'email': 'c@k', 'fullName': 'C', 'roles': ['CASHIER'], 'permissions': ['POS_SALE']});
      final container = ProviderContainer(overrides: [
        authServiceProvider.overrideWithValue(_FakeAuth(const User(id: 1, email: 'c@k', fullName: 'C', roles: ['CASHIER'], permissions: ['POS_SALE']))),
        apiServiceProvider.overrideWithValue(_api(server)),
      ]);
      addTearDown(container.dispose);
      final sync = container.read(Provider((ref) => PermissionSync(ref, interval: const Duration(milliseconds: 50), minGap: Duration.zero)));
      sync.start();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      sync.stop();
      expect(server.calls, greaterThanOrEqualTo(2), reason: 'once at start, then on the timer');
    });
  });
}
