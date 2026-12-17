import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_waiter_order/core/config/app_config.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/models/kitchen_status_event.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/providers/kitchen_status_events_provider.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/services/kitchen_status_events_client.dart';

class _FakeWaiterEventsClient extends KitchenStatusEventsClient {
  final StreamController<KitchenStatusEvent> _events =
      StreamController<KitchenStatusEvent>.broadcast();
  final StreamController<KitchenStatusEventsConnectionState> _states =
      StreamController<KitchenStatusEventsConnectionState>.broadcast();

  int connectCalls = 0;

  @override
  Stream<KitchenStatusEvent> get events => _events.stream;

  @override
  Stream<KitchenStatusEventsConnectionState> get connectionStates =>
      _states.stream;

  void drop() => _states.add(KitchenStatusEventsConnectionState.disconnected);

  @override
  Future<void> connect({
    required String serverBaseUrl,
    required String ticket,
  }) async {
    connectCalls++;
    _states.add(KitchenStatusEventsConnectionState.connected);
  }

  @override
  Future<void> disconnect() async {
    _states.add(KitchenStatusEventsConnectionState.disconnected);
  }

  @override
  Future<void> dispose() async {
    await _events.close();
    await _states.close();
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      AppConfig.authTokenKey: 'valid-jwt',
    });
  });

  test('KitchenStatusEventsNotifier auto-reconnects after unintentional drop', () async {
    final client = _FakeWaiterEventsClient();
    final notifier = KitchenStatusEventsNotifier(
      client: client,
      wsTicketProvider: () async => 'ws-ticket',
    );
    addTearDown(notifier.dispose);

    await notifier.connect();
    expect(client.connectCalls, 1);

    client.drop();
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    expect(client.connectCalls, 2);
  });

  test('KitchenStatusEventsNotifier reschedules reconnect when requestWsTicket throws', () async {
    final client = _FakeWaiterEventsClient();
    int attempts = 0;
    final notifier = KitchenStatusEventsNotifier(
      client: client,
      wsTicketProvider: () async {
        attempts++;
        if (attempts == 1) throw Exception('offline');
        return 'ws-ticket-2';
      },
    );
    addTearDown(notifier.dispose);

    await notifier.connect();
    expect(client.connectCalls, 0);

    await Future<void>.delayed(const Duration(milliseconds: 2200));
    expect(attempts, greaterThanOrEqualTo(2));
    expect(client.connectCalls, 1);
  });
}
