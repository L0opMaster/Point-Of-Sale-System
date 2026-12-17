import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_displayscreen_kitchen/core/config/app_config.dart';
import 'package:frontend_flutter_displayscreen_kitchen/features/kitchen/models/kitchen_ticket.dart';
import 'package:frontend_flutter_displayscreen_kitchen/features/kitchen/models/kitchen_ticket_event.dart';
import 'package:frontend_flutter_displayscreen_kitchen/features/kitchen/providers/kitchen_ticket_events_provider.dart';
import 'package:frontend_flutter_displayscreen_kitchen/features/kitchen/services/kitchen_ticket_events_client.dart';

class _FakeKitchenEventsClient extends KitchenTicketEventsClient {
  final StreamController<KitchenTicketEvent> _events =
      StreamController<KitchenTicketEvent>.broadcast();
  final StreamController<KitchenTicketEventsConnectionState> _states =
      StreamController<KitchenTicketEventsConnectionState>.broadcast();

  int connectCalls = 0;

  @override
  Stream<KitchenTicketEvent> get events => _events.stream;

  @override
  Stream<KitchenTicketEventsConnectionState> get connectionStates =>
      _states.stream;

  @override
  Future<void> connect({
    required String serverBaseUrl,
    required String ticket,
  }) async {
    connectCalls++;
    _states.add(KitchenTicketEventsConnectionState.connected);
  }

  @override
  Future<void> disconnect() async {
    _states.add(KitchenTicketEventsConnectionState.disconnected);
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
      AppConfig.authTokenKey: 'valid-jwt-token',
    });
  });

  test('KitchenTicketEventsNotifier reschedules reconnect when requestWsTicket throws', () async {
    final client = _FakeKitchenEventsClient();
    int ticketAttempts = 0;
    final notifier = KitchenTicketEventsNotifier(
      client: client,
      wsTicketProvider: () async {
        ticketAttempts++;
        if (ticketAttempts == 1) {
          throw Exception('network down');
        }
        return 'ws-ticket-2';
      },
    );
    addTearDown(notifier.dispose);

    await notifier.connect();
    expect(ticketAttempts, 1);
    expect(client.connectCalls, 0);

    // After first backoff (2s), reconnect fires and succeeds.
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    expect(ticketAttempts, greaterThanOrEqualTo(2));
    expect(client.connectCalls, 1);
  });

  test('KitchenTicket parses waitingNumber for Cafe orders', () {
    final ticket = KitchenTicket.fromJson({
      'id': 42,
      'saleNumber': 'POS-100',
      'tableNumber': null,
      'waitingNumber': '015',
      'orderSource': 'POS',
      'status': 'WAITING',
      'lines': [],
    });
    expect(ticket.waitingNumber, '015');
    expect(ticket.copyWith(status: 'COOKING').waitingNumber, '015');
  });
}
