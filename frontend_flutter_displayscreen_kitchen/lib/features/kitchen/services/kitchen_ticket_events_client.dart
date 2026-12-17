import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/status.dart' as ws_status;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/kitchen_ticket_event.dart';

enum KitchenTicketEventsConnectionState {
  disconnected,
  connecting,
  connected,
}

/// WebSocket client for `/ws/qr-orders` — the backend's existing real-time
/// order/kitchen feed (see `QrOrderBroadcastService` on the backend). This
/// app connects to the exact same endpoint the POS app already uses (no
/// backend changes needed) and filters client-side for
/// `KITCHEN_TICKET_CREATED`.
///
/// Modeled directly on `frontend-flutter-pos`'s
/// `qr_order_events_client.dart` — same connect/reconnect/dispose shape,
/// same `ws`/`wss` scheme derivation from the REST base URL, same
/// `?ticket=` query param (a single-use ticket from `POST /api/ws/ticket`, see
/// `core/services/ws_ticket.dart`; the bearer JWT itself no longer goes in the URL) (the backend parses this as any
/// valid staff JWT — no special permission beyond being logged in, see
/// `QrOrderBroadcastWebSocketHandler`).
class KitchenTicketEventsClient {
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;

  final StreamController<KitchenTicketEvent> _eventsController =
      StreamController<KitchenTicketEvent>.broadcast();
  final StreamController<KitchenTicketEventsConnectionState>
      _stateController =
      StreamController<KitchenTicketEventsConnectionState>.broadcast();

  KitchenTicketEventsConnectionState _state =
      KitchenTicketEventsConnectionState.disconnected;

  Stream<KitchenTicketEvent> get events => _eventsController.stream;

  Stream<KitchenTicketEventsConnectionState> get connectionStates =>
      _stateController.stream;

  KitchenTicketEventsConnectionState get state => _state;

  Future<void> connect({
    required final String serverBaseUrl,
    required final String ticket,
  }) async {
    await disconnect();
    _setState(KitchenTicketEventsConnectionState.connecting);

    final Uri uri = buildKitchenTicketEventsWebSocketUri(
      serverBaseUrl: serverBaseUrl,
      ticket: ticket,
    );

    try {
      final WebSocketChannel channel = WebSocketChannel.connect(uri);
      _channel = channel;

      _subscription = channel.stream.listen(
        _handleMessage,
        onError: (final Object error, final StackTrace stackTrace) {
          debugPrint('Kitchen ticket events relay error: $error');
          _setState(KitchenTicketEventsConnectionState.disconnected);
        },
        onDone: () {
          _setState(KitchenTicketEventsConnectionState.disconnected);
        },
        cancelOnError: false,
      );

      await channel.ready.timeout(const Duration(seconds: 10));
      _setState(KitchenTicketEventsConnectionState.connected);
    } catch (error) {
      _setState(KitchenTicketEventsConnectionState.disconnected);
      await disconnect();
      rethrow;
    }
  }

  Future<void> disconnect() async {
    final StreamSubscription<dynamic>? subscription = _subscription;
    final WebSocketChannel? channel = _channel;

    _subscription = null;
    _channel = null;

    _setState(KitchenTicketEventsConnectionState.disconnected);

    if (channel != null) {
      try {
        await channel.sink
            .close(ws_status.normalClosure, 'Kitchen ticket events closed')
            .timeout(const Duration(seconds: 2));
      } catch (error) {
        debugPrint('Kitchen ticket events WebSocket close warning: $error');
      }
    }

    if (subscription != null) {
      try {
        await subscription.cancel().timeout(const Duration(seconds: 2));
      } catch (error) {
        debugPrint(
            'Kitchen ticket events WebSocket subscription warning: $error');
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
        _eventsController.add(KitchenTicketEvent.fromJson(decoded));
      }
    } catch (error) {
      debugPrint('Invalid kitchen ticket event payload: $error');
    }
  }

  void _setState(final KitchenTicketEventsConnectionState nextState) {
    if (_state == nextState) {
      return;
    }
    _state = nextState;
    if (!_stateController.isClosed) {
      _stateController.add(nextState);
    }
  }
}

Uri buildKitchenTicketEventsWebSocketUri({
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
