import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

/// A USB printer seen by the Android USB-Host layer (`UsbPrinterHandler.kt`).
class UsbPrinterDevice {
  const UsbPrinterDevice({
    required this.vendorId,
    required this.productId,
    required this.name,
    required this.hasPermission,
  });

  final int vendorId;
  final int productId;
  final String name;
  final bool hasPermission;

  factory UsbPrinterDevice.fromMap(Map<dynamic, dynamic> m) => UsbPrinterDevice(
        vendorId: (m['vendorId'] as num).toInt(),
        productId: (m['productId'] as num).toInt(),
        name: (m['name'] as String?) ?? 'USB printer',
        hasPermission: m['hasPermission'] == true,
      );

  /// Hex form shown to the user, e.g. `0416:5011`.
  String get idLabel =>
      '${vendorId.toRadixString(16).padLeft(4, '0')}:${productId.toRadixString(16).padLeft(4, '0')}';
}

/// A plug/unplug notification from the OS.
class UsbPrinterEvent {
  const UsbPrinterEvent({required this.attached, required this.device});
  final bool attached;
  final UsbPrinterDevice device;
}

/// Failure reported by the native USB layer; [code] is one of
/// `PERMISSION_DENIED`, `NOT_FOUND`, `OPEN_FAILED`, `WRITE_FAILED`,
/// `NOT_CONNECTED`, `BUSY`.
class UsbPrinterException implements Exception {
  UsbPrinterException(this.code, this.message);
  final String code;
  final String message;

  @override
  String toString() => message;
}

/// Dart side of the Android-only native USB channel. On any other platform
/// [isSupported] is false and the app keeps using the plugin-based path.
class UsbPrinterChannel {
  UsbPrinterChannel._();

  static const _methods = MethodChannel('kaknnea/usb_printer');
  static const _events = EventChannel('kaknnea/usb_printer/events');

  static bool get isSupported => !kIsWeb && Platform.isAndroid;

  static Future<List<UsbPrinterDevice>> list() async {
    final raw = await _methods.invokeListMethod<Map<dynamic, dynamic>>('list');
    return (raw ?? const []).map(UsbPrinterDevice.fromMap).toList();
  }

  /// Opens the printer, showing Android's USB permission dialog if needed.
  /// Null [vendorId]/[productId] match the first printer found.
  static Future<void> connect({int? vendorId, int? productId}) =>
      _guard(() => _methods.invokeMethod<bool>('connect', {
            'vendorId': vendorId,
            'productId': productId,
          }));

  static Future<void> write(List<int> bytes) => _guard(() => _methods
      .invokeMethod<bool>('write', {'bytes': Uint8List.fromList(bytes)}));

  static Future<void> disconnect() =>
      _guard(() => _methods.invokeMethod<bool>('disconnect'));

  /// Emits whenever a USB printer is plugged in or removed.
  static Stream<UsbPrinterEvent> events() =>
      _events.receiveBroadcastStream().map((e) {
        final m = e as Map<dynamic, dynamic>;
        return UsbPrinterEvent(
          attached: m['event'] == 'attached',
          device: UsbPrinterDevice.fromMap(m),
        );
      });

  static Future<void> _guard(Future<bool?> Function() call) async {
    try {
      await call();
    } on PlatformException catch (e) {
      throw UsbPrinterException(e.code, e.message ?? e.code);
    }
  }
}
