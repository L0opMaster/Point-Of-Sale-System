import 'package:flutter_pos_printer_platform_image_3/flutter_pos_printer_platform_image_3.dart';

import 'printer_transport.dart';
import 'usb_printer_channel.dart';

/// Sends raw ESC/POS bytes over USB — used for printers wired directly to the
/// till (Android USB-OTG and Windows).
///
/// On Android this uses the app's own USB-Host layer (`UsbPrinterHandler.kt`,
/// via [UsbPrinterChannel]) because `flutter_pos_printer_platform_image_3`
/// cannot register on Android 13+ (its native `registerReceiver()` call omits
/// the required export flag, so its channel never comes up). On other
/// platforms (Windows) the plugin is still used.
///
/// Each print job is connect → write → disconnect, so a printer that was
/// replugged between jobs is simply found again on the next connect; the
/// Android permission grant survives replugs when the user ticks "use by
/// default" (see the USB_DEVICE_ATTACHED filter in AndroidManifest.xml).
class UsbPrinterTransport extends PrinterTransport {
  UsbPrinterTransport({this.vendorId, this.productId, this.name});

  final String? vendorId;
  final String? productId;
  final String? name;

  bool _connected = false;

  @override
  bool get isConnected => _connected;

  @override
  Future<void> connect() async {
    if (UsbPrinterChannel.isSupported) {
      await UsbPrinterChannel.connect(
        vendorId: int.tryParse(vendorId ?? ''),
        productId: int.tryParse(productId ?? ''),
      );
      _connected = true;
      return;
    }
    _connected = await PrinterManager.instance.connect(
      type: PrinterType.usb,
      model: UsbPrinterInput(
        name: name,
        vendorId: vendorId,
        productId: productId,
      ),
    );
    if (!_connected) {
      throw StateError('Could not connect to USB printer');
    }
  }

  @override
  Future<void> write(List<int> bytes) async {
    if (!_connected) {
      throw StateError('USB printer is not connected');
    }
    if (UsbPrinterChannel.isSupported) {
      await writePaced(bytes, UsbPrinterChannel.write);
      return;
    }
    await writePaced(bytes, (chunk) async {
      final ok = await PrinterManager.instance
          .send(type: PrinterType.usb, bytes: chunk);
      if (!ok) {
        throw StateError('Failed to write to USB printer');
      }
    });
  }

  @override
  Future<void> disconnect() async {
    if (!_connected) return;
    await drain();
    _connected = false;
    if (UsbPrinterChannel.isSupported) {
      await UsbPrinterChannel.disconnect();
    } else {
      await PrinterManager.instance.disconnect(type: PrinterType.usb);
    }
  }

  /// Discovers connected USB printers via the plugin (Windows only — Android
  /// uses [UsbPrinterChannel.list]).
  static Stream<PrinterDevice> discover() =>
      PrinterManager.instance.discovery(type: PrinterType.usb);
}
