import 'printer_transport.dart';
import 'usb_printer_channel.dart';

/// Sends raw ESC/POS bytes to a thermal printer plugged into the phone/tablet
/// over a USB-OTG cable (Android only — see `UsbPrinterHandler.kt`).
///
/// Each print job is connect → write → disconnect, so a printer replugged
/// between jobs is found again on the next connect. The USB permission grant
/// survives replugs when the user ticks "use by default" in Android's prompt.
class UsbPrinterTransport extends PrinterTransport {
  UsbPrinterTransport({this.vendorId, this.productId});

  final int? vendorId;
  final int? productId;

  bool _connected = false;

  @override
  bool get isConnected => _connected;

  @override
  Future<void> connect() async {
    if (!UsbPrinterChannel.isSupported) {
      throw StateError('USB printing is only available on Android');
    }
    await UsbPrinterChannel.connect(vendorId: vendorId, productId: productId);
    _connected = true;
  }

  @override
  Future<void> write(List<int> bytes) async {
    if (!_connected) {
      throw StateError('USB printer is not connected');
    }
    await writePaced(bytes, UsbPrinterChannel.write);
  }

  @override
  Future<void> disconnect() async {
    if (!_connected) return;
    await drain();
    _connected = false;
    await UsbPrinterChannel.disconnect();
  }
}
