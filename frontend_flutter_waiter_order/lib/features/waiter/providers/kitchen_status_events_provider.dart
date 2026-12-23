import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/config/app_config.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/services/api_service.dart';
import '../models/kitchen_status_event.dart';
import '../services/kitchen_status_events_client.dart';
import '../../../core/services/ws_ticket.dart';

/// Owns this app's single `/ws/qr-orders` connection: connects once staff
/// are logged in, disconnects on logout. Modeled on
/// `frontend_flutter_displayscreen_kitchen`'s
/// `kitchen_ticket_events_provider.dart`.
class KitchenStatusEventsNotifier
    extends StateNotifier<KitchenStatusEventsConnectionState>
    with WidgetsBindingObserver {
  KitchenStatusEventsNotifier({
    KitchenStatusEventsClient? client,
    Future<String> Function()? wsTicketProvider,
  })  : _client = client ?? KitchenStatusEventsClient(),
        _wsTicketProvider = wsTicketProvider ?? requestWsTicket,
        super(KitchenStatusEventsConnectionState.disconnected) {
    try {
      WidgetsBinding.instance.addObserver(this);
      _observerAttached = true;
    } catch (_) {}
    _stateSubscription =
        _client.connectionStates.listen(_handleConnectionState);
  }

  static const List<Duration> _reconnectBackoff = [
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 20),
    Duration(seconds: 30),
  ];

  final KitchenStatusEventsClient _client;
  final Future<String> Function() _wsTicketProvider;
  late final StreamSubscription<KitchenStatusEventsConnectionState>
      _stateSubscription;
  Timer? _reconnectTimer;
  int _reconnectAttempt = 0;
  bool _intentionalDisconnect = false;
  bool _connecting = false;
  bool _observerAttached = false;

  Stream<KitchenStatusEvent> get events => _client.events;

  void _handleConnectionState(final KitchenStatusEventsConnectionState next) {
    state = next;
    if (next == KitchenStatusEventsConnectionState.connected) {
      _reconnectAttempt = 0;
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
      return;
    }
    if (next == KitchenStatusEventsConnectionState.disconnected &&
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

  Future<void> connect() async {
    if (_connecting) return;
    _connecting = true;
    _intentionalDisconnect = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || _intentionalDisconnect) return;
      final token = prefs.getString(AppConfig.authTokenKey);
      if (token == null ||
          token.isEmpty ||
          (token.split('.').length == 3 && isJwtExpired(token))) {
        return;
      }

      final ticket = await _wsTicketProvider();
      if (!mounted || _intentionalDisconnect) return;
      await _client.connect(
        serverBaseUrl: AppConfig.apiBaseUrl,
        // the stored token stays the "signed in?" check; the socket gets a short-lived ticket
        ticket: ticket,
      );
      if (_intentionalDisconnect || !mounted) {
        unawaited(_client.disconnect());
      }
    } catch (e) {
      debugPrint('Kitchen status events connect failed: $e');
      if (mounted && !_intentionalDisconnect && _reconnectTimer == null) {
        _scheduleReconnect();
      }
    } finally {
      _connecting = false;
    }
  }

  @override
  void didChangeAppLifecycleState(final AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_intentionalDisconnect &&
        this.state != KitchenStatusEventsConnectionState.connected) {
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
    unawaited(_stateSubscription.cancel());
    unawaited(_client.dispose());
    super.dispose();
  }
}

final StateNotifierProvider<KitchenStatusEventsNotifier,
        KitchenStatusEventsConnectionState> kitchenStatusEventsProvider =
    StateNotifierProvider<KitchenStatusEventsNotifier,
        KitchenStatusEventsConnectionState>((final Ref ref) {
  final notifier = KitchenStatusEventsNotifier(
    wsTicketProvider: () => requestWsTicket(ref.read(apiServiceProvider)),
  );
  // Connect once authenticated, disconnect on logout.
  ref.listen<bool>(isAuthenticatedProvider,
      (final previous, final isAuthenticated) {
    if (isAuthenticated) {
      notifier.connect();
    } else {
      notifier.disconnect();
    }
  }, fireImmediately: true);
  return notifier;
});
