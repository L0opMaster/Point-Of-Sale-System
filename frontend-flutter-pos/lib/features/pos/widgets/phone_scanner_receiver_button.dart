import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/lan_address.dart';
import '../../../core/utils/pairing_qr_data.dart';
import '../providers/cart_provider.dart';
import '../services/scanner_relay_role.dart';
import 'pairing_qr_section.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/pairing_codes.dart';
import '../../../core/services/ws_ticket.dart';
import '../../../core/widgets/dialog_header.dart';

class PhoneScannerReceiverButton extends ConsumerStatefulWidget {
  const PhoneScannerReceiverButton({super.key});

  @override
  ConsumerState<PhoneScannerReceiverButton> createState() =>
      _PhoneScannerReceiverButtonState();
}

class _PhoneScannerReceiverButtonState
    extends ConsumerState<PhoneScannerReceiverButton>
    with WidgetsBindingObserver {
  final ScannerRelayClient _relay = ScannerRelayClient();
  final ValueNotifier<_PhoneScannerStatus> _status =
      ValueNotifier(const _PhoneScannerStatus());

  StreamSubscription<ScannerRelayMessage>? _messageSubscription;
  StreamSubscription<ScannerRelayConnectionState>? _stateSubscription;
  String? _sessionCode;

  /// Capped backoff, not unbounded — same values as the Kitchen Display's
  /// own retry loop (`kitchen_ticket_events_provider.dart`).
  static const List<Duration> _reconnectBackoff = [
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 20),
    Duration(seconds: 30),
  ];
  Timer? _reconnectTimer;
  int _reconnectAttempt = 0;
  bool _reconnecting = false;

  /// LAN-reachable server address for the QR payload/manual-entry hint —
  /// `null` while looking it up or when none could be found (see
  /// lan_address.dart). The relay connection itself keeps using
  /// `AppConfig.apiBaseUrl` unchanged; this is display-only. A separate
  /// `ValueNotifier` (rather than folding into `_status`) so the dialog can
  /// rebuild just this section once the async lookup resolves, the same
  /// live-update pattern `_status` already uses for an already-open dialog.
  final ValueNotifier<String?> _lanServerUrl = ValueNotifier<String?>(null);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _messageSubscription = _relay.messages.listen(_handleRelayMessage);
    _stateSubscription = _relay.connectionStates.listen((state) {
      final _PhoneScannerStatus current = _status.value;
      _status.value = current.copyWith(
        relayConnected: state == ScannerRelayConnectionState.connected,
        error: state == ScannerRelayConnectionState.disconnected &&
                _sessionCode != null
            ? current.error
            : null,
      );
      if (mounted) {
        setState(() {});
      }
      // Auto-reconnect on an unintentional drop (network hiccup, mobile
      // OS suspending the socket while backgrounded — see
      // qr_order_events_provider.dart's identical reasoning) as long as
      // the cashier hasn't explicitly stopped the session (`_stopSession`
      // clears `_sessionCode` first). Reuses the *same* session code —
      // generating a new one here would silently break the pairing, since
      // the phone would still be holding the old code and the backend
      // room is keyed by it.
      if (state == ScannerRelayConnectionState.connected) {
        _reconnectAttempt = 0;
        _reconnectTimer?.cancel();
        _reconnectTimer = null;
      } else if (state == ScannerRelayConnectionState.disconnected &&
          _sessionCode != null) {
        _scheduleReconnect();
      }
    });
  }

  /// Manual retry for app resume, and the fallback path
  /// [_scheduleReconnect] schedules on a timer — reconnects only if a
  /// session is still wanted and not already connected/connecting, so
  /// calling this repeatedly (or resume firing while a backoff timer is
  /// also pending) can't pile up duplicate sockets.
  Future<void> _reconnectIfNeeded() async {
    final String? sessionCode = _sessionCode;
    if (sessionCode == null || !mounted || _reconnecting) return;
    if (_relay.state != ScannerRelayConnectionState.disconnected) return;
    _reconnecting = true;
    try {
      final ticket = await requestWsTicket(background: true);
      if (!mounted || _sessionCode != sessionCode) return;
      await _relay.connect(
        serverBaseUrl: AppConfig.apiBaseUrl,
        sessionCode: sessionCode,
        role: ScannerRelayRole.pos,
        ticket: ticket,
      );
    } catch (e) {
      final lower = e.toString().toLowerCase();
      if (lower.contains('403') ||
          lower.contains('429') ||
          lower.contains('policy')) {
        _sessionCode = null;
        _reconnectTimer?.cancel();
        _reconnectTimer = null;
        if (mounted) {
          _status.value = _PhoneScannerStatus(
            error: context.l10n.phoneScannerStartFailed,
          );
          setState(() {});
        }
        return;
      }
      if (mounted && _sessionCode == sessionCode && _reconnectTimer == null) {
        _scheduleReconnect();
      }
    } finally {
      _reconnecting = false;
    }
  }

  void _scheduleReconnect() {
    if (_reconnectTimer?.isActive ?? false) return;
    _reconnectTimer?.cancel();
    final Duration delay = _reconnectBackoff[
        _reconnectAttempt.clamp(0, _reconnectBackoff.length - 1)];
    _reconnectAttempt++;
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      if (!mounted) return;
      unawaited(_reconnectIfNeeded());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycleState) {
    if (lifecycleState == AppLifecycleState.resumed && _sessionCode != null) {
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
      _reconnectAttempt = 0;
      unawaited(_reconnectIfNeeded());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reconnectTimer?.cancel();
    unawaited(_messageSubscription?.cancel());
    unawaited(_stateSubscription?.cancel());
    unawaited(_relay.dispose());
    _status.dispose();
    _lanServerUrl.dispose();
    super.dispose();
  }

  Future<void> _startSession() async {
    if (_sessionCode != null &&
        _relay.state == ScannerRelayConnectionState.connected) {
      return;
    }

    final l10n = context.l10n;
    // The code comes from the server now (it used to be made up here): only a server-issued code opens the relay.
    final String sessionCode;
    try {
      sessionCode = await requestPairingCode('SCANNER');
    } catch (_) {
      if (!mounted) return;
      _status.value = _PhoneScannerStatus(error: l10n.phoneScannerStartFailed);
      setState(() {});
      return;
    }
    if (!mounted) return;
    _sessionCode = sessionCode;
    _status.value = _PhoneScannerStatus(
      message: l10n.phoneScannerConnecting,
    );
    _lanServerUrl.value = null;
    unawaited(
      resolvePairingServerUrl(AppConfig.apiBaseUrl).then((String? url) {
        if (mounted) _lanServerUrl.value = url;
      }),
    );

    try {
      await _relay.connect(
        serverBaseUrl: AppConfig.apiBaseUrl,
        sessionCode: sessionCode,
        role: ScannerRelayRole.pos,
        ticket: await requestWsTicket(),
      );
      _status.value = _PhoneScannerStatus(
        relayConnected: true,
        message: l10n.phoneScannerWaiting,
      );
    } catch (_) {
      _status.value = _PhoneScannerStatus(
        error: l10n.phoneScannerStartFailed,
      );
    }

    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _stopSession({String? message}) async {
    _sessionCode = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _lanServerUrl.value = null;

    _status.value = _PhoneScannerStatus(
      message: message ?? context.l10n.phoneScannerStopped,
    );

    if (mounted) {
      setState(() {});
    }

    await _relay.disconnect();
  }

  Future<void> _openSessionDialog() async {
    await _startSession();
    if (!mounted) {
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return HeaderedAlertDialog(
          icon: Icons.phone_android,
          title: Text(dialogContext.l10n.phoneScannerDialogTitle),
          // QR section can push content past the screen height on shorter
          // Android phones. AlertDialog's own `scrollable: true` also
          // wraps content in an IntrinsicWidth alongside the actions row,
          // which crashes ("LayoutBuilder does not support returning
          // intrinsic dimensions") because QrImageView uses a LayoutBuilder
          // internally — so the content scrolls itself here instead.
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: ValueListenableBuilder<_PhoneScannerStatus>(
                valueListenable: _status,
                builder: (context, status, _) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(context.l10n.phoneScannerInstructions),
                      const SizedBox(height: 16),
                      ValueListenableBuilder<String?>(
                        valueListenable: _lanServerUrl,
                        builder: (context, lanServerUrl, _) {
                          return PairingQrSection(
                            scanLabel: context.l10n.phoneScannerScanQrLabel,
                            orManualLabel:
                                context.l10n.phoneScannerOrManualLabel,
                            serverLabel: lanServerUrl == null
                                ? null
                                : context.l10n
                                    .phoneScannerServerLabel(lanServerUrl),
                            unavailableMessage:
                                context.l10n.phoneScannerQrUnavailable,
                            qrData:
                                (lanServerUrl == null || _sessionCode == null)
                                    ? null
                                    : PairingQrData(
                                        type: PairingQrType.phoneScanner,
                                        server: lanServerUrl,
                                        sessionCode: _sessionCode!,
                                      ).encode(),
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                      SelectableText(
                        _sessionCode ?? context.l10n.phoneScannerUnavailable,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 4,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: _sessionCode == null
                            ? null
                            : () {
                                Clipboard.setData(
                                  ClipboardData(text: _sessionCode!),
                                );
                              },
                        icon: const Icon(Icons.copy),
                        label: Text(context.l10n.phoneScannerCopyCode),
                      ),
                      const SizedBox(height: 12),
                      _StatusLine(status: status),
                      const SizedBox(height: 12),
                      Text(
                        context.l10n.phoneScannerExampleUrl,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();

                unawaited(
                  _stopSession(
                    message: dialogContext.l10n.phoneScannerStopped,
                  ),
                );
              },
              child: Text(dialogContext.l10n.phoneScannerStopSession),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(dialogContext.l10n.phoneScannerKeepRunning),
            ),
          ],
        );
      },
    );
  }

  Future<void> _handleRelayMessage(
    ScannerRelayMessage message,
  ) async {
    if (!mounted) {
      return;
    }

    switch (message.type) {
      case 'ready':
        _status.value = _PhoneScannerStatus(
          relayConnected: true,
          message: context.l10n.phoneScannerWaiting,
        );
        break;
      case 'scanner_connected':
        _status.value = _PhoneScannerStatus(
          relayConnected: true,
          phoneConnected: true,
          message: context.l10n.phoneScannerPhoneReady,
        );
        unawaited(ref.read(apiServiceProvider).post<dynamic>(
          '/api/audit-logs/client-event',
          data: const {
            'sourceApp': 'BARCODE_SCANNER',
            'action': 'DEVICE_CONNECTED',
            'entity': 'BARCODE_SCANNER',
            'summary': 'Phone barcode scanner paired to POS',
          },
        ).catchError((_) {}));
        break;
      case 'scanner_disconnected':
        unawaited(ref.read(apiServiceProvider).post<dynamic>(
          '/api/audit-logs/client-event',
          data: const {
            'sourceApp': 'BARCODE_SCANNER',
            'action': 'DEVICE_DISCONNECTED',
            'entity': 'BARCODE_SCANNER',
            'summary': 'Phone barcode scanner disconnected from POS',
          },
        ).catchError((_) {}));
        // Keep the POS socket & sessionCode open so transient drops on the phone can reconnect cleanly.
        _status.value = _PhoneScannerStatus(
          relayConnected: _relay.state == ScannerRelayConnectionState.connected,
          phoneConnected: false,
          message: context.l10n.phoneScannerPhoneDisconnected,
        );
        return;
      case 'barcode':
        final String barcode = message.value?.trim() ?? '';
        if (barcode.isEmpty) {
          return;
        }

        final BarcodeAddResult result =
            await ref.read(cartProvider.notifier).addProductByBarcode(barcode);

        if (!mounted) {
          return;
        }

        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text(result.message),
            backgroundColor: result.added ? Colors.green : Colors.red,
            duration: const Duration(milliseconds: 1200),
          ));

        _status.value = _status.value.copyWith(
          phoneConnected: true,
          message: result.message,
        );
        break;
      case 'error':
        _status.value = _status.value.copyWith(
          error: message.message ?? context.l10n.phoneScannerRelayError,
        );
        break;
    }

    if (mounted) {
      setState(() {});
    }
  }


  @override
  Widget build(BuildContext context) {
    final bool phoneConnected = _status.value.phoneConnected;

    return IconButton(
      key: const Key('phone_scanner_button'),
      tooltip: phoneConnected
          ? context.l10n.phoneScannerConnectedTooltip
          : context.l10n.phoneScannerConnectTooltip,
      icon: Icon(
        phoneConnected ? Icons.phonelink_ring : Icons.phonelink_setup,
        color: phoneConnected ? Colors.green : null,
      ),
      onPressed: _openSessionDialog,
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.status});

  final _PhoneScannerStatus status;

  @override
  Widget build(BuildContext context) {
    final bool ready = status.relayConnected && status.phoneConnected;
    final Color color = status.error != null
        ? Colors.red
        : ready
            ? Colors.green
            : Colors.orange;

    return Row(
      children: [
        Icon(
          ready ? Icons.check_circle : Icons.info_outline,
          color: color,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            status.error ??
                status.message ??
                context.l10n.phoneScannerSessionStoppedStatus,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _PhoneScannerStatus {
  const _PhoneScannerStatus({
    this.relayConnected = false,
    this.phoneConnected = false,
    this.message,
    this.error,
  });

  final bool relayConnected;
  final bool phoneConnected;
  final String? message;
  final String? error;

  _PhoneScannerStatus copyWith({
    bool? relayConnected,
    bool? phoneConnected,
    String? message,
    String? error,
  }) {
    return _PhoneScannerStatus(
      relayConnected: relayConnected ?? this.relayConnected,
      phoneConnected: phoneConnected ?? this.phoneConnected,
      message: message ?? this.message,
      error: error,
    );
  }
}
