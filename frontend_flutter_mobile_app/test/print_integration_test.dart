import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/providers/currency_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/product_models.dart';
import 'package:frontend_flutter_mobile_app/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/cart_page.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/print_actions.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/printing/printer_profile.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/printing/receipt_view_model.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/printing/sample_receipt.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/printing/thermal_printer_service.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Returns a fixed config and throws whatever it is told to on print.
class _FakeThermal extends ThermalPrinterService {
  _FakeThermal(this.config, {this.error});

  final PrinterConfig config;
  final Object? error;
  int prints = 0;

  @override
  Future<PrinterConfig> loadConfig() async => config;

  @override
  Future<void> printReceipt(
    BuildContext context,
    ReceiptViewModel receipt,
    PrinterConfig config, {
    double scaleOffset = 0,
    bool openCashDrawer = false,
  }) async {
    prints++;
    if (error != null) throw error!;
  }
}

const _bt = PrinterConfig(
  transportType: PrinterTransportType.bluetooth,
  paperSize: PrinterPaperSize.mm80,
  bluetoothAddress: 'AA:BB',
);
const _wifi = PrinterConfig(
  transportType: PrinterTransportType.network,
  paperSize: PrinterPaperSize.mm80,
  networkHost: '192.168.1.50',
);

Future<PrintResult> _run(WidgetTester tester, _FakeThermal thermal) async {
  SharedPreferences.setMockInitialValues({});
  final container = ProviderContainer(
    overrides: [thermalPrinterServiceProvider.overrideWithValue(thermal)],
  );
  addTearDown(container.dispose);
  late BuildContext context;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    ),
  );
  return (await tester.runAsync(
    () => container
        .read(printActionsProvider)
        .printViewModel(
          context,
          sampleReceipt(SampleContent.english),
          jobName: 'test',
        ),
  ))!;
}

void main() {
  group('PrintActions explains each failure', () {
    testWidgets('a good print is ok', (tester) async {
      final thermal = _FakeThermal(_wifi);
      final r = await _run(tester, thermal);
      expect(r.ok, isTrue);
      expect(thermal.prints, 1);
    });

    testWidgets(
      'Bluetooth chosen but no printer picked: not configured, no job',
      (tester) async {
        final thermal = _FakeThermal(
          const PrinterConfig(
            transportType: PrinterTransportType.bluetooth,
            paperSize: PrinterPaperSize.mm80,
          ),
        );
        final r = await _run(tester, thermal);
        expect(r.failure, PrintFailure.notConfigured);
        expect(thermal.prints, 0);
      },
    );

    testWidgets('Wi-Fi chosen but no IP: not configured', (tester) async {
      final r = await _run(
        tester,
        _FakeThermal(
          const PrinterConfig(
            transportType: PrinterTransportType.network,
            paperSize: PrinterPaperSize.mm80,
          ),
        ),
      );
      expect(r.failure, PrintFailure.notConfigured);
    });

    testWidgets('permission denied', (tester) async {
      final r = await _run(
        tester,
        _FakeThermal(
          _bt,
          error: StateError('Printer permission denied for bluetooth'),
        ),
      );
      expect(r.failure, PrintFailure.permissionDenied);
    });

    testWidgets('Bluetooth cannot connect', (tester) async {
      final r = await _run(
        tester,
        _FakeThermal(
          _bt,
          error: StateError('Could not connect to Bluetooth printer AA:BB'),
        ),
      );
      expect(r.failure, PrintFailure.bluetooth);
    });

    testWidgets('Wi-Fi socket error', (tester) async {
      final r = await _run(
        tester,
        _FakeThermal(_wifi, error: const SocketException('Connection refused')),
      );
      expect(r.failure, PrintFailure.wifi);
    });
  });

  testWidgets('the failure snackbar names the problem and links to settings', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showPrintResult(
                context,
                const PrintResult.failed(PrintFailure.bluetooth),
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pump();
    expect(find.textContaining('Bluetooth printer'), findsOneWidget);
    expect(find.text('Printer settings'), findsOneWidget);
  });

  testWidgets('Charge on the cart page opens the payment page', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        cartServiceProvider.overrideWithValue(LocalCartService()),
        currencyCodeProvider.overrideWith((ref) async => 'USD'),
        tenderCurrenciesProvider.overrideWith(
          (ref) async => const {
            'USD': TenderCurrency(code: 'USD', symbol: r'$', ratePerUsd: 1),
          },
        ),
      ],
    );
    addTearDown(container.dispose);
    await container
        .read(cartProvider.notifier)
        .addItemFromProduct(
          Product.fromJson({
            'id': 1,
            'nameEn': 'Coffee',
            'nameKm': 'កាហ្វេ',
            'price': 2.5,
            'active': true,
            'sellable': true,
          }),
        );
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const CartPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.textContaining('Charge'));
    await tester.pumpAndSettle();
    expect(find.text('Total Due'), findsWidgets);
    expect(find.text('Coming in a later stage'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });
}
