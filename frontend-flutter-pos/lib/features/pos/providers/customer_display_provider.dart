import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/services/api_service.dart';
import '../models/cart_models.dart';
import '../providers/cart_provider.dart' show CartState;
import '../services/customer_display_relay.dart';
import '../../../core/services/pairing_codes.dart';
import '../../../core/services/ws_ticket.dart';

/// Snapshot of the customer-display pairing/connection status, consumed by
/// the pairing dialog (customer_display_status_button.dart).
class CustomerDisplayStatus {
  const CustomerDisplayStatus({
    this.sessionCode,
    this.connectionState = CustomerDisplayConnectionState.disconnected,
    this.displayConnected = false,
    this.error,
  });

  final String? sessionCode;
  final CustomerDisplayConnectionState connectionState;
  final bool displayConnected;
  final String? error;

  bool get isActive =>
      connectionState == CustomerDisplayConnectionState.connected;

  CustomerDisplayStatus copyWith({
    String? sessionCode,
    bool clearSessionCode = false,
    CustomerDisplayConnectionState? connectionState,
    bool? displayConnected,
    String? error,
    bool clearError = false,
  }) {
    return CustomerDisplayStatus(
      sessionCode: clearSessionCode ? null : sessionCode ?? this.sessionCode,
      connectionState: connectionState ?? this.connectionState,
      displayConnected: displayConnected ?? this.displayConnected,
      error: clearError ? null : error ?? this.error,
    );
  }
}

/// Owns the POS-side relay connection to `/ws/customer-display` and turns
/// cart/checkout events into JSON envelopes for the paired display device.
///
/// Every `broadcast*` method is best-effort: if no display is paired, the
/// message is simply dropped (same spirit as CartNotifier's `_syncService`).
class CustomerDisplayNotifier extends StateNotifier<CustomerDisplayStatus> {
  static const List<Duration> _reconnectBackoff = <Duration>[
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 20),
    Duration(seconds: 30),
  ];

  CustomerDisplayNotifier([this._ref]) : super(const CustomerDisplayStatus()) {
    _messageSubscription = _relay.messages.listen(_handleMessage);
    _stateSubscription = _relay.connectionStates.listen((connectionState) {
      if (!mounted) return;
      state = state.copyWith(connectionState: connectionState);
      if (connectionState == CustomerDisplayConnectionState.connected) {
        _reconnectAttempt = 0;
        _reconnectTimer?.cancel();
        _reconnectTimer = null;
      } else if (connectionState ==
              CustomerDisplayConnectionState.disconnected &&
          !_intentionalDisconnect &&
          state.sessionCode != null) {
        _scheduleReconnect();
      }
    });
  }

  final Ref? _ref;
  final CustomerDisplayRelayClient _relay = CustomerDisplayRelayClient();
  StreamSubscription<CustomerDisplayMessage>? _messageSubscription;
  StreamSubscription<CustomerDisplayConnectionState>? _stateSubscription;
  Timer? _reconnectTimer;
  int _reconnectAttempt = 0;
  bool _intentionalDisconnect = true;
  bool _reconnecting = false;

  void _scheduleReconnect() {
    if (_reconnectTimer?.isActive ?? false) return;
    if (!(_ref?.read(isAuthenticatedProvider) ?? true)) return;
    final delay = _reconnectBackoff[
        _reconnectAttempt.clamp(0, _reconnectBackoff.length - 1)];
    _reconnectAttempt++;
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      if (!mounted || _intentionalDisconnect) return;
      unawaited(_reconnectIfNeeded());
    });
  }

  Future<void> _reconnectIfNeeded() async {
    if (_reconnecting || _intentionalDisconnect) return;
    final code = state.sessionCode;
    if (code == null || !(_ref?.read(isAuthenticatedProvider) ?? true)) return;
    if (_relay.state != CustomerDisplayConnectionState.disconnected) return;
    _reconnecting = true;
    try {
      final ticket = await requestWsTicket(background: true);
      if (!mounted || _intentionalDisconnect || state.sessionCode != code) {
        return;
      }
      await _relay.connect(
        serverBaseUrl: AppConfig.apiBaseUrl,
        sessionCode: code,
        role: CustomerDisplayRole.pos,
        ticket: ticket,
      );
    } catch (e) {
      final lower = e.toString().toLowerCase();
      if (lower.contains('403') ||
          lower.contains('429') ||
          lower.contains('policy')) {
        _intentionalDisconnect = true;
        _reconnectTimer?.cancel();
        _reconnectTimer = null;
        if (mounted) {
          state = const CustomerDisplayStatus(
            error: 'Could not start the display session',
          );
        }
        return;
      }
      if (mounted && !_intentionalDisconnect && _reconnectTimer == null) {
        _scheduleReconnect();
      }
    } finally {
      _reconnecting = false;
    }
  }

  Future<void> startSession() async {
    _intentionalDisconnect = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _reconnectAttempt = 0;
    // The code comes from the server now (it used to be made up here): only a server-issued code opens the relay.
    final String sessionCode;
    try {
      sessionCode = await requestPairingCode('CUSTOMER_DISPLAY');
    } catch (_) {
      if (!mounted) return;
      state = const CustomerDisplayStatus(
        error: 'Could not start the display session',
      );
      return;
    }
    if (!mounted) return;
    state = CustomerDisplayStatus(sessionCode: sessionCode);
    // A fresh pairing session (new QR code) shouldn't hand a newly-joined
    // display a payload left over from whatever the previous session last
    // showed — that display hasn't even connected yet, nothing to catch up
    // on.
    _lastPayload = null;
    _lastPendingPayload = null;

    try {
      final ticket = await requestWsTicket();
      if (!mounted) return;
      await _relay.connect(
        serverBaseUrl: AppConfig.apiBaseUrl,
        sessionCode: sessionCode,
        role: CustomerDisplayRole.pos,
        ticket: ticket,
      );
    } catch (_) {
      if (!mounted) return;
      _intentionalDisconnect = true;
      await _relay.disconnect();
      if (!mounted) return;
      state = const CustomerDisplayStatus(
        error: 'Could not start the display session',
      );
    }
  }

  Future<void> stopSession() async {
    _intentionalDisconnect = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _reconnectAttempt = 0;
    await _relay.disconnect();
    if (!mounted) return;
    _lastPendingPayload = null;
    state = const CustomerDisplayStatus();
  }

  void broadcastCartState(
    CartState cart, {
    required String currencySymbol,
    String? storeType,
  }) {
    _send(<String, dynamic>{
      'type': 'cart_update',
      'orderMode': cart.orderMode.name,
      if (storeType != null) 'storeType': storeType,
      if (cart.tableId != null) 'tableId': cart.tableId,
      'items': cart.items
          .map((CartItem item) {
            final double netLineTotal =
                (item.lineTotal - (item.discountAmount ?? 0) * item.qty)
                    .clamp(0.0, double.infinity);
            return <String, dynamic>{
              'nameEn': item.product.nameEn,
              'nameKm': item.product.nameKm,
              'qty': item.qty,
              'unitPrice': item.unitPrice,
              'lineTotal': netLineTotal,
              if (item.modifierSummaryText.isNotEmpty)
                'modifiers': item.modifierSummaryText,
            };
          })
          .toList(),
      'subtotal': cart.total,
      'taxAmount': cart.taxAmount,
      'discountAmount': cart.discountAmount,
      // The redeemed loyalty reward's cash value and name — a SEPARATE
      // deduction from `discountAmount` above (a plain manual discount);
      // see CartState.loyalty/.finalTotal. Sent unconditionally (0/null
      // when none), same convention as every other field here — the
      // customer display decides whether to show a reward row.
      'loyaltyAmount': cart.loyalty,
      'redeemedRewardNameEn': cart.redeemedRewardNameEn,
      'redeemedRewardNameKm': cart.redeemedRewardNameKm,
      'total': cart.finalTotal,
      'currencySymbol': currencySymbol,
    });
  }

  void broadcastPaymentPending(
    double amountDue, {
    required String currencySymbol,
    // Same fields/meaning as broadcastCartState's — see that method's own
    // comment. Sent unconditionally (0/null when none), same convention
    // as every other field here.
    double loyaltyAmount = 0,
    String? redeemedRewardNameEn,
    String? redeemedRewardNameKm,
  }) {
    _send(<String, dynamic>{
      'type': 'payment_pending',
      'amountDue': amountDue,
      'currencySymbol': currencySymbol,
      'loyaltyAmount': loyaltyAmount,
      'redeemedRewardNameEn': redeemedRewardNameEn,
      'redeemedRewardNameKm': redeemedRewardNameKm,
    });
  }

  void broadcastPaymentSplitUpdate({
    required List<Map<String, dynamic>> splits,
    required double remaining,
    required String currencySymbol,
  }) {
    _send(<String, dynamic>{
      'type': 'payment_split_update',
      'splits': splits,
      'remaining': remaining,
      'currencySymbol': currencySymbol,
    });
  }

  void broadcastPaymentCompleted({
    required String receiptNumber,
    required double total,
    required double amountPaid,
    required double change,
    required String currencySymbol,
  }) {
    _send(<String, dynamic>{
      'type': 'payment_completed',
      'receiptNumber': receiptNumber,
      'total': total,
      'amountPaid': amountPaid,
      'change': change,
      'currencySymbol': currencySymbol,
    });
  }

  void broadcastIdle() {
    _send(const <String, dynamic>{'type': 'idle'});
  }

  /// The last payload handed to [_send] (whichever `broadcast*` method sent
  /// it most recently — cart_update, payment_pending, payment_split_update,
  /// payment_completed, or idle), so a display that (re)connects mid-order
  /// can be caught up immediately below, instead of showing stale/blank
  /// content until the next cart mutation happens to fire. The backend
  /// relay itself keeps no history — see CustomerDisplayWebSocketHandler's
  /// class doc comment ("never parses... the message schema is owned
  /// entirely by the two Flutter apps") — so replaying state on reconnect
  /// is this app's job, same as the POS's own `/ws/qr-orders` catch-up.
  Map<String, dynamic>? _lastPayload;
  Map<String, dynamic>? _lastPendingPayload;

  /// The most recent broadcast payload, win or lose — a display doesn't
  /// need to be paired for `_send` to record it (see that method). Tests
  /// only; production code has no reason to read its own last-sent
  /// message back.
  Map<String, dynamic>? get debugLastPayload => _lastPayload;

  void _send(Map<String, dynamic> payload) {
    final type = payload['type'];
    if (type == 'payment_pending') {
      _lastPendingPayload = payload;
    } else if (type != 'payment_split_update') {
      _lastPendingPayload = null;
    }
    _lastPayload = payload;
    if (!state.isActive) {
      return;
    }
    _relay.sendJson(payload);
  }

  void _handleMessage(CustomerDisplayMessage message) {
    switch (message.type) {
      case 'ready':
        state = state.copyWith(clearError: true);
        break;
      case 'display_connected':
        state = state.copyWith(displayConnected: true, clearError: true);
        unawaited(apiService.post<dynamic>(
          '/api/audit-logs/client-event',
          data: const {
            'sourceApp': 'CUSTOMER_SCREEN',
            'action': 'DEVICE_CONNECTED',
            'entity': 'CUSTOMER_SCREEN',
            'summary': 'Customer display screen paired to POS',
          },
        ).catchError((_) {}));
        final lastPayload = _lastPayload;
        final pendingPayload = _lastPendingPayload;
        if (lastPayload?['type'] == 'payment_split_update' &&
            pendingPayload != null) {
          _relay.sendJson(pendingPayload);
        }
        if (lastPayload != null) {
          _relay.sendJson(lastPayload);
        }
        break;
      case 'display_disconnected':
        state = state.copyWith(displayConnected: false);
        unawaited(apiService.post<dynamic>(
          '/api/audit-logs/client-event',
          data: const {
            'sourceApp': 'CUSTOMER_SCREEN',
            'action': 'DEVICE_DISCONNECTED',
            'entity': 'CUSTOMER_SCREEN',
            'summary': 'Customer display screen disconnected from POS',
          },
        ).catchError((_) {}));
        break;
      case 'error':
        state = state.copyWith(
          error: message.data?['message'] as String? ?? 'Display relay error',
        );
        break;
    }
  }


  @override
  void dispose() {
    _intentionalDisconnect = true;
    _reconnectTimer?.cancel();
    unawaited(_messageSubscription?.cancel());
    unawaited(_stateSubscription?.cancel());
    unawaited(_relay.dispose());
    super.dispose();
  }
}

final StateNotifierProvider<CustomerDisplayNotifier, CustomerDisplayStatus>
    customerDisplayProvider =
    StateNotifierProvider<CustomerDisplayNotifier, CustomerDisplayStatus>(
  (ref) {
    final notifier = CustomerDisplayNotifier(ref);
    ref.listen<bool>(isAuthenticatedProvider, (previous, next) {
      if (previous == true && !next) {
        unawaited(notifier.stopSession());
      }
    });
    return notifier;
  },
);
