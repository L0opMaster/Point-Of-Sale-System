import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/status.dart' as ws_status;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/kitchen_status_event.dart';

enum KitchenStatusEventsConnectionState {
  disconnected,
  connecting,
  connected,
}

/// WebSocket client for `/ws/qr-orders` — the backend's existing real-time
/// order/kitchen feed (see `QrOrderBroadcastService` on the backend). This
/// app connects to the exact same endpoint the POS and Kitchen Display
/// apps already use (no backend changes needed) and filters client-side
/// for kitchen status events.
///
/// Modeled directly on `frontend_flutter_displayscreen_kitchen`'s
/// `kitchen_ticket_events_client.dart` (itself modeled on
/// `frontend-flutter-pos`'s `qr_order_events_client.dart`) — same connect/
/// reconnect/dispose shape, same `ws`/`wss` scheme derivation, same
/// `?ticket=` query param (a single-use ticket from `POST /api/ws/ticket`, see
/// `core/services/ws_ticket.dart`; the bearer JWT itself no longer goes in the URL).
class KitchenStatusEventsClient {
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;

  final StreamController<KitchenStatusEvent> _eventsController =
      StreamController<KitchenStatusEvent>.broadcast();
  final StreamController<KitchenStatusEventsConnectionState>
      _stateController =
      StreamController<KitchenStatusEventsConnectionState>.broadcast();

  KitchenStatusEventsConnectionState _state =
      KitchenStatusEventsConnectionState.disconnected;

  Stream<KitchenStatusEvent> get events => _eventsController.stream;

  Stream<KitchenStatusEventsConnectionState> get connectionStates =>
      _stateController.stream;

  KitchenStatusEventsConnectionState get state => _state;

  Future<void> connect({
    required final String serverBaseUrl,
    required final String ticket,
  }) async {
    await disconnect();
    _setState(KitchenStatusEventsConnectionState.connecting);

    final Uri uri = buildKitchenStatusEventsWebSocketUri(
      serverBaseUrl: serverBaseUrl,
      ticket: ticket,
    );

    try {
      final WebSocketChannel channel = WebSocketChannel.connect(uri);
      _channel = channel;

      _subscription = channel.stream.listen(
        _handleMessage,
        onError: (final Object error, final StackTrace stackTrace) {
          debugPrint('Kitchen status events relay error: $error');
          _setState(KitchenStatusEventsConnectionState.disconnected);
        },
        onDone: () {
          _setState(KitchenStatusEventsConnectionState.disconnected);
        },
        cancelOnError: false,
      );

      await channel.ready.timeout(const Duration(seconds: 10));
      _setState(KitchenStatusEventsConnectionState.connected);
    } catch (error) {
      _setState(KitchenStatusEventsConnectionState.disconnected);
      await disconnect();
      rethrow;
    }
  }

  Future<void> disconnect() async {
    final StreamSubscription<dynamic>? subscription = _subscription;
    final WebSocketChannel? channel = _channel;

    _subscription = null;
    _channel = null;

    _setState(KitchenStatusEventsConnectionState.disconnected);

    if (channel != null) {
      try {
        await channel.sink
            .close(ws_status.normalClosure, 'Kitchen status events closed')
            .timeout(const Duration(seconds: 2));
      } catch (error) {
        debugPrint('Kitchen status events WebSocket close warning: $error');
      }
    }

    if (subscription != null) {
      try {
        await subscription.cancel().timeout(const Duration(seconds: 2));
      } catch (error) {
        debugPrint(
            'Kitchen status events WebSocket subscription warning: $error');
      }
    }
  }

  Future<void> dispose() async {
    await disconnect();
    await _eventsController.close();
    await _stateController.close();
  }

  void _handleMessage(final dynamic rawMessage) {
    if (rawMessage is! String) {
      return;
    }

    try {
      final Object? decoded = jsonDecode(rawMessage);
      if (decoded is Map<String, dynamic>) {
        _eventsController.add(KitchenStatusEvent.fromJson(decoded));
      }
    } catch (error) {
      debugPrint('Invalid kitchen status event payload: $error');
    }
  }

  void _setState(final KitchenStatusEventsConnectionState nextState) {
    if (_state == nextState) {
      return;
    }
    _state = nextState;
    if (!_stateController.isClosed) {
      _stateController.add(nextState);
    }
  }
}

Uri buildKitchenStatusEventsWebSocketUri({
  required final String serverBaseUrl,
  required final String ticket,
}) {
  final Uri baseUri = Uri.parse(serverBaseUrl.trim());
  if (baseUri.host.isEmpty) {
    throw const FormatException('Invalid server URL');
  }

  final String webSocketScheme =
      baseUri.scheme.toLowerCase() == 'https' ? 'wss' : 'ws';

  return baseUri.replace(
    scheme: webSocketScheme,
    path: '/ws/qr-orders',
    queryParameters: <String, String>{
      'ticket': ticket,
    },
  );
}
