// Phase J: device enrollment secrets on the POS - the code exchange, the secret in secure storage, the secret sent at every sign-in, the
// Register & POS Device card, and the login screen asking for a system administrator's code when the server will not take the terminal id alone.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/auth_service.dart';
import 'package:frontend_flutter_pos/core/services/device_enrollment_service.dart';
import 'package:frontend_flutter_pos/core/services/device_secret_store.dart';
import 'package:frontend_flutter_pos/core/services/terminal_id_service.dart';
import 'package:frontend_flutter_pos/features/auth/screens/login_screen.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/device_security_card.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:pos_core_commons/pos_core_commons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_l10n_helper.dart';

final _l10n = AppLocalizationsEn();

/// Records every POST (path, body, headers) and answers from [answers] (a Map is returned, an Object is thrown).
class _Api extends ApiService {
  _Api(this.answers);

  final Map<String, List<Object>> answers;
  final List<(String, Object?, Map<String, dynamic>?)> posts = [];

  @override
  Future<T> post<T>(
    final String path, {
    final Object? data,
    final Map<String, dynamic>? queryParameters,
    final T Function(Object? data)? fromJson,
    final Map<String, dynamic>? headers,
  }) async {
    posts.add((path, data, headers));
    final queue = answers[path]!;
    final next = queue.length > 1 ? queue.removeAt(0) : queue.single;
    if (next is! Map) throw next;
    return Map<String, dynamic>.from(next) as T;
  }
}

const _loginOk = {
  'token': 'x.eyJleHAiOjk5OTk5OTk5OTk5fQ.y',
  'user': {'id': 1, 'email': 'c@k', 'fullName': 'C', 'roles': ['CASHIER'], 'permissions': ['POS_REGISTER_VIEW']},
};

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'terminal_id': 'POS-this-one'});
    TerminalIdService.resetMemoryForTesting();
  });

  group('the device secret at sign-in', () {
    test('an enrolled POS sends its secret in X-Device-Secret', () async {
      final api = _Api({'/api/auth/login': [_loginOk]});
      await AuthService(api, MemoryDeviceSecretStore('s3cret')).login('c@k', 'pw');
      final (path, body, headers) = api.posts.single;
      expect(path, '/api/auth/login');
      expect((body! as Map)['terminalId'], 'POS-this-one');
      expect(headers, {'X-Device-Secret': 's3cret'});
      expect(DeviceSecretHeader.name, 'X-Device-Secret');
    });

    test('a POS that was never enrolled sends no secret header (it never invents one)', () async {
      final api = _Api({'/api/auth/login': [_loginOk]});
      await AuthService(api, MemoryDeviceSecretStore()).login('c@k', 'pw');
      expect(api.posts.single.$3, isNull);
    });

    test('without platform secure storage (a test run) the store reads nothing instead of failing', () async {
      expect(await SecureDeviceSecretStore().read(), isNull);
    });
  });

  group('DeviceEnrollmentService', () {
    test('exchanges a code for this device\'s secret and keeps it', () async {
      final api = _Api({'/api/auth/device-enrollment': [{'terminalId': 'POS-this-one', 'deviceSecret': 'fresh-secret'}]});
      final secrets = MemoryDeviceSecretStore('old-secret');
      final service = DeviceEnrollmentService(api, secrets);
      await service.enrollThisDevice(' abcde-fghjk ');
      expect(api.posts.single.$1, '/api/auth/device-enrollment');
      expect(api.posts.single.$2, {'terminalId': 'POS-this-one', 'code': 'abcde-fghjk'});
      expect(secrets.secret, 'fresh-secret', reason: 'a new enrollment replaces the old secret');
      expect(await service.isEnrolled(), isTrue);
    });

    test('a refused code changes nothing', () async {
      final api = _Api({'/api/auth/device-enrollment': [ApiException('bad', statusCode: 400, code: 'ENROLLMENT_CODE_INVALID')]});
      final secrets = MemoryDeviceSecretStore();
      await expectLater(DeviceEnrollmentService(api, secrets).enrollThisDevice('NOPE'), throwsA(isA<ApiException>()));
      expect(secrets.secret, isNull);
    });

    test('a manager on this POS enrolls it in one go: a new code, exchanged at once', () async {
      final api = _Api({
        '/api/devices/enrollment-codes': [{'code': 'ABCDEFGHJK', 'expiresInSeconds': 900}],
        '/api/auth/device-enrollment': [{'terminalId': 'POS-this-one', 'deviceSecret': 'mine'}],
      });
      final secrets = MemoryDeviceSecretStore();
      await DeviceEnrollmentService(api, secrets).secureThisDevice();
      expect(api.posts.map((p) => p.$1), ['/api/devices/enrollment-codes', '/api/auth/device-enrollment']);
      expect((api.posts.last.$2! as Map)['code'], 'ABCDEFGHJK');
      expect(secrets.secret, 'mine');
    });

    test('a code reads out in two groups of five', () {
      expect(const EnrollmentCode('ABCDEFGHJK', Duration(minutes: 15)).display, 'ABCDE-FGHJK');
    });
  });

  group('Register & POS Device: the device security card', () {
    Future<_Api> pump(WidgetTester tester, List<String> permissions, {String? secret}) async {
      final api = _Api({'/api/devices/enrollment-codes': [{'code': 'ABCDEFGHJK', 'expiresInSeconds': 900}]});
      await tester.pumpWidget(ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(User(id: 1, email: 'm@k', fullName: 'M', roles: const ['X'], permissions: permissions)),
          deviceSecretStoreProvider.overrideWithValue(MemoryDeviceSecretStore(secret)),
          deviceEnrollmentServiceProvider.overrideWith((ref) => DeviceEnrollmentService(api, ref.watch(deviceSecretStoreProvider))),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: Scaffold(body: SingleChildScrollView(child: DeviceSecurityCard())),
        ),
      ));
      await tester.pumpAndSettle();
      return api;
    }

    testWidgets('a cashier on an unenrolled POS is told to ask a system administrator, with no enroll buttons', (tester) async {
      await pump(tester, const ['POS_REGISTER_VIEW']);
      expect(find.byKey(const ValueKey('device-security-not-enrolled')), findsOneWidget);
      expect(find.text(_l10n.deviceSecurityAskManager), findsOneWidget);
      expect(find.byKey(const ValueKey('device-security-enroll-this')), findsNothing);
    });

    testWidgets('an enrolled POS says so', (tester) async {
      await pump(tester, const ['POS_REGISTER_VIEW'], secret: 'x');
      expect(find.byKey(const ValueKey('device-security-enrolled')), findsOneWidget);
    });

    testWidgets('a manager gets a one-time code to type on another device', (tester) async {
      final api = await pump(tester, const ['SHIFTS_REGISTERS_BIND_DEVICE']);
      await tester.tap(find.byKey(const ValueKey('device-security-code-for-other')));
      await tester.pumpAndSettle();
      expect(api.posts.single.$1, '/api/devices/enrollment-codes');
      expect(find.byKey(const ValueKey('enrollment-code-dialog')), findsOneWidget);
      expect(find.text('ABCDE-FGHJK'), findsOneWidget);
      expect(find.text(_l10n.deviceSecurityCodeBody(15)), findsOneWidget);
    });
  });

  group('the login screen enrolls a device the server will not take on its terminal id alone', () {
    Future<_Api> pumpLogin(WidgetTester tester, String refusal, MemoryDeviceSecretStore secrets) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _Api({
        '/api/auth/login': [ApiException('refused', statusCode: 400, code: refusal), _loginOk],
        '/api/auth/device-enrollment': [{'terminalId': 'POS-this-one', 'deviceSecret': 'granted'}],
      });
      await tester.pumpWidget(ProviderScope(
        overrides: [
          deviceSecretStoreProvider.overrideWithValue(secrets),
          authServiceProvider.overrideWith((ref) => AuthService(api, ref.watch(deviceSecretStoreProvider))),
          deviceEnrollmentServiceProvider.overrideWith((ref) => DeviceEnrollmentService(api, ref.watch(deviceSecretStoreProvider))),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          initialRoute: '/login',
          routes: {'/login': (_) => const LoginScreen()},
          onGenerateRoute: (s) => MaterialPageRoute<void>(settings: s, builder: (_) => const Scaffold(body: Text('LANDED'))),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.enterText(find.byType(TextFormField).at(0), 'c@k.local');
      await tester.enterText(find.byType(TextFormField).at(1), 'passw0rd');
      await tester.tap(find.text(_l10n.authLogin.toUpperCase()));
      await tester.pumpAndSettle();
      tester.takeException(); // the banner image is a network image, unreachable in tests
      return api;
    }

    for (final (refusal, explanation) in [
      ('DEVICE_SECRET_INVALID', _l10n.enrollPromptSecretInvalid),
      ('DEVICE_NOT_ENROLLED', _l10n.enrollPromptNotEnrolled),
    ]) {
      testWidgets('$refusal: asks for a code, enrolls, and signs in again with the new secret', (tester) async {
        final secrets = MemoryDeviceSecretStore();
        final api = await pumpLogin(tester, refusal, secrets);
        expect(find.byKey(const ValueKey('enrollment-dialog')), findsOneWidget);
        expect(find.text(explanation), findsOneWidget);

        await tester.enterText(find.byKey(const ValueKey('enrollment-code-field')), 'ABCDE-FGHJK');
        await tester.tap(find.byKey(const ValueKey('enrollment-submit')));
        await tester.pumpAndSettle();
        tester.takeException();

        expect(secrets.secret, 'granted');
        expect(api.posts.map((p) => p.$1), ['/api/auth/login', '/api/auth/device-enrollment', '/api/auth/login']);
        expect(api.posts.last.$3, {'X-Device-Secret': 'granted'}, reason: 'the retry proves the device');
        expect(find.text('LANDED'), findsOneWidget);
      });
    }

    testWidgets('cancelling the code leaves the device as it was and the user on the login screen', (tester) async {
      final secrets = MemoryDeviceSecretStore();
      final api = await pumpLogin(tester, 'DEVICE_SECRET_INVALID', secrets);
      await tester.tap(find.text(_l10n.commonCancel));
      await tester.pumpAndSettle();
      tester.takeException();
      expect(secrets.secret, isNull);
      expect(api.posts.map((p) => p.$1), ['/api/auth/login']);
      expect(find.byType(LoginScreen), findsOneWidget);
    });
  });
}
