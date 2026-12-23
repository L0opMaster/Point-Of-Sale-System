import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/l10n/app_strings.dart';
import '../core/providers/language_provider.dart';
import '../core/providers/main_color_provider.dart';
import '../core/widgets/app_bar_actions.dart';
import '../models/pairing_qr_data.dart';
import '../services/scanner_relay_role.dart';
import 'pairing_qr_scan_screen.dart';

const _serverUrlPrefKey = 'scanner_server_url';

class PhoneScannerScreen extends ConsumerStatefulWidget {
  const PhoneScannerScreen({super.key, this.relay});

  final ScannerRelayClient? relay;

  @override
  ConsumerState<PhoneScannerScreen> createState() => _PhoneScannerScreenState();
}

class _PhoneScannerScreenState extends ConsumerState<PhoneScannerScreen>
    with WidgetsBindingObserver {
  final TextEditingController _serverController = TextEditingController();
  final TextEditingController _sessionController = TextEditingController();
  late final ScannerRelayClient _relay = widget.relay ?? ScannerRelayClient();
  late final bool _ownsRelay = widget.relay == null;

  MobileScannerController? _cameraController;
  bool _torchOn = false;
  StreamSubscription<ScannerRelayMessage>? _messageSubscription;
  StreamSubscription<ScannerRelayConnectionState>? _stateSubscription;

  ScannerRelayConnectionState _connectionState =
      ScannerRelayConnectionState.disconnected;
  String? _statusMessage;
  String? _lastBarcode;
  String? _lastDetectedValue;
  DateTime? _lastDetectedAt;

  /// Capped backoff, not unbounded — same values as the Kitchen Display
  /// app's own retry loop (`kitchen_ticket_events_provider.dart`), mirrored
  /// here and in the POS's `phone_scanner_receiver_button.dart` for the
  /// same reason: a network hiccup or the OS suspending this socket while
  /// the phone is locked/backgrounded shouldn't require the operator to
  /// manually reconnect (previously the only way back was tapping Connect
  /// again, or re-scanning the pairing QR).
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadSavedServerUrl();

    _messageSubscription = _relay.messages.listen(_handleRelayMessage);
    _stateSubscription = _relay.connectionStates.listen((state) {
      if (state == ScannerRelayConnectionState.connected) {
        _reconnectAttempt = 0;
        _reconnectTimer?.cancel();
        _reconnectTimer = null;
        _ensureCameraController();
      } else if (state == ScannerRelayConnectionState.disconnected) {
        if (_intentionalDisconnect) {
          _disposeCameraController();
        } else {
          _scheduleReconnect();
        }
      }
      if (mounted) {
        setState(() {
          // Keep the camera screen visible while auto-reconnecting on transient drops.
          _connectionState = (state == ScannerRelayConnectionState.disconnected &&
                  !_intentionalDisconnect)
              ? ScannerRelayConnectionState.connecting
              : state;
        });
      }
    });
  }

  Future<void> _loadSavedServerUrl() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_serverUrlPrefKey);
    if (!mounted || saved == null || saved.isEmpty) return;
    if (_serverController.text.isEmpty) {
      _serverController.text = saved;
    }
  }

  MobileScannerController _ensureCameraController() {
    return _cameraController ??= MobileScannerController(
      facing: CameraFacing.back,
      detectionSpeed: DetectionSpeed.normal,
      detectionTimeoutMs: 700,
      autoZoom: true,
      formats: const <BarcodeFormat>[
        BarcodeFormat.code128,
        BarcodeFormat.code39,
        BarcodeFormat.code93,
        BarcodeFormat.codabar,
        BarcodeFormat.ean13,
        BarcodeFormat.ean8,
        BarcodeFormat.itf14,
        BarcodeFormat.upcA,
        BarcodeFormat.upcE,
      ],
    );
  }

  void _disposeCameraController() {
    final ctrl = _cameraController;
    _cameraController = null;
    _torchOn = false;
    if (ctrl != null) {
      unawaited(ctrl.dispose());
    }
  }

  /// Manual retry for app resume, and the fallback path
  /// [_scheduleReconnect] schedules on a timer — reconnects only if a
  /// session was actually established before (not the very first,
  /// never-connected state) and isn't already connected/connecting, so
  /// resume firing while a backoff timer is also pending can't pile up
  /// duplicate sockets. Reuses the same server/session values the operator
  /// already entered — a fresh session code would need re-scanning the
  /// pairing QR, which isn't necessary here since the backend room is
  /// still keyed by the original code.
  Future<void> _reconnectIfNeeded() async {
    if (_intentionalDisconnect) return;
    if (_relay.state != ScannerRelayConnectionState.disconnected) return;
    final String serverUrl = _serverController.text.trim();
    final String sessionCode = _sessionController.text.trim().toUpperCase();
    if (!RegExp(r'^[A-Z2-9]{8}$').hasMatch(sessionCode)) return;
    try {
      await _relay.connect(
        serverBaseUrl: serverUrl,
        sessionCode: sessionCode,
        role: ScannerRelayRole.scanner,
      );
    } catch (e) {
      final String lower = e.toString().toLowerCase();
      if (lower.contains('403') ||
          lower.contains('429') ||
          lower.contains('policy')) {
        _intentionalDisconnect = true;
        _reconnectTimer?.cancel();
        _reconnectTimer = null;
        _disposeCameraController();
        if (mounted) {
          final AppStrings strings = AppStrings(ref.read(appLanguageProvider));
          setState(() {
            _connectionState = ScannerRelayConnectionState.disconnected;
            _statusMessage = strings.posEndedSession;
          });
        }
      }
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
    if (lifecycleState == AppLifecycleState.resumed && !_intentionalDisconnect) {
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
    _serverController.dispose();
    _sessionController.dispose();
    unawaited(_messageSubscription?.cancel());
    unawaited(_stateSubscription?.cancel());
    _disposeCameraController();
    if (_ownsRelay) {
      unawaited(_relay.dispose());
    }
    super.dispose();
  }

  Future<void> _connect() async {
    final AppStrings strings = AppStrings(ref.read(appLanguageProvider));
    final String serverUrl = _serverController.text.trim();
    final String sessionCode = _sessionController.text.trim().toUpperCase();

    if (serverUrl.isEmpty) {
      setState(() {
        _statusMessage = strings.enterServerUrl;
      });
      return;
    }

    if (!RegExp(r'^[A-Z2-9]{8}$').hasMatch(sessionCode)) {
      setState(() {
        _statusMessage = strings.enterSessionCode;
      });
      return;
    }

    setState(() {
      _statusMessage = null;
    });
    _intentionalDisconnect = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _reconnectAttempt = 0;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_serverUrlPrefKey, serverUrl);
    if (!mounted) return;

    try {
      await _relay.connect(
        serverBaseUrl: serverUrl,
        sessionCode: sessionCode,
        role: ScannerRelayRole.scanner,
      );
      if (_relay.state == ScannerRelayConnectionState.connected) {
        _intentionalDisconnect = false;
      }
    } on FormatException catch (error) {
      if (mounted) {
        setState(() {
          _statusMessage = error.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _statusMessage = strings.connectFailed;
        });
      }
    }
  }

  Future<void> _scanQrToConnect() async {
    final PairingQrData? data = await Navigator.of(context).push<PairingQrData>(
      MaterialPageRoute<PairingQrData>(
        builder: (_) =>
            const PairingQrScanScreen(expectedType: PairingQrType.phoneScanner),
      ),
    );
    if (data == null || !mounted) {
      return;
    }

    _serverController.text = data.server;
    _sessionController.text = data.sessionCode;
    await _connect();
  }

  Future<void> _disconnect() async {
    final AppStrings strings = AppStrings(ref.read(appLanguageProvider));
    _intentionalDisconnect = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await _relay.disconnect();
    if (mounted) {
      setState(() {
        _statusMessage = strings.disconnectedStatus;
      });
    }
  }

  void _handleRelayMessage(ScannerRelayMessage message) {
    if (!mounted) {
      return;
    }

    final AppStrings strings = AppStrings(ref.read(appLanguageProvider));
    setState(() {
      switch (message.type) {
        case 'ready':
          _statusMessage = strings.readyToScan;
          break;
        case 'barcode_ack':
          _lastBarcode = message.value;
          _statusMessage = '${strings.lastBarcodePrefix}${message.value ?? ''}';
          break;
        case 'pos_disconnected':
          _statusMessage = strings.posEndedSession;
          _intentionalDisconnect = true;
          _reconnectTimer?.cancel();
          _reconnectTimer = null;
          unawaited(_relay.disconnect());
          break;
        case 'rejected':
          _statusMessage = message.message ?? strings.posEndedSession;
          _intentionalDisconnect = true;
          _reconnectTimer?.cancel();
          _reconnectTimer = null;
          _connectionState = ScannerRelayConnectionState.disconnected;
          _disposeCameraController();
          break;
        case 'error':
          _statusMessage = message.message ?? strings.scannerRelayError;
          break;
      }
    });
  }

  void _onDetect(BarcodeCapture capture) {
    if (_connectionState != ScannerRelayConnectionState.connected) {
      return;
    }

    String? value;
    for (final Barcode barcode in capture.barcodes) {
      final String candidate = barcode.rawValue?.trim() ?? '';
      if (candidate.isNotEmpty) {
        value = candidate;
        break;
      }
    }

    if (value == null) {
      return;
    }

    final DateTime now = DateTime.now();
    if (_lastDetectedValue == value &&
        _lastDetectedAt != null &&
        now.difference(_lastDetectedAt!) < const Duration(milliseconds: 1200)) {
      return;
    }

    _lastDetectedValue = value;
    _lastDetectedAt = now;

    _relay.sendBarcode(value);
    HapticFeedback.mediumImpact();

    final String detected = value;
    final AppStrings strings = AppStrings(ref.read(appLanguageProvider));
    setState(() {
      _lastBarcode = detected;
      _statusMessage = strings.barcodeDetected(detected);
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool connected =
        _connectionState == ScannerRelayConnectionState.connected;
    final AppStrings strings = AppStrings(ref.watch(appLanguageProvider));

    return Scaffold(
      appBar: AppBar(
        backgroundColor: ref.watch(mainColorProvider),
        foregroundColor: Colors.white,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipOval(
              child: Image.asset(
                'assets/icons/brand_logo.png',
                width: 28,
                height: 28,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
            const SizedBox(width: 8),
            Text(strings.scannerTitle),
          ],
        ),
        actions: [
          if (connected && _cameraController != null)
            IconButton(
              tooltip: strings.flashlightTooltip,
              icon: Icon(
                _torchOn
                    ? Icons.flashlight_off_outlined
                    : Icons.flashlight_on_outlined,
              ),
              onPressed: () async {
                try {
                  await _cameraController?.toggleTorch();
                  if (mounted) setState(() => _torchOn = !_torchOn);
                } catch (_) {
                  // Device has no torch or camera is not ready.
                }
              },
            ),
          ...buildAppBarActions(
            context: context,
            ref: ref,
            onDisconnect: connected ? _disconnect : null,
          ),
        ],
      ),
      body: connected ? _buildScanner(strings) : _buildConnectionForm(strings),
    );
  }

  Widget _buildConnectionForm(AppStrings strings) {
    final bool connecting =
        _connectionState == ScannerRelayConnectionState.connecting;

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Icon(
            Icons.phone_android,
            size: 64,
            color: ref.watch(mainColorProvider),
          ),
          const SizedBox(height: 16),
          Text(
            strings.connectPrompt,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            strings.connectHint,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: connecting ? null : _scanQrToConnect,
            icon: const Icon(Icons.qr_code_scanner),
            label: Text(strings.scanQrCode),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: Divider(color: Colors.grey.shade300)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  strings.orDivider,
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
              ),
              Expanded(child: Divider(color: Colors.grey.shade300)),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _serverController,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: strings.serverUrlLabel,
              hintText: 'http://192.168.1.10:8081',
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _sessionController,
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
            maxLength: 8,
            inputFormatters: [
              FilteringTextInputFormatter.allow(
                RegExp(r'[A-Za-z2-9]'),
              ),
            ],
            decoration: InputDecoration(
              labelText: strings.sessionCodeLabel,
              hintText: strings.sessionCodeHint,
              border: const OutlineInputBorder(),
            ),
          ),
          if (_statusMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              _statusMessage!,
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: connecting ? null : _connect,
            icon: connecting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.link),
            label: Text(connecting ? strings.connecting : strings.connectToPos),
          ),
        ],
      ),
    );
  }

  Widget _buildScanner(AppStrings strings) {
    final MobileScannerController controller = _ensureCameraController();
    return Stack(
      fit: StackFit.expand,
      children: [
        MobileScanner(
          controller: controller,
          onDetect: _onDetect,
          errorBuilder: (context, error) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                strings.cameraUnavailable,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16),
              ),
            ),
          ),
        ),
        IgnorePointer(
          child: Center(
            child: Container(
              width: (MediaQuery.sizeOf(context).width * 0.82).clamp(220.0, 420.0),
              height: 150,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.greenAccent, width: 3),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 24,
          child: SafeArea(
            top: false,
            child: Card(
              color: Colors.black87,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      (_relay.state != ScannerRelayConnectionState.connected &&
                              !_intentionalDisconnect)
                          ? strings.reconnectingStatus
                          : (_statusMessage ?? strings.readyToScan),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white),
                    ),
                    if (_lastBarcode != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        '${strings.lastBarcodePrefix}$_lastBarcode',
                        style: const TextStyle(
                          color: Colors.greenAccent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
