import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_customer_screen/core/l10n/app_strings.dart';
import 'package:frontend_flutter_customer_screen/features/display/providers/display_provider.dart';
import 'package:frontend_flutter_customer_screen/features/display/services/customer_display_relay.dart';

class _FakeRelay extends CustomerDisplayRelayClient {
  final StreamController<CustomerDisplayMessage> _msg =
      StreamController<CustomerDisplayMessage>.broadcast();
  final StreamController<CustomerDisplayConnectionState> _st =
      StreamController<CustomerDisplayConnectionState>.broadcast();

  CustomerDisplayConnectionState _fakeState =
      CustomerDisplayConnectionState.disconnected;
  bool shouldFailConnect = false;
  int connectCalls = 0;

  @override
  Stream<CustomerDisplayMessage> get messages => _msg.stream;

  @override
  Stream<CustomerDisplayConnectionState> get connectionStates => _st.stream;

  @override
  CustomerDisplayConnectionState get state => _fakeState;

  void emitMessage(CustomerDisplayMessage m) => _msg.add(m);

  void emitState(CustomerDisplayConnectionState s) {
    _fakeState = s;
    _st.add(s);
  }

  @override
  Future<void> connect({
    required String serverBaseUrl,
    required String sessionCode,
  }) async {
    connectCalls++;
    emitState(CustomerDisplayConnectionState.connecting);
    if (shouldFailConnect) {
      emitState(CustomerDisplayConnectionState.disconnected);
      throw Exception('offline');
    }
    emitState(CustomerDisplayConnectionState.connected);
  }

  @override
  Future<void> disconnect() async {
    emitState(CustomerDisplayConnectionState.disconnected);
  }

  @override
  Future<void> dispose() async {
    await _msg.close();
    await _st.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('buildCustomerDisplayWebSocketUri', () {
    test('normalizes bare host without scheme and upgrades https to wss', () {
      final uri1 = buildCustomerDisplayWebSocketUri(
        serverBaseUrl: '192.168.1.10:8081',
        sessionCode: 'ab23cd45',
      );
      expect(uri1.scheme, 'ws');
      expect(uri1.host, '192.168.1.10');
      expect(uri1.port, 8081);
      expect(uri1.queryParameters['session'], 'AB23CD45');

      final uri2 = buildCustomerDisplayWebSocketUri(
        serverBaseUrl: 'https://pos.example.com',
        sessionCode: 'AB23CD45',
      );
      expect(uri2.scheme, 'wss');
      expect(uri2.host, 'pos.example.com');
    });
  });

  group('formatDisplayMoney', () {
    test('formats KHR with 0 decimals and thousands separators, USD with 2 decimals', () {
      expect(formatDisplayMoney('៛', 12500.0), '៛12,500');
      expect(formatDisplayMoney(r'$', 1234.5), r'$1,234.50');
    });
  });

  group('DisplayNotifier', () {
    test('failed initial connect leaves state disconnected (does not lock ConnectScreen)', () async {
      final relay = _FakeRelay()..shouldFailConnect = true;
      final notifier = DisplayNotifier(relay: relay);
      addTearDown(notifier.dispose);

      await expectLater(
        notifier.connect(serverUrl: 'http://localhost:8081', sessionCode: 'AB23CD45'),
        throwsException,
      );
      await Future<void>.delayed(Duration.zero);
      expect(notifier.state.connectionState, CustomerDisplayConnectionState.disconnected);
    });

    test('pos_disconnected flips to disconnected without auto-reconnecting', () async {
      final relay = _FakeRelay();
      final notifier = DisplayNotifier(relay: relay);
      addTearDown(notifier.dispose);

      final ok = await notifier.connect(
        serverUrl: 'http://localhost:8081',
        sessionCode: 'AB23CD45',
      );
      expect(ok, isTrue);

      relay.emitMessage(const CustomerDisplayMessage(type: 'pos_disconnected', data: {}));
      await Future<void>.delayed(Duration.zero);
      expect(notifier.state.connectionState, CustomerDisplayConnectionState.disconnected);
      expect(notifier.state.posConnected, isFalse);
    });

    test('malformed cart_update payload sets error instead of crashing stream', () async {
      final relay = _FakeRelay();
      final notifier = DisplayNotifier(relay: relay);
      addTearDown(notifier.dispose);

      await notifier.connect(serverUrl: 'http://localhost:8081', sessionCode: 'AB23CD45');
      relay.emitMessage(const CustomerDisplayMessage(
        type: 'cart_update',
        data: {'items': ['not-a-map']},
      ));
      await Future<void>.delayed(Duration.zero);
      expect(notifier.state.error, isNotNull);
    });
  });
}
