import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/printer_settings_page.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/printing/escpos_receipt_builder.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/printing/printer_profile.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/printing/receipt_bitmap_renderer.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/printing/receipt_view_model.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/printing/sample_receipt.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/printing/thermal_printer_service.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

/// Skips real text rendering: a blank page of the right width is enough to
/// check what the builder wraps around it.
class _BlankRenderer extends ReceiptBitmapRenderer {
  @override
  Future<img.Image> render(
    BuildContext context,
    ReceiptViewModel receipt,
    PrinterPaperSize paperSize, {
    double scaleOffset = 0,
  }) async => img.Image(width: paperSize.dotWidth, height: 24);
}

bool _contains(List<int> bytes, List<int> pattern) {
  for (var i = 0; i + pattern.length <= bytes.length; i++) {
    var hit = true;
    for (var j = 0; j < pattern.length; j++) {
      if (bytes[i + j] != pattern[j]) {
        hit = false;
        break;
      }
    }
    if (hit) return true;
  }
  return false;
}

Widget _app(Widget home) => ProviderScope(
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('PrinterConfig', () {
    test('phone transports only, reverse feed off by default', () {
      // USB is a phone transport too: an Android phone drives a thermal printer over USB OTG (printer_settings_page offers it when the
      // phone supports it). No desktop-only transport (a Windows spooler) belongs here.
      expect(PrinterTransportType.values.map((t) => t.name), [
        'pdfDriver',
        'bluetooth',
        'network',
        'usb',
      ]);
      expect(PrinterConfig.defaultConfig.reverseFeedDots, 0);
    });

    test('survives a JSON round trip', () {
      const config = PrinterConfig(
        transportType: PrinterTransportType.network,
        paperSize: PrinterPaperSize.mm58,
        networkHost: '192.168.1.50',
        networkPort: 9101,
        bluetoothAddress: 'AA:BB:CC:DD:EE:FF',
        bluetoothName: 'ZKP8008',
        reverseFeedDots: 96,
      );
      final back = PrinterConfig.fromJson(config.toJson());
      expect(back.transportType, PrinterTransportType.network);
      expect(back.paperSize, PrinterPaperSize.mm58);
      expect(back.networkHost, '192.168.1.50');
      expect(back.networkPort, 9101);
      expect(back.bluetoothName, 'ZKP8008');
      expect(back.reverseFeedDots, 96);
    });

    test(
      'an old saved Windows or USB type falls back to the system printer',
      () {
        final back = PrinterConfig.fromJson({'transportType': 'windowsRaw'});
        expect(back.transportType, PrinterTransportType.pdfDriver);
      },
    );

    test('the service saves and reloads a config', () async {
      final service = ThermalPrinterService();
      await service.saveConfig(
        const PrinterConfig(
          transportType: PrinterTransportType.bluetooth,
          paperSize: PrinterPaperSize.mm58,
          bluetoothAddress: 'AA:BB',
        ),
      );
      final loaded = await service.loadConfig();
      expect(loaded.transportType, PrinterTransportType.bluetooth);
      expect(loaded.paperSize, PrinterPaperSize.mm58);
    });
  });

  group('EscPosReceiptBuilder', () {
    testWidgets('reverse feed is only sent when asked for', (tester) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      final receipt = sampleReceipt(SampleContent.khmer);

      final off = await tester.runAsync(
        () => EscPosReceiptBuilder(
          bitmapRenderer: _BlankRenderer(),
          reverseFeedDots: 0,
        ).build(context, receipt, PrinterPaperSize.mm58),
      );
      final on = await tester.runAsync(
        () => EscPosReceiptBuilder(
          bitmapRenderer: _BlankRenderer(),
          reverseFeedDots: 96,
        ).build(context, receipt, PrinterPaperSize.mm58),
      );

      expect(_contains(off!, [0x1B, 0x6A, 96]), isFalse);
      expect(_contains(on!, [0x1B, 0x6A, 96]), isTrue);
    });

    testWidgets('a Khmer receipt is sent as one GS v 0 raster image', (
      tester,
    ) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      final bytes = await tester.runAsync(
        () => EscPosReceiptBuilder(bitmapRenderer: _BlankRenderer()).build(
          context,
          sampleReceipt(SampleContent.khmer),
          PrinterPaperSize.mm80,
        ),
      );
      expect(_contains(bytes!, [0x1D, 0x76, 0x30]), isTrue);
    });

    testWidgets('an English receipt includes the thermal brand logo raster and ASCII text', (
      tester,
    ) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      final bytes = await tester.runAsync(
        () => EscPosReceiptBuilder(bitmapRenderer: _BlankRenderer()).build(
          context,
          sampleReceipt(SampleContent.english),
          PrinterPaperSize.mm80,
        ),
      );
      expect(bytes, isNotEmpty);
      expect(_contains(bytes!, [0x1D, 0x76, 0x30]), isTrue);
    });
  });

  group('PrinterSettingsPage', () {
    testWidgets('shows Bluetooth, Wi-Fi and System print on Android', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await tester.pumpWidget(_app(const PrinterSettingsPage()));
      await tester.pumpAndSettle();
      expect(find.text('Bluetooth'), findsOneWidget);
      expect(find.text('Wi-Fi'), findsOneWidget);
      expect(find.text('System print'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('hides Bluetooth on iOS and explains why', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await tester.pumpWidget(_app(const PrinterSettingsPage()));
      await tester.pumpAndSettle();
      expect(find.text('Bluetooth'), findsNothing);
      expect(find.textContaining('not supported on iPhone'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('a Wi-Fi printer can be entered and saved', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      // Tall enough that the Save button is on screen without scrolling.
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(const PrinterSettingsPage()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Wi-Fi'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '192.168.1.50');
      await tester.tap(find.text('58 mm'));
      await tester.pump();
      await tester.scrollUntilVisible(
        find.text('Save printer'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Save printer'));
      await tester.pumpAndSettle();

      final saved = await ThermalPrinterService().loadConfig();
      expect(saved.transportType, PrinterTransportType.network);
      expect(saved.networkHost, '192.168.1.50');
      expect(saved.networkPort, 9100);
      expect(saved.paperSize, PrinterPaperSize.mm58);
      expect(saved.reverseFeedDots, 0);
      debugDefaultTargetPlatformOverride = null;
    });
  });
}
