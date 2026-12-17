import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

import 'printer_platform_support.dart';
import 'printer_profile.dart';
import 'printer_transport.dart';

/// Sends raw ESC/POS bytes over a paired Bluetooth (classic) connection —
/// the common transport for handheld/mini and 58mm/80mm thermal printers.
class BluetoothPrinterTransport extends PrinterTransport {
  BluetoothPrinterTransport(this.macAddress);

  final String macAddress;
  bool _connected = false;

  @override
  bool get isConnected => _connected;

  @override
  Future<void> connect() async {
    ensurePrinterTransportSupported(PrinterTransportType.bluetooth);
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
    // Deliberately NOT [writePaced]: `print_bluetooth_thermal`'s Android
    // implementation prepends a spurious extra byte (a literal "\n") to the
    // front of every `writeBytes` call it receives (see
    // `PrintBluetoothThermalPlugin.kt`, the `"writebytes"` branch — it seeds
    // `bytes` with `"\n".toByteArray()` before appending the real payload).
    // Calling it once per paced chunk therefore injects one stray byte into
    // the raw `GS v 0` raster stream at every chunk boundary, shifting row
    // byte-alignment for everything after the first chunk — this is what
    // produced garbled/shifted receipts below the first ~4KB, independent of
    // how carefully [writePaced]'s chunk boundaries are row-aligned upstream
    // of this call. The plugin's own native code already splits the payload
    // into 16KB pieces with a blocking `OutputStream.write`+`flush()` per
    // piece internally — real socket backpressure, not app-level pacing — so
    // a single call here gets buffer-safe writes without repeatedly
    // corrupting the stream.
    final ok = await PrintBluetoothThermal.writeBytes(bytes);
    if (!ok) {
      throw StateError('Failed to write to Bluetooth printer');
    }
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
  /// Empty where Bluetooth printing is not supported (Windows): the plugin has no implementation there.
  static Future<List<BluetoothInfo>> pairedDevices() async {
    if (!isPrinterTransportSupported(PrinterTransportType.bluetooth)) return const [];
    return PrintBluetoothThermal.pairedBluetooths;
  }
}
