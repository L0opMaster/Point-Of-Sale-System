import 'package:permission_handler/permission_handler.dart';

import 'printer_profile.dart';

/// Requests the runtime permission a printer transport needs before it's
/// first used, so `BluetoothPrinterTransport.connect()` doesn't hang or
/// silently fail.
///
/// Ported from `frontend-flutter-pos`'s `printer_permission.dart` — see that
/// file's doc comment for the full Android 12+/iOS rationale. USB has no
/// comparable app-level runtime permission to request ahead of time, so it's
/// a pass-through returning `true`.
Future<bool> ensurePrinterPermission(PrinterTransportType type) async {
  if (type == PrinterTransportType.bluetooth) {
    final status = await Permission.bluetoothConnect.request();
    return status.isGranted;
  }
  return true;
}
