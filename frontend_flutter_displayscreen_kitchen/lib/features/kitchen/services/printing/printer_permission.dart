import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

import 'printer_profile.dart';

/// Requests the runtime permission a printer transport needs before it's
/// first used, so `BluetoothPrinterTransport.connect()` doesn't hang or
/// silently fail. Classic Bluetooth SPP is Android-only; other platforms
/// return `false` without invoking `permission_handler`.
Future<bool> ensurePrinterPermission(PrinterTransportType type) async {
  if (type == PrinterTransportType.bluetooth) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    final status = await Permission.bluetoothConnect.request();
    return status.isGranted;
  }
  return true;
}
