// Phase J on the Kitchen app: device enrollment secrets - the code exchange, the secret in secure storage, the secret sent at every
// sign-in, and the login screen asking for a system administrator's code when the server will not take the terminal id alone.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_displayscreen_kitchen/core/providers/auth_provider.dart';
import 'package:frontend_flutter_displayscreen_kitchen/core/services/api_service.dart';
import 'package:frontend_flutter_displayscreen_kitchen/core/services/auth_service.dart';
import 'package:frontend_flutter_displayscreen_kitchen/core/services/device_enrollment_service.dart';
import 'package:frontend_flutter_displayscreen_kitchen/core/services/device_secret_store.dart';
import 'package:frontend_flutter_displayscreen_kitchen/core/services/terminal_id_service.dart';
import 'package:frontend_flutter_displayscreen_kitchen/features/auth/screens/login_screen.dart';
import 'package:frontend_flutter_displayscreen_kitchen/l10n/generated/app_localizations.dart';
import 'package:frontend_flutter_displayscreen_kitchen/l10n/generated/app_localizations_en.dart';
import 'package:pos_core_commons/pos_core_commons.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  'user': {'id': 1, 'email': 'c@k', 'fullName': 'C', 'roles': ['KITCHEN'], 'permissions': <String>[]},
};

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'terminal_id': 'KITCHEN-this-one'});
    TerminalIdService.resetMemoryForTesting();
  });

  group('the device secret at sign-in', () {
    test('an enrolled device sends its secret in X-Device-Secret', () async {
      final api = _Api({'/api/auth/login': [_loginOk]});
      await AuthService(api, MemoryDeviceSecretStore('s3cret')).login('c@k', 'pw');
      final (path, body, headers) = api.posts.single;
      expect(path, '/api/auth/login');
      expect((body! as Map)['terminalId'], 'KITCHEN-this-one');
      expect(headers, {DeviceSecretHeader.name: 's3cret'});
      expect(DeviceSecretHeader.name, 'X-Device-Secret');
    });

    test('a device that was never enrolled sends no secret header (it never invents one)', () async {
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
      final api = _Api({'/api/auth/device-enrollment': [{'terminalId': 'KITCHEN-this-one', 'deviceSecret': 'fresh-secret'}]});
      final secrets = MemoryDeviceSecretStore('old-secret');
      final service = DeviceEnrollmentService(api, secrets);
      await service.enrollThisDevice(' abcde-fghjk ');
      expect(api.posts.single.$1, '/api/auth/device-enrollment');
      expect(api.posts.single.$2, {'terminalId': 'KITCHEN-this-one', 'code': 'abcde-fghjk'});
      expect(secrets.secret, 'fresh-secret', reason: 'a new enrollment replaces the old secret');
      expect(await service.isEnrolled(), isTrue);
    });

    test('a refused code changes nothing', () async {
      final api = _Api({'/api/auth/device-enrollment': [ApiException('bad', statusCode: 400, code: 'ENROLLMENT_CODE_INVALID')]});
      final secrets = MemoryDeviceSecretStore();
      await expectLater(DeviceEnrollmentService(api, secrets).enrollThisDevice('NOPE'), throwsA(isA<ApiException>()));
      expect(secrets.secret, isNull);
    });

    test('an answer without a secret is an error, not an enrollment', () async {
      final api = _Api({'/api/auth/device-enrollment': [{'terminalId': 'KITCHEN-this-one'}]});
      final secrets = MemoryDeviceSecretStore();
      await expectLater(DeviceEnrollmentService(api, secrets).enrollThisDevice('ABCDEFGHJK'), throwsA(isA<ApiException>()));
      expect(secrets.secret, isNull);
    });
  });

  group('the login screen enrolls a device the server will not take on its terminal id alone', () {
    Future<_Api> pumpLogin(
      WidgetTester tester,
      String refusal,
      MemoryDeviceSecretStore secrets, {
      List<Object>? enrollmentAnswers,
    }) async {
      final api = _Api({
        '/api/auth/login': [ApiException('refused', statusCode: 400, code: refusal), _loginOk],
        '/api/auth/device-enrollment': enrollmentAnswers ?? [{'terminalId': 'KITCHEN-this-one', 'deviceSecret': 'granted'}],
      });
      await tester.pumpWidget(ProviderScope(
        overrides: [
          deviceSecretStoreProvider.overrideWithValue(secrets),
          authServiceProvider.overrideWith((ref) => AuthService(api, ref.watch(deviceSecretStoreProvider))),
          deviceEnrollmentServiceProvider.overrideWith((ref) => DeviceEnrollmentService(api, ref.watch(deviceSecretStoreProvider))),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: LoginScreen(),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.enterText(find.byType(TextFormField).at(0), 'c@k.local');
      await tester.enterText(find.byType(TextFormField).at(1), 'passw0rd');
      await tester.tap(find.text(_l10n.loginButton.toUpperCase()));
      await tester.pumpAndSettle();
      return api;
    }

    AsyncValue<Object?> authState(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(LoginScreen))).read(authProvider);

    for (final (refusal, explanation) in [
      ('DEVICE_SECRET_INVALID', _l10n.enrollPromptSecretInvalid),
      ('DEVICE_NOT_ENROLLED', _l10n.enrollPromptNotEnrolled),
    ]) {
      testWidgets('$refusal: asks for a code, enrolls, and signs in again with the new secret', (tester) async {
        final secrets = MemoryDeviceSecretStore();
        final api = await pumpLogin(tester, refusal, secrets);
        expect(find.byKey(const ValueKey('enrollment-dialog')), findsOneWidget);
        expect(find.text(explanation), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing, reason: 'an enrollment prompt is not a failed sign-in');

        await tester.enterText(find.byKey(const ValueKey('enrollment-code-field')), 'ABCDE-FGHJK');
        await tester.tap(find.byKey(const ValueKey('enrollment-submit')));
        await tester.pumpAndSettle();

        expect(secrets.secret, 'granted');
        expect(api.posts.map((p) => p.$1), ['/api/auth/login', '/api/auth/device-enrollment', '/api/auth/login']);
        expect(api.posts.last.$3, {DeviceSecretHeader.name: 'granted'}, reason: 'the retry proves the device');
        expect(find.byKey(const ValueKey('enrollment-dialog')), findsNothing);
        expect(authState(tester).hasValue && authState(tester).value != null, isTrue, reason: 'signed in');
      });
    }

    testWidgets('a wrong code keeps the dialog open with the reason, and enrolls nothing', (tester) async {
      final secrets = MemoryDeviceSecretStore();
      final api = await pumpLogin(tester, 'DEVICE_NOT_ENROLLED', secrets,
          enrollmentAnswers: [ApiException('bad', statusCode: 400, code: 'ENROLLMENT_CODE_INVALID')]);
      await tester.enterText(find.byKey(const ValueKey('enrollment-code-field')), 'WRONG-CODE0');
      await tester.tap(find.byKey(const ValueKey('enrollment-submit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('enrollment-dialog')), findsOneWidget);
      expect(find.text(_l10n.enrollCodeInvalid), findsOneWidget);
      expect(secrets.secret, isNull);
      expect(api.posts.map((p) => p.$1), ['/api/auth/login', '/api/auth/device-enrollment']);
    });

    testWidgets('cancelling the code leaves the device as it was and the user on the login screen', (tester) async {
      final secrets = MemoryDeviceSecretStore();
      final api = await pumpLogin(tester, 'DEVICE_SECRET_INVALID', secrets);
      await tester.tap(find.text(_l10n.commonCancel));
      await tester.pumpAndSettle();
      expect(secrets.secret, isNull);
      expect(api.posts.map((p) => p.$1), ['/api/auth/login']);
      expect(find.byKey(const ValueKey('enrollment-dialog')), findsNothing);
      expect(find.byType(LoginScreen), findsOneWidget);
    });
  });
}
