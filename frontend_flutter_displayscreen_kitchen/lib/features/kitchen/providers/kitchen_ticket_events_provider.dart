import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/config/app_config.dart';
import '../../../core/providers/auth_provider.dart';
import '../models/kitchen_ticket_event.dart';
import '../services/kitchen_ticket_events_client.dart';
import '../../../core/services/ws_ticket.dart';

/// Owns this app's single `/ws/qr-orders` connection: connects once staff
/// are logged in, disconnects on logout. Modeled on
/// `frontend-flutter-pos`'s `qr_order_events_provider.dart`, minus the
/// banner/chime reactions that provider adds — this app only needs the raw
/// event stream, consumed by `kitchen_tickets_provider.dart`.
///
/// Auto-reconnects with capped backoff on an unintentional drop (network
/// hiccup, server restart, ...) — a kitchen display that loses its
/// connection and never recovers would silently stop receiving
/// `KITCHEN_TICKET_CREATED` (and so stop showing new tickets on the board —
/// see `kitchen_tickets_provider.dart`) until someone notices the red dot
/// and manually logs out/back in. That's a real reliability gap for an
/// unattended kiosk-style device, so this keeps retrying on its own instead
/// of requiring a human in the loop. A deliberate [disconnect] (logout)
/// short-circuits the retry loop — see [_intentionalDisconnect].
class KitchenTicketEventsNotifier
    extends StateNotifier<KitchenTicketEventsConnectionState> {
  KitchenTicketEventsNotifier({
    KitchenTicketEventsClient? client,
    Future<String> Function()? wsTicketProvider,
  })  : _client = client ?? KitchenTicketEventsClient(),
        _wsTicketProvider = wsTicketProvider ?? requestWsTicket,
        super(KitchenTicketEventsConnectionState.disconnected) {
    _stateSubscription =
        _client.connectionStates.listen(_handleConnectionState);
  }

  final KitchenTicketEventsClient _client;
  final Future<String> Function() _wsTicketProvider;
  late final StreamSubscription<KitchenTicketEventsConnectionState>
      _stateSubscription;

  Stream<KitchenTicketEvent> get events => _client.events;

  bool _intentionalDisconnect = false;
  bool _connecting = false;
  Timer? _reconnectTimer;
  int _reconnectAttempt = 0;

  /// Capped backoff, not unbounded — a device sitting on a dead network
  /// shouldn't hammer the server every 2 seconds forever, but 30s is still
  /// short enough that reconnecting after the network actually comes back
  /// feels close to immediate to kitchen staff.
  static const List<Duration> _reconnectBackoff = [
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 20),
    Duration(seconds: 30),
  ];

  void _handleConnectionState(final KitchenTicketEventsConnectionState next) {
    state = next;
    if (next == KitchenTicketEventsConnectionState.connected) {
      _reconnectAttempt = 0;
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
      return;
    }
    if (next == KitchenTicketEventsConnectionState.disconnected &&
        !_intentionalDisconnect) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    final delay = _reconnectBackoff[
        _reconnectAttempt.clamp(0, _reconnectBackoff.length - 1)];
    _reconnectAttempt++;
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      if (!mounted || _intentionalDisconnect) return;
      connect();
    });
  }

  /// [_client.connect]'s own failure path already routes through
  /// `connectionStates` as a `disconnected` transition (see
  /// `kitchen_ticket_events_client.dart`), so a failed attempt here
  /// automatically re-triggers [_handleConnectionState] -> [_scheduleReconnect]
  /// without any extra wiring in the catch block below.
  Future<void> connect() async {
    if (_connecting) return;
    _connecting = true;
    _intentionalDisconnect = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString(AppConfig.authTokenKey);
      if (token == null || token.isEmpty) return;

      final ticket = await _wsTicketProvider();
      await _client.connect(
        serverBaseUrl: AppConfig.apiBaseUrl,
        // the stored token stays the "signed in?" check; the socket gets a short-lived ticket
        ticket: ticket,
      );
    } catch (e) {
      debugPrint('Kitchen ticket events connect failed: $e');
      if (mounted &&
          !_intentionalDisconnect &&
          _reconnectTimer == null) {
        _scheduleReconnect();
      }
    } finally {
      _connecting = false;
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
    _reconnectTimer?.cancel();
    unawaited(_stateSubscription.cancel());
    unawaited(_client.dispose());
    super.dispose();
  }
}

final StateNotifierProvider<KitchenTicketEventsNotifier,
        KitchenTicketEventsConnectionState> kitchenTicketEventsProvider =
    StateNotifierProvider<KitchenTicketEventsNotifier,
        KitchenTicketEventsConnectionState>((final Ref ref) {
  final notifier = KitchenTicketEventsNotifier();
  // Connect once authenticated, disconnect on logout — same wiring as
  // ApiService's 401 interceptor -> authProvider.logout().
  ref.listen<bool>(isAuthenticatedProvider, (final previous, final isAuthenticated) {
    if (isAuthenticated) {
      notifier.connect();
    } else {
      notifier.disconnect();
    }
  }, fireImmediately: true);
  return notifier;
});
