// Raw ESC/POS to a Windows-installed printer through the spooler's RAW
// datatype — no PDF page, so the driver's paper-form length can't add blank
// paper. The real spooler call is Windows-only, so these tests inject a fake.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/printer_profile.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/thermal_printer_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/windows_raw_printer_transport.dart';

void main() {
  group('WindowsRawPrinterTransport', () {
    late List<(String name, Uint8List data, String doc)> jobs;
    late WindowsRawPrinterTransport transport;

    setUp(() {
      jobs = [];
      transport = WindowsRawPrinterTransport('ZKP8008', spool: (n, d, doc) async {
        jobs.add((n, d, doc));
      });
    });

    test('sends the whole byte stream as ONE job to the named printer',
        () async {
      await transport.connect();
      await transport.write([0x1B, 0x40, 0x1D, 0x76, 0x30, 0x1D, 0x56, 0x30]);

      expect(jobs, hasLength(1));
      expect(jobs.single.$1, 'ZKP8008');
      expect(jobs.single.$2,
          [0x1B, 0x40, 0x1D, 0x76, 0x30, 0x1D, 0x56, 0x30]);
    });

    test('each write is its own job, so receipts are never merged', () async {
      await transport.connect();
      await transport.write([1]);
      await transport.write([2]);

      expect(jobs.map((j) => j.$2.single), [1, 2]);
    });

    test('is connected only between connect() and disconnect()', () async {
      expect(transport.isConnected, isFalse);
      await transport.connect();
      expect(transport.isConnected, isTrue);
      await transport.disconnect();
      expect(transport.isConnected, isFalse);
    });

    test('writing before connect() throws and sends nothing', () async {
      await expectLater(transport.write([1]), throwsStateError);
      expect(jobs, isEmpty);
    });

    test('a blank printer name is refused at connect()', () async {
      final blank = WindowsRawPrinterTransport('  ', spool: (_, __, ___) async {});

      await expectLater(blank.connect(), throwsStateError);
    });

    test('a spooler failure reaches the caller', () async {
      final failing = WindowsRawPrinterTransport('ZKP8008',
          spool: (_, __, ___) async => throw StateError('OpenPrinter failed'));
      await failing.connect();

      await expectLater(failing.write([1]), throwsStateError);
    });

    test('drain() returns immediately — there is no connection to wait on',
        () async {
      final stopwatch = Stopwatch()..start();
      await transport.drain();

      expect(stopwatch.elapsedMilliseconds, lessThan(500));
    });
  });

  group('PrinterConfig', () {
    test('keeps the Windows printer name through JSON', () {
      const config = PrinterConfig(
        transportType: PrinterTransportType.windowsRaw,
        paperSize: PrinterPaperSize.mm80,
        windowsPrinterName: 'ZKP8008',
      );

      final restored = PrinterConfig.fromJson(config.toJson());

      expect(restored.transportType, PrinterTransportType.windowsRaw);
      expect(restored.windowsPrinterName, 'ZKP8008');
    });

    test('an old saved config without the field still loads', () {
      final restored = PrinterConfig.fromJson({
        'transportType': 'pdfDriver',
        'paperSize': 'mm80',
      });

      expect(restored.windowsPrinterName, isNull);
      expect(restored.transportType, PrinterTransportType.pdfDriver);
    });
  });

  group('ThermalPrinterService', () {
    test('windowsRaw with no printer chosen fails clearly', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const config = PrinterConfig(
        transportType: PrinterTransportType.windowsRaw,
        paperSize: PrinterPaperSize.mm80,
      );

      await expectLater(
          ThermalPrinterService().printRaw([1], config), throwsStateError);
    });
  });
}
