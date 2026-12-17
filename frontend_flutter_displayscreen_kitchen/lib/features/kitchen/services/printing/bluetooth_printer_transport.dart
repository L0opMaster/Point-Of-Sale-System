import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

import 'printer_transport.dart';

/// Sends raw ESC/POS bytes over a paired Bluetooth (classic) connection —
/// the common transport for handheld/mini and 58mm/80mm thermal printers.
///
/// Ported verbatim from `frontend-flutter-pos`'s
/// `bluetooth_printer_transport.dart`.
class BluetoothPrinterTransport extends PrinterTransport {
  BluetoothPrinterTransport(this.macAddress);

  final String macAddress;
  bool _connected = false;

  @override
  bool get isConnected => _connected;

  @override
  Future<void> connect() async {
    _connected =
        await PrintBluetoothThermal.connect(macPrinterAddress: macAddress);
    if (!_connected) {
      throw StateError('Could not connect to Bluetooth printer $macAddress');
    }
  }

  @override
  Future<void> write(List<int> bytes) async {
    if (!_connected) {
      throw StateError('Bluetooth printer is not connected');
    }
    await writePaced(bytes, (chunk) async {
      final ok = await PrintBluetoothThermal.writeBytes(chunk);
      if (!ok) {
        throw StateError('Failed to write to Bluetooth printer');
      }
    });
  }

  @override
  Future<void> disconnect() async {
    if (!_connected) return;
    // Let the printer drain its (small) SPP receive buffer before dropping
    // the link — see [PrinterTransport.drain].
    await drain();
    await PrintBluetoothThermal.disconnect;
    _connected = false;
  }

  /// Paired devices the user can pick from in Settings.
  static Future<List<BluetoothInfo>> pairedDevices() =>
      PrintBluetoothThermal.pairedBluetooths;
}
