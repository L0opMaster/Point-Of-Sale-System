import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../services/catalog_events_client.dart';
import 'catalog_provider.dart';
import 'table_session_provider.dart';

/// Owns this app's connection to the public `/ws/catalog` feed: connects
/// once the table session is resolved (no point connecting before a
/// customer has even scanned a valid QR code), disconnects if the session
/// resets. On every `CATALOG_UPDATED` event, silently refetches the menu:
/// [categoriesProvider] is invalidated, and [MenuProductsNotifier.refresh]
/// re-fetches the pages already loaded in one quiet request so the
/// customer keeps their scroll position — neither would refresh on its own
/// ("loaded once per app session").
///
/// Unlike `frontend-flutter-pos`'s/`frontend_flutter_waiter_order`'s split
/// "connection owner" + "secondary listener" providers, this app only has
/// one reason to connect at all, so connect/listen/invalidate all live in
/// one notifier rather than two.
class CatalogEventsNotifier extends StateNotifier<CatalogEventsConnectionState>
    with WidgetsBindingObserver {
  CatalogEventsNotifier(this._ref, {CatalogEventsClient? client})
      : _client = client ?? CatalogEventsClient(),
        super(CatalogEventsConnectionState.disconnected) {
    try {
      WidgetsBinding.instance.addObserver(this);
      _observerAttached = true;
    } catch (_) {}
    _stateSubscription = _client.connectionStates.listen((next) {
      state = next;
      // Catch-up: the live feed has no queue/replay of its own, so a
      // modifier/product edit made while this tab was disconnected would
      // otherwise never trigger a refresh — covers both the initial
      // connect and any later reconnect after a dropped connection.
      if (next == CatalogEventsConnectionState.connected) {
        _reconnectAttempt = 0;
        _reconnectTimer?.cancel();
        _reconnectTimer = null;
        if (_hasConnectedOnce) {
          _refreshCatalog();
        }
        _hasConnectedOnce = true;
      } else if (next == CatalogEventsConnectionState.disconnected &&
          !_intentionalDisconnect) {
        _scheduleReconnect();
      }
    });
    _eventsSubscription = _client.events.listen((_) => _refreshCatalog());
  }

  static const List<Duration> _reconnectBackoff = [
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 20),
    Duration(seconds: 30),
  ];

  final Ref _ref;
  final CatalogEventsClient _client;

  StreamSubscription<CatalogEventsConnectionState>? _stateSubscription;
  StreamSubscription<void>? _eventsSubscription;
  Timer? _reconnectTimer;
  int _reconnectAttempt = 0;
  bool _intentionalDisconnect = true;
  bool _hasConnectedOnce = false;
  bool _connecting = false;
  bool _observerAttached = false;

  void _refreshCatalog() {
    _ref.invalidate(categoriesProvider);
    // refresh() handles its own errors into state — nothing to catch here.
    unawaited(_ref.read(menuProductsProvider.notifier).refresh());
    unawaited(_ref.read(tableSessionProvider.notifier).refreshSilently());
  }

  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    final delay = _reconnectBackoff[
        _reconnectAttempt.clamp(0, _reconnectBackoff.length - 1)];
    _reconnectAttempt++;
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      if (!mounted || _intentionalDisconnect) return;
      unawaited(connect());
    });
  }

  Future<void> connect() async {
    if (_connecting) return;
    _connecting = true;
    _intentionalDisconnect = false;
    try {
      await _client.connect(serverBaseUrl: AppConfig.apiBaseUrl);
      if (_intentionalDisconnect || !mounted) {
        unawaited(_client.disconnect());
      }
    } catch (e) {
      debugPrint('Catalog events connect failed: $e');
      if (mounted && !_intentionalDisconnect && _reconnectTimer == null) {
        _scheduleReconnect();
      }
    } finally {
      _connecting = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_intentionalDisconnect &&
        this.state != CatalogEventsConnectionState.connected) {
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
      _reconnectAttempt = 0;
      unawaited(connect());
    }
  }

  Future<void> disconnect() {
    _intentionalDisconnect = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    return _client.disconnect();
  }

  @override
  void dispose() {
    _intentionalDisconnect = true;
    if (_observerAttached) {
      WidgetsBinding.instance.removeObserver(this);
    }
    _reconnectTimer?.cancel();
    unawaited(_stateSubscription?.cancel());
    unawaited(_eventsSubscription?.cancel());
    unawaited(_client.dispose());
    super.dispose();
  }
}

final catalogEventsProvider = StateNotifierProvider<CatalogEventsNotifier,
    CatalogEventsConnectionState>((ref) {
  final notifier = CatalogEventsNotifier(ref);
  // Connect once the table session resolves, disconnect if it resets
  // (e.g. an invalid/rescanned token) — mirrors the staff apps'
  // connect-on-login/disconnect-on-logout wiring, just keyed off table
  // session status instead of auth status (this app has no login).
  ref.listen<TableSessionState>(tableSessionProvider, (previous, next) {
    if (next.status == TableSessionStatus.ready) {
      notifier.connect();
    } else if (previous?.status == TableSessionStatus.ready) {
      notifier.disconnect();
    }
  }, fireImmediately: true);
  return notifier;
});
