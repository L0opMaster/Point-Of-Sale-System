import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_barcode_scanner/screens/phone_scanner_screen.dart';
import 'package:frontend_flutter_barcode_scanner/services/scanner_relay_role.dart';

class _FakeScannerRelay extends ScannerRelayClient {
  final StreamController<ScannerRelayMessage> _msg =
      StreamController<ScannerRelayMessage>.broadcast();
  final StreamController<ScannerRelayConnectionState> _st =
      StreamController<ScannerRelayConnectionState>.broadcast();

  ScannerRelayConnectionState _fakeState =
      ScannerRelayConnectionState.disconnected;
  bool shouldFail = false;
  int connectCalls = 0;

  @override
  Stream<ScannerRelayMessage> get messages => _msg.stream;

  @override
  Stream<ScannerRelayConnectionState> get connectionStates => _st.stream;

  @override
  ScannerRelayConnectionState get state => _fakeState;

  void emitMessage(ScannerRelayMessage m) => _msg.add(m);

  void emitState(ScannerRelayConnectionState s) {
    _fakeState = s;
    _st.add(s);
  }

  @override
  Future<void> connect({
    required String serverBaseUrl,
    required String sessionCode,
    required ScannerRelayRole role,
  }) async {
    connectCalls++;
    emitState(ScannerRelayConnectionState.connecting);
    if (shouldFail) {
      emitState(ScannerRelayConnectionState.disconnected);
      throw Exception('offline');
    }
    emitState(ScannerRelayConnectionState.connected);
  }

  @override
  Future<void> disconnect() async {
    emitState(ScannerRelayConnectionState.disconnected);
  }

  @override
  Future<void> dispose() async {
    await _msg.close();
    await _st.close();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('buildScannerWebSocketUri', () {
    test('normalizes bare host and upgrades https to wss', () {
      final uri = buildScannerWebSocketUri(
        serverBaseUrl: '192.168.1.25:8081',
        sessionCode: '7kmx4p2r',
        role: ScannerRelayRole.scanner,
      );
      expect(uri.scheme, 'ws');
      expect(uri.host, '192.168.1.25');
      expect(uri.port, 8081);
      expect(uri.queryParameters['session'], '7KMX4P2R');
      expect(uri.queryParameters['role'], 'scanner');

      final wss = buildScannerWebSocketUri(
        serverBaseUrl: 'https://pos.example.com',
        sessionCode: '7KMX4P2R',
        role: ScannerRelayRole.scanner,
      );
      expect(wss.scheme, 'wss');
    });
  });

  testWidgets('failed initial connect does not trigger background reconnect loop', (tester) async {
    final relay = _FakeScannerRelay()..shouldFail = true;
    addTearDown(relay.dispose);

    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(home: PhoneScannerScreen(relay: relay)),
    ));
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'http://192.168.1.10:8081');
    await tester.enterText(fields.at(1), '7KMX4P2R');
    await tester.tap(find.text('Connect to POS'));
    await tester.pumpAndSettle();

    expect(relay.connectCalls, 1);
    await tester.pump(const Duration(seconds: 5));
    expect(relay.connectCalls, 1);
  });

  testWidgets('pos_disconnected ends session cleanly without reconnecting', (tester) async {
    final relay = _FakeScannerRelay();
    addTearDown(relay.dispose);

    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(home: PhoneScannerScreen(relay: relay)),
    ));
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'http://192.168.1.10:8081');
    await tester.enterText(fields.at(1), '7KMX4P2R');
    await tester.tap(find.text('Connect to POS'));
    await tester.pump();
    expect(relay.state, ScannerRelayConnectionState.connected);

    relay.emitMessage(const ScannerRelayMessage(type: 'pos_disconnected'));
    await tester.pumpAndSettle();

    expect(relay.state, ScannerRelayConnectionState.disconnected);
    expect(find.text('The POS ended this scanner session'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(relay.connectCalls, 1);
  });
}
