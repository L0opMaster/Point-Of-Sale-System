import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/status.dart' as ws_status;
import 'package:web_socket_channel/web_socket_channel.dart';

enum CatalogEventsConnectionState {
  disconnected,
  connecting,
  connected,
}

/// WebSocket client for the public `/ws/catalog` feed — tells this app
/// when a modifier or product changed, so [catalogProvider] can be
/// invalidated instead of a customer staring at a stale menu for the rest
/// of their browser session (see `catalog_provider.dart`'s doc comment:
/// it's loaded once per app session with no other refresh path today).
///
/// Modeled directly on `frontend-flutter-pos`'s `qr_order_events_client.dart`
/// (same connect/disconnect/dispose shape, same `ws`/`wss` scheme
/// derivation), except there's no auth token to attach — the menu/catalog
/// data this event tells a client to refetch is already fully public via
/// `/api/public/qr/**`, and this channel's own backend handler
/// (`CatalogBroadcastWebSocketHandler`) does no auth check either.
class CatalogEventsClient {
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;

  final StreamController<void> _eventsController =
      StreamController<void>.broadcast();
  final StreamController<CatalogEventsConnectionState> _stateController =
      StreamController<CatalogEventsConnectionState>.broadcast();

  CatalogEventsConnectionState _state =
      CatalogEventsConnectionState.disconnected;

  /// Fires once per `CATALOG_UPDATED` message. No payload — the event
  /// carries nothing but a type + timestamp; a listener just refetches.
  Stream<void> get events => _eventsController.stream;

  Stream<CatalogEventsConnectionState> get connectionStates =>
      _stateController.stream;

  CatalogEventsConnectionState get state => _state;

  Future<void> connect({required String serverBaseUrl}) async {
    await disconnect();
    _setState(CatalogEventsConnectionState.connecting);

    final Uri uri = buildCatalogEventsWebSocketUri(
      serverBaseUrl: serverBaseUrl,
    );

    try {
      final WebSocketChannel channel = WebSocketChannel.connect(uri);
      _channel = channel;

      _subscription = channel.stream.listen(
        _handleMessage,
        onError: (Object error, StackTrace stackTrace) {
          debugPrint('Catalog events relay error: $error');
          _setState(CatalogEventsConnectionState.disconnected);
        },
        onDone: () {
          _setState(CatalogEventsConnectionState.disconnected);
        },
        cancelOnError: false,
      );

      await channel.ready.timeout(const Duration(seconds: 10));
      _setState(CatalogEventsConnectionState.connected);
    } catch (error) {
      _setState(CatalogEventsConnectionState.disconnected);
      await disconnect();
      rethrow;
    }
  }

  Future<void> disconnect() async {
    final StreamSubscription<dynamic>? subscription = _subscription;
    final WebSocketChannel? channel = _channel;

    _subscription = null;
    _channel = null;

    _setState(CatalogEventsConnectionState.disconnected);

    if (channel != null) {
      try {
        await channel.sink
            .close(ws_status.normalClosure, 'Catalog events session closed')
            .timeout(const Duration(seconds: 2));
      } catch (error) {
        debugPrint('Catalog events WebSocket close warning: $error');
      }
    }

    if (subscription != null) {
      try {
        await subscription.cancel().timeout(const Duration(seconds: 2));
      } catch (error) {
        debugPrint('Catalog events WebSocket subscription warning: $error');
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
      if (decoded is Map<String, dynamic> &&
          decoded['type'] == 'CATALOG_UPDATED') {
        _eventsController.add(null);
      }
    } catch (error) {
      debugPrint('Invalid catalog event payload: $error');
    }
  }

  void _setState(CatalogEventsConnectionState nextState) {
    if (_state == nextState) {
      return;
    }
    _state = nextState;
    if (!_stateController.isClosed) {
      _stateController.add(nextState);
    }
  }
}

Uri buildCatalogEventsWebSocketUri({required String serverBaseUrl}) {
  final Uri baseUri = Uri.parse(serverBaseUrl.trim());
  if (baseUri.host.isEmpty) {
    throw const FormatException('Invalid server URL');
  }

  final String webSocketScheme =
      baseUri.scheme.toLowerCase() == 'https' ? 'wss' : 'ws';

  return baseUri.replace(
    scheme: webSocketScheme,
    path: '/ws/catalog',
  );
}
