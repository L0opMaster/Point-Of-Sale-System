import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/providers/main_color_provider.dart';
import '../../../core/utils/pairing_qr_data.dart';

/// Full-screen QR scanner for pairing this device to a POS register.
///
/// Ported from `frontend-flutter-pos/lib/features/pos/screens/
/// pairing_qr_scan_screen.dart` — this app has no l10n setup (see
/// `connect_screen.dart`, which uses plain hardcoded strings throughout),
/// so this copy inlines the same English text instead of adding l10n
/// infrastructure just for one screen.
///
/// Pops with a decoded, type-checked [PairingQrData] on success, or `null`
/// if the user backs out. An unparseable or wrong-type QR code (e.g. a
/// Phone Scanner pairing code) is handled here with an inline banner —
/// the camera keeps running so the user can try again — rather than
/// popping an error back to [ConnectScreen].
class PairingQrScanScreen extends ConsumerStatefulWidget {
  const PairingQrScanScreen({super.key, required this.expectedType});

  final PairingQrType expectedType;

  @override
  ConsumerState<PairingQrScanScreen> createState() => _PairingQrScanScreenState();
}

class _PairingQrScanScreenState extends ConsumerState<PairingQrScanScreen> {
  late final MobileScannerController _cameraController;
  String? _error;
  String? _lastRawValue;
  DateTime? _lastDetectedAt;
  bool _handled = false;
  bool _torchOn = false;

  @override
  void initState() {
    super.initState();
    _cameraController = MobileScannerController(
      facing: CameraFacing.back,
      detectionSpeed: DetectionSpeed.normal,
      detectionTimeoutMs: 700,
      formats: const <BarcodeFormat>[BarcodeFormat.qrCode],
    );
  }

  @override
  void dispose() {
    unawaited(_cameraController.dispose());
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    String? raw;
    for (final Barcode barcode in capture.barcodes) {
      final String candidate = barcode.rawValue?.trim() ?? '';
      if (candidate.isNotEmpty) {
        raw = candidate;
        break;
      }
    }
    if (raw == null) return;

    final DateTime now = DateTime.now();
    if (_lastRawValue == raw &&
        _lastDetectedAt != null &&
        now.difference(_lastDetectedAt!) < const Duration(milliseconds: 1200)) {
      return;
    }
    _lastRawValue = raw;
    _lastDetectedAt = now;

    if (_handled) return;
    final AppStrings strings = AppStrings(ref.read(appLanguageProvider));
    final PairingQrData? data = PairingQrData.decode(raw);
    if (data == null) {
      setState(() => _error = strings.invalidPairingQr);
      return;
    }
    if (data.type != widget.expectedType) {
      setState(() {
        _error = strings.wrongPairingQrType(
          _typeLabel(strings, data.type),
          _typeLabel(strings, widget.expectedType),
        );
      });
      return;
    }

    _handled = true;
    Navigator.of(context).pop(data);
  }

  String _typeLabel(AppStrings strings, PairingQrType type) {
    switch (type) {
      case PairingQrType.phoneScanner:
        return strings.qrTypePhoneScanner;
      case PairingQrType.customerDisplay:
        return strings.qrTypeCustomerDisplay;
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = AppStrings(ref.watch(appLanguageProvider));
    final double reticleSize =
        (MediaQuery.sizeOf(context).shortestSide * 0.65).clamp(180.0, 320.0);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: ref.watch(mainColorProvider),
        foregroundColor: Colors.white,
        title: Text(strings.scanPairingQrTitle),
        actions: [
          IconButton(
            tooltip: strings.flashlightTooltip,
            icon: Icon(
              _torchOn
                  ? Icons.flashlight_off_outlined
                  : Icons.flashlight_on_outlined,
            ),
            onPressed: () async {
              try {
                await _cameraController.toggleTorch();
                if (mounted) setState(() => _torchOn = !_torchOn);
              } catch (_) {
                // Device has no torch or camera is not ready.
              }
            },
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _cameraController,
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
                width: reticleSize,
                height: reticleSize,
                decoration: BoxDecoration(
                  border: Border.all(
                    color: _error != null ? Colors.redAccent : Colors.greenAccent,
                    width: 3,
                  ),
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
                  child: Text(
                    _error ?? strings.pointCameraAtQr,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _error != null ? Colors.redAccent : Colors.white,
                      fontWeight: _error != null ? FontWeight.w700 : FontWeight.normal,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
