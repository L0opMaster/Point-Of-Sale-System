import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/bluetooth_printer_transport.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/printer_permission.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/printer_platform_support.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/printer_profile.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/thermal_printer_service.dart';

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('transport support by platform', () {
    test('Windows: Bluetooth is unsupported, everything else (incl. the Windows printer) is supported', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(isPrinterTransportSupported(PrinterTransportType.bluetooth), isFalse);
      expect(isPrinterTransportSupported(PrinterTransportType.windowsRaw), isTrue);
      expect(isPrinterTransportSupported(PrinterTransportType.usb), isTrue);
      expect(isPrinterTransportSupported(PrinterTransportType.network), isTrue);
      expect(isPrinterTransportSupported(PrinterTransportType.pdfDriver), isTrue);
    });

    test('Android: Bluetooth stays supported', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(isPrinterTransportSupported(PrinterTransportType.bluetooth), isTrue);
      expect(isPrinterTransportSupported(PrinterTransportType.usb), isTrue);
      expect(isPrinterTransportSupported(PrinterTransportType.network), isTrue);
    });

    test('the message names the problem and the alternatives', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(
        () => ensurePrinterTransportSupported(PrinterTransportType.bluetooth),
        throwsA(isA<PrinterUnsupportedException>().having((e) => e.toString(), 'message',
            'Bluetooth printing is not supported on Windows. Please use Windows printer, Network or USB.')),
      );
    });
  });

  group('Bluetooth on Windows never reaches the plugin', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.windows);

    test('printRaw (X/Z report thermal) fails with the clear exception, not MissingPluginException', () async {
      const config = PrinterConfig(
        transportType: PrinterTransportType.bluetooth,
        paperSize: PrinterPaperSize.mm80,
        bluetoothAddress: 'AA:BB:CC:DD:EE:FF',
      );
      await expectLater(
        ThermalPrinterService().printRaw([0x1B, 0x40], config),
        throwsA(isA<PrinterUnsupportedException>()),
      );
    });

    test('the transport itself refuses to connect', () async {
      await expectLater(BluetoothPrinterTransport('AA:BB:CC:DD:EE:FF').connect(), throwsA(isA<PrinterUnsupportedException>()));
    });

    test('no paired devices are listed and no permission is requested', () async {
      expect(await BluetoothPrinterTransport.pairedDevices(), isEmpty);
      expect(await ensurePrinterPermission(PrinterTransportType.bluetooth), isFalse);
    });
  });
}
