import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/app_config.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/models/device_register_context.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/device_register_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/auth_service.dart';
import 'package:frontend_flutter_pos/core/services/device_headers.dart';
import 'package:frontend_flutter_pos/core/services/device_register_service.dart';
import 'package:frontend_flutter_pos/core/services/terminal_id_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Phase 2B-1: the POS has a stable device identity, sends it at login, learns which register the
/// backend bound it to, and echoes that (never invents it) on shift / payment requests.

const _boundJson = {
  'terminalId': 'POS-1',
  'knownDevice': true,
  'bound': true,
  'device': {
    'deviceId': 10,
    'terminalId': 'POS-1',
    'register': {
      'id': 3,
      'code': 'POS-01',
      'name': 'Front Counter',
      'storeId': 1,
      'storeName': 'Main',
      'active': true,
    },
  },
};

const _unboundJson = {
  'terminalId': 'POS-1',
  'knownDevice': true,
  'bound': false,
  'device': {'deviceId': 10, 'terminalId': 'POS-1'},
};

const _unknownJson = {'terminalId': 'POS-9', 'knownDevice': false, 'bound': false};

class _FakeAuthApi extends ApiService {
  final List<Map<String, dynamic>> loginBodies = [];

  @override
  Future<T> post<T>(
    final String path, {
    final Object? data,
    final Map<String, dynamic>? queryParameters,
    final T Function(Object? data)? fromJson,
    final Map<String, dynamic>? headers,
  }) async {
    loginBodies.add(Map<String, dynamic>.from(data! as Map));
    return <String, dynamic>{
      'token': 'jwt-token',
      'user': {
        'id': 1,
        'email': 'cashier@kaknnea.local',
        'fullName': 'Cashier',
        'roles': ['CASHIER'],
      },
    } as T;
  }
}

class _FakeDeviceService extends DeviceRegisterService {
  _FakeDeviceService(this.responses) : super(ApiService());
  final List<Object> responses; // Map = ok, Exception = failure
  int calls = 0;

  @override
  Future<DeviceRegisterContext> fetchCurrent() async {
    final r = responses[calls < responses.length ? calls : responses.length - 1];
    calls++;
    if (r is Exception) throw r;
    return DeviceRegisterContext.fromJson(r as Map<String, dynamic>);
  }
}

/// Records every request the real interceptors let through, answering 200 `{}`.
class _CapturingAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    return ResponseBody.fromString('{}', 200, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TerminalIdService.resetMemoryForTesting();
    ApiService.boundRegisterId = null;
  });

  group('terminal id', () {
    test('is created on first launch and is the same after a restart', () async {
      final first = await TerminalIdService.getOrCreate();
      expect(first, startsWith('POS-'));

      TerminalIdService.resetMemoryForTesting(); // a new app launch: only SharedPreferences remains
      final afterRestart = await TerminalIdService.getOrCreate();

      expect(afterRestart, first);
      expect((await SharedPreferences.getInstance()).getString(AppConfig.terminalIdKey), first);
    });

    test('concurrent first callers get one id, not two', () async {
      final ids = await Future.wait([for (var i = 0; i < 5; i++) TerminalIdService.getOrCreate()]);
      expect(ids.toSet().length, 1);
    });

    test('an existing installation id is reused as-is', () async {
      SharedPreferences.setMockInitialValues({AppConfig.terminalIdKey: 'POS-existing'});
      expect(await TerminalIdService.getOrCreate(), 'POS-existing');
    });

    test('logout clears the session but keeps the terminal id', () async {
      final api = _FakeAuthApi();
      final auth = AuthService(api);
      final id = await TerminalIdService.getOrCreate();
      await auth.login('cashier@kaknnea.local', 'pw');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppConfig.authTokenKey), 'jwt-token');

      await auth.logout();

      expect(prefs.getString(AppConfig.authTokenKey), isNull);
      expect(prefs.getString(AppConfig.userKey), isNull);
      expect(prefs.getString(AppConfig.terminalIdKey), id);
    });
  });

  group('login', () {
    test('always sends the persisted terminal id, the same one every time', () async {
      final api = _FakeAuthApi();
      final auth = AuthService(api);

      await auth.login('cashier@kaknnea.local', 'pw');
      await auth.logout();
      TerminalIdService.resetMemoryForTesting();
      await auth.login('cashier@kaknnea.local', 'pw');

      final ids = api.loginBodies.map((b) => b['terminalId']).toList();
      expect(ids.first, startsWith('POS-'));
      expect(ids[1], ids[0]);
      expect(ids[0], await TerminalIdService.getOrCreate());
    });

    test('an explicit terminal id (kept for tooling) is honoured', () async {
      final api = _FakeAuthApi();
      await AuthService(api).login('a@b.c', 'pw', terminalId: 'POS-manual');
      expect(api.loginBodies.single['terminalId'], 'POS-manual');
    });

    test('a 401 session expiry (the app has no refresh token) keeps the terminal id', () async {
      final id = await TerminalIdService.getOrCreate();
      // what ApiService does on 401, then the app's logout
      await AuthService(_FakeAuthApi()).logout();
      expect(await TerminalIdService.getOrCreate(), id);
    });
  });

  group('device context from /api/devices/current', () {
    test('bound device: register, store and code come from the backend', () {
      final c = DeviceRegisterContext.fromJson(_boundJson);
      expect([c.deviceKnown, c.deviceBound], [true, true]);
      expect([c.registerId, c.registerCode, c.registerName, c.storeId], [3, 'POS-01', 'Front Counter', 1]);
      expect(c.registerLabel, 'POS-01');
      expect(c.isUnassigned, isFalse);
    });

    test('known but unbound device: no register is invented', () {
      final c = DeviceRegisterContext.fromJson(_unboundJson);
      expect([c.deviceKnown, c.deviceBound], [true, false]);
      expect([c.registerId, c.registerCode, c.storeId, c.registerLabel], [null, null, null, null]);
      expect(c.isUnassigned, isTrue);
    });

    test('unknown / legacy device', () {
      final c = DeviceRegisterContext.fromJson(_unknownJson);
      expect([c.deviceKnown, c.deviceBound, c.registerId], [false, false, null]);
    });

    test('"bound" without a register object is treated as unbound', () {
      final c = DeviceRegisterContext.fromJson({'terminalId': 'x', 'knownDevice': true, 'bound': true});
      expect(c.deviceBound, isFalse);
    });
  });

  group('register context state', () {
    ProviderContainer container(_FakeDeviceService service, StateProvider<User?> who) => ProviderContainer(overrides: [
          deviceRegisterServiceProvider.overrideWithValue(service),
          currentUserProvider.overrideWith((ref) => ref.watch(who)),
        ]);
    const user = User(id: 1, email: 'c@k', fullName: 'C', roles: ['CASHIER']);

    test('loads once after login, keeps the register for requests, clears on logout', () async {
      final who = StateProvider<User?>((ref) => null);
      final service = _FakeDeviceService([_boundJson]);
      final c = container(service, who);
      addTearDown(c.dispose);
      c.read(deviceRegisterProvider);
      expect(service.calls, 0); // nobody signed in: nothing asked

      c.read(who.notifier).state = user; // login
      await Future<void>.delayed(Duration.zero);
      expect(service.calls, 1);
      expect(c.read(deviceRegisterProvider).value!.registerId, 3);
      expect(ApiService.boundRegisterId, 3);

      c.read(deviceRegisterProvider); // reading again does not call the backend again
      expect(service.calls, 1);

      c.read(who.notifier).state = null; // logout
      expect(c.read(deviceRegisterProvider).value, isNull);
      expect(ApiService.boundRegisterId, isNull);
      expect(await TerminalIdService.getOrCreate(), startsWith('POS-')); // untouched by all of it
    });

    test('a restored session (already signed in) loads at startup', () async {
      final who = StateProvider<User?>((ref) => user);
      final service = _FakeDeviceService([_boundJson]);
      final c = container(service, who);
      addTearDown(c.dispose);
      c.read(deviceRegisterProvider);
      await Future<void>.delayed(Duration.zero);
      expect(service.calls, 1);
      expect(ApiService.boundRegisterId, 3);
    });

    test('an unbound device sends no register and none is chosen for it', () async {
      final who = StateProvider<User?>((ref) => user);
      final c = container(_FakeDeviceService([_unboundJson]), who);
      addTearDown(c.dispose);
      c.read(deviceRegisterProvider);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(deviceRegisterProvider).value!.isUnassigned, isTrue);
      expect(ApiService.boundRegisterId, isNull);
    });

    test('a failed lookup (network) clears the register instead of keeping a stale one', () async {
      final who = StateProvider<User?>((ref) => user);
      final service = _FakeDeviceService([_boundJson, Exception('offline')]);
      final c = container(service, who);
      addTearDown(c.dispose);
      c.read(deviceRegisterProvider);
      await Future<void>.delayed(Duration.zero);
      expect(ApiService.boundRegisterId, 3);

      await c.read(deviceRegisterProvider.notifier).refresh();

      expect(c.read(deviceRegisterProvider).hasError, isTrue);
      expect(ApiService.boundRegisterId, isNull);
    });
  });

  group('headers on the wire', () {
    late _CapturingAdapter adapter;
    late ApiService api;

    setUp(() {
      adapter = _CapturingAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'http://pos.test'))..httpClientAdapter = adapter;
      api = ApiService.forTesting(dio);
    });

    test('a bound device sends its own register and terminal on payment and shift calls - never another register', () async {
      ApiService.boundRegisterId = 1; // Register 1
      final terminal = await TerminalIdService.getOrCreate();

      await api.post<Map<String, dynamic>>('/api/pos/sales/5/pay', data: {});
      await api.post<Map<String, dynamic>>('/api/shifts/open', data: {});
      await api.get<Map<String, dynamic>>('/api/shifts/current');
      await api.post<Map<String, dynamic>>('/api/customers/7/collections', data: {});

      expect(adapter.requests, hasLength(4));
      for (final r in adapter.requests) {
        expect(r.headers['X-Register-Id'], '1');
        expect(r.headers['X-Register-Id'], isNot('2'));
        expect(r.headers['X-Terminal-Id'], terminal);
      }
    });

    test('an unbound device sends the terminal but no register at all', () async {
      await api.post<Map<String, dynamic>>('/api/pos/sales/5/pay', data: {});
      final r = adapter.requests.single;
      expect(r.headers.containsKey('X-Register-Id'), isFalse);
      expect(r.headers['X-Terminal-Id'], await TerminalIdService.getOrCreate());
    });

    test('requests that move no money carry no device headers', () async {
      ApiService.boundRegisterId = 1;
      await api.get<Map<String, dynamic>>('/api/products');
      await api.get<Map<String, dynamic>>('/api/reports/profit-loss');
      await api.get<Map<String, dynamic>>('/api/settings/business');
      for (final r in adapter.requests) {
        expect(r.headers.containsKey('X-Register-Id'), isFalse, reason: r.path);
        expect(r.headers.containsKey('X-Terminal-Id'), isFalse, reason: r.path);
      }
    });

    test('the login request itself carries the terminal id in its body, not as a register header', () async {
      ApiService.boundRegisterId = 1;
      await api.post<Map<String, dynamic>>('/api/auth/login', data: {'email': 'a'});
      expect(adapter.requests.single.headers.containsKey('X-Register-Id'), isFalse);
    });
  });

  group('messages', () {
    test('ambiguous-register and mismatch backend errors become cashier instructions', () {
      expect(DeviceHeaders.friendlyMessage('More than one of your shifts is open - send the register in the X-Register-Id header'),
          contains('Register selection is required'));
      expect(DeviceHeaders.friendlyMessage('This device is bound to a different register than the one requested'),
          contains('assignment has changed'));
      expect(jsonEncode(DeviceHeaders.friendlyMessage('Open a shift before processing sales')), contains('Open a shift'));
    });

    test('device headers are limited to shift, payment, pos and customer-cash endpoints', () {
      expect(DeviceHeaders.carriesDeviceContext('/api/shifts/3/close'), isTrue);
      expect(DeviceHeaders.carriesDeviceContext('/api/payments/9/process'), isTrue);
      expect(DeviceHeaders.carriesDeviceContext('/api/pos/dining-sessions/2/pay'), isTrue);
      expect(DeviceHeaders.carriesDeviceContext('/api/customers/4/repayments'), isTrue);
      expect(DeviceHeaders.carriesDeviceContext('/api/devices/current'), isTrue);
      expect(DeviceHeaders.carriesDeviceContext('/api/devices'), isFalse);
      expect(DeviceHeaders.carriesDeviceContext('/api/customers/4'), isFalse);
      expect(DeviceHeaders.carriesDeviceContext('/api/products'), isFalse);
    });
  });
}
