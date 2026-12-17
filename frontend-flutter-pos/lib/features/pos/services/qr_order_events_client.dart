import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/status.dart' as ws_status;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/qr_order_event.dart';

enum QrOrderEventsConnectionState {
  disconnected,
  connecting,
  connected,
}

/// WebSocket client for `/ws/qr-orders` — the live feed of QR self-order
/// activity the backend pushes to authenticated staff so the POS can react
/// (refresh Open Tickets, show a banner, play a chime) without polling.
///
/// Modeled directly on `scanner_relay_role.dart`'s `ScannerRelayClient`
/// (same connect/reconnect/dispose shape, same `ws`/`wss` scheme
/// derivation), except the query param is `ticket` (a single-use ticket from
/// `POST /api/ws/ticket` — see `core/services/ws_ticket.dart`) instead of a
/// pairing session code, and there's no `role` — every connection is a
/// staff/POS listener, nothing sends anything back over this socket.
class QrOrderEventsClient {
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;

  final StreamController<QrOrderEvent> _eventsController =
      StreamController<QrOrderEvent>.broadcast();
  final StreamController<QrOrderEventsConnectionState> _stateController =
      StreamController<QrOrderEventsConnectionState>.broadcast();

  QrOrderEventsConnectionState _state =
      QrOrderEventsConnectionState.disconnected;

  Stream<QrOrderEvent> get events => _eventsController.stream;

  Stream<QrOrderEventsConnectionState> get connectionStates =>
      _stateController.stream;

  QrOrderEventsConnectionState get state => _state;

  Future<void> connect({
    required String serverBaseUrl,
    required String ticket,
  }) async {
    await disconnect();
    _setState(QrOrderEventsConnectionState.connecting);

    final Uri uri = buildQrOrderEventsWebSocketUri(
      serverBaseUrl: serverBaseUrl,
      ticket: ticket,
    );

    try {
      final WebSocketChannel channel = WebSocketChannel.connect(uri);
      _channel = channel;

      _subscription = channel.stream.listen(
        _handleMessage,
        onError: (Object error, StackTrace stackTrace) {
          debugPrint('QR order events relay error: $error');
          _setState(QrOrderEventsConnectionState.disconnected);
        },
        onDone: () {
          _setState(QrOrderEventsConnectionState.disconnected);
        },
        cancelOnError: false,
      );

      await channel.ready.timeout(const Duration(seconds: 10));
      _setState(QrOrderEventsConnectionState.connected);
    } catch (error) {
      _setState(QrOrderEventsConnectionState.disconnected);
      await disconnect();
      rethrow;
    }
  }

  Future<void> disconnect() async {
    final StreamSubscription<dynamic>? subscription = _subscription;
    final WebSocketChannel? channel = _channel;

    _subscription = null;
    _channel = null;

    _setState(QrOrderEventsConnectionState.disconnected);

    if (channel != null) {
      try {
        await channel.sink
            .close(ws_status.normalClosure, 'QR order events session closed')
            .timeout(const Duration(seconds: 2));
      } catch (error) {
        debugPrint('QR order events WebSocket close warning: $error');
      }
    }

    if (subscription != null) {
      try {
        await subscription.cancel().timeout(const Duration(seconds: 2));
      } catch (error) {
        debugPrint('QR order events WebSocket subscription warning: $error');
      }
    }
  }

  Future<void> dispose() async {
    await disconnect();
    await _eventsController.close();
    await _stateController.close();
  }

  void _handleMessage(dynamic rawMessage) {
    if (rawMessage is! String) {
      return;
    }

    try {
      final Object? decoded = jsonDecode(rawMessage);
      if (decoded is Map<String, dynamic>) {
        _eventsController.add(QrOrderEvent.fromJson(decoded));
      }
    } catch (error) {
      debugPrint('Invalid QR order event payload: $error');
    }
  }

  void _setState(QrOrderEventsConnectionState nextState) {
    if (_state == nextState) {
      return;
    }
    _state = nextState;
    if (!_stateController.isClosed) {
      _stateController.add(nextState);
    }
  }
}

Uri buildQrOrderEventsWebSocketUri({
  required String serverBaseUrl,
  required String ticket,
}) {
  final Uri baseUri = Uri.parse(serverBaseUrl.trim());
  if (baseUri.host.isEmpty) {
    throw const FormatException('Invalid POS server URL');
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
