import 'dart:async';
import 'dart:collection';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/config/app_config.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/connectivity_provider.dart';
import '../../../core/services/auth_token_store.dart';
import '../models/qr_order_event.dart';
import '../services/qr_order_events_client.dart';
import 'held_ticket_provider.dart';
import '../../../core/services/ws_ticket.dart';

/// Owns the POS-side connection to `/ws/qr-orders` for the whole app
/// session: connects once the staff member is logged in, disconnects on
/// logout (see the `ref.listen(isAuthenticatedProvider, ...)` wiring on
/// [qrOrderEventsProvider] below), and turns every event into:
///  - an Open Tickets refresh (`heldTicketProvider.loadHeldTickets()`), and
///  - a short notification chime.
///
/// No in-app banner/snackbar is shown for these events (deliberately
/// removed) — the chime plus the Open Tickets list updating live is enough;
/// a cashier mid-sale doesn't need a popup interrupting the current ticket.
///
/// Kept alive for the app's lifetime by [PosApp] watching
/// [qrOrderEventsProvider] once at the root (main.dart) — the same
/// "read it somewhere always-mounted" trick `customer_display_provider.dart`
/// doesn't need (that one is session-scoped, started/stopped explicitly by
/// the pairing dialog) but this one does, since it must stay connected
/// across every screen in the app, not just one.
class QrOrderEventsNotifier extends StateNotifier<QrOrderEventsConnectionState>
    with WidgetsBindingObserver {
  QrOrderEventsNotifier(this._ref)
    : super(QrOrderEventsConnectionState.disconnected) {
    _stateSubscription = _client.connectionStates.listen((next) {
      state = next;
      // Catch-up: order_notifications_provider.dart's bell already
      // re-fetches /pending-review-notifications on every reconnect (see
      // its own doc comment — "the live feed has no queue/replay of its
      // own"), but Open Tickets itself previously only ever refreshed via
      // a live event landing in _handleEvent below, or an explicit
      // screen-level reload (Open Tickets dialog, Table Selection). A
      // waiter/QR order held while this terminal was closed or
      // disconnected would show up in the bell but never in this list
      // until the cashier happened to open one of those screens or
      // another live event arrived afterward — exactly the "need to
      // refresh" symptom. Re-running the same load here on every
      // (re)connect closes that gap, covering both a cold app start and a
      // later reconnect after a dropped connection — same trigger as the
      // bell's catch-up, just for this list instead.
      if (next == QrOrderEventsConnectionState.connected) {
        _reconnectAttempt = 0;
        _reconnectTimer?.cancel();
        _reconnectTimer = null;
        if (_ref.read(currentUserProvider)?.hasModule(ModuleKeys.diningWaiter) ?? true) {
          _ref.read(heldTicketProvider.notifier).loadHeldTickets();
        }
      } else if (next == QrOrderEventsConnectionState.disconnected &&
          !_intentionalDisconnect) {
        _scheduleReconnect();
      }
    });
    _eventsSubscription = _client.events.listen(_handleEvent);
    // Mobile OS/network can silently drop this socket while the app is
    // backgrounded (switched to another app, or the OS suspends networking)
    // with no in-app signal other than the client's own onError/onDone —
    // see QrOrderEventsClient. Without this, the only thing that ever
    // called connect() again was a fresh login, which is why staff had to
    // log out and back in just to get notifications flowing again.
    WidgetsBinding.instance.addObserver(this);
  }

  final Ref _ref;
  final QrOrderEventsClient _client = QrOrderEventsClient();
  final AudioPlayer _audioPlayer = AudioPlayer();

  StreamSubscription<QrOrderEventsConnectionState>? _stateSubscription;
  StreamSubscription<QrOrderEvent>? _eventsSubscription;

  /// Exposes this notifier's single `/ws/qr-orders` connection to other
  /// providers that need to react to specific event types without
  /// duplicating (or interfering with) this notifier's own chime/refresh
  /// reaction below — e.g. order_notifications_provider.dart, which
  /// listens here for [QrOrderEventType.orderNotification] events only,
  /// reusing this same connection rather than opening a second WebSocket.
  Stream<QrOrderEvent> get events => _client.events;

  /// Defensive replay guard: the server never intentionally sends the same
  /// logical event twice, but a dropped/reconnected socket could in theory
  /// replay one. A small bounded queue of recently-seen `(saleId,
  /// timestamp)` keys is enough — this doesn't need to be elaborate.
  static const int _maxSeenKeys = 50;
  final Queue<String> _seenKeys = Queue<String>();

  static const List<Duration> _reconnectBackoff = [
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 20),
    Duration(seconds: 30),
  ];
  Timer? _reconnectTimer;
  int _reconnectAttempt = 0;
  bool _intentionalDisconnect = true;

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
    _intentionalDisconnect = false;
    if (!_ref.read(connectivityStatusProvider).online) {
      return;
    }
    final token = await AuthTokenStore.read();
    if (token == null || token.isEmpty || isJwtExpired(token)) return;

    try {
      await _client.connect(
        serverBaseUrl: AppConfig.apiBaseUrl,
        // the stored token stays the "signed in?" check; the socket gets a short-lived ticket
        ticket: await requestWsTicket(background: true),
      );
    } catch (e) {
      debugPrint('QR order events connect failed: $e');
      if (mounted && !_intentionalDisconnect && _reconnectTimer == null) {
        _scheduleReconnect();
      }
    }
  }

  Future<void> disconnect() {
    _intentionalDisconnect = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    return _client.disconnect();
  }

  /// Manual retry for the notification bell's refresh button, and also
  /// reused on app resume below — reconnects only if not already connected/
  /// connecting, so pressing it (or backgrounding/foregrounding the app)
  /// repeatedly can't pile up duplicate sockets.
  Future<void> reconnectIfNeeded() async {
    if (state != QrOrderEventsConnectionState.disconnected) return;
    if (!_ref.read(isAuthenticatedProvider)) return;
    await connect();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(reconnectIfNeeded());
    }
  }

  void _handleEvent(QrOrderEvent event) {
    if (event.type == QrOrderEventType.heldTicketsUpdated) {
      _ref.read(heldTicketProvider.notifier).loadHeldTickets();
      return;
    }
    if (event.type == QrOrderEventType.orderAccepted ||
        event.type == QrOrderEventType.orderRejected) {
      if (_ref.read(currentUserProvider)?.hasModule(ModuleKeys.diningWaiter) ?? true) {
        _ref.read(heldTicketProvider.notifier).loadHeldTickets();
      }
      return;
    }
    // Only chime & reload held tickets for genuine QR order create/update events
    // — never on CATALOG_UPDATED, KITCHEN_*, or paired NEW_ORDER notifications.
    if (event.type != QrOrderEventType.newOrder &&
        event.type != QrOrderEventType.orderUpdated) {
      return;
    }
    if (_seenKeys.contains(event.dedupeKey)) return;
    _seenKeys.addLast(event.dedupeKey);
    if (_seenKeys.length > _maxSeenKeys) _seenKeys.removeFirst();

    // Refresh Open Tickets so the new/updated QR order shows up without
    // the cashier needing to manually pull-to-refresh (only when DINING_WAITER is enabled).
    if (_ref.read(currentUserProvider)?.hasModule(ModuleKeys.diningWaiter) ?? true) {
      _ref.read(heldTicketProvider.notifier).loadHeldTickets();
    }

    unawaited(_playChime());
  }

  Future<void> _playChime() async {
    try {
      // TODO: swap for a proper branded notification sound — this bundled
      // chime (assets/sounds/qr_order_chime.wav) is a small synthesized
      // placeholder generated for this feature, not licensed audio.
      await _audioPlayer.play(AssetSource('sounds/qr_order_chime.wav'));
    } catch (e) {
      debugPrint('QR order chime failed to play: $e');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reconnectTimer?.cancel();
    unawaited(_stateSubscription?.cancel());
    unawaited(_eventsSubscription?.cancel());
    unawaited(_client.dispose());
    unawaited(_audioPlayer.dispose());
    super.dispose();
  }
}

final StateNotifierProvider<QrOrderEventsNotifier, QrOrderEventsConnectionState>
qrOrderEventsProvider =
    StateNotifierProvider<QrOrderEventsNotifier, QrOrderEventsConnectionState>((
      ref,
    ) {
      final notifier = QrOrderEventsNotifier(ref);
      // Connect once authenticated, disconnect on logout — mirrors the
      // 401-interceptor -> authProvider.logout() wiring already done for
      // ApiService in main.dart, just for this WebSocket instead of REST calls.
      ref.listen<bool>(isAuthenticatedProvider, (previous, isAuthenticated) {
        if (isAuthenticated) {
          notifier.connect();
        } else {
          notifier.disconnect();
        }
      }, fireImmediately: true);
      ref.listen<bool>(
        connectivityStatusProvider.select((s) => s.online),
        (previous, online) {
          if (online && previous == false) {
            unawaited(notifier.reconnectIfNeeded());
          }
        },
      );
      return notifier;
    });
