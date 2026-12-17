// printReceiptViewModel / printReceipt report WHY a print failed when the chosen connection cannot work on this platform
// (Bluetooth on Windows), so the cashier sees the real reason instead of a bare "print failed".
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/providers/language_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/print_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/printer_profile.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_view_model.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_l10n_helper.dart';

ReceiptViewModel _receipt() => ReceiptViewModel(
      language: AppLanguage.en,
      businessName: 'KAKNNEA POS',
      invoiceNumber: 'INV-001',
      date: '2026-08-08',
      time: '10:00:00',
      lines: [ReceiptLineViewModel(name: 'Item', qty: 1, unitPrice: 1, lineTotal: 1)],
      subtotal: 1,
      total: 1,
      paidAmount: 1,
      footer: 'Thank you',
    );

void main() {
  Future<PrintOutcome> printVia(WidgetTester tester, PrinterTransportType type) async {
    SharedPreferences.setMockInitialValues({
      'thermal_printer_config': jsonEncode(PrinterConfig(
        transportType: type,
        paperSize: PrinterPaperSize.mm80,
        bluetoothAddress: 'AA:BB:CC:DD:EE:FF',
      ).toJson()),
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: Builder(builder: (c) {
        ctx = c;
        return const SizedBox();
      }),
    ));
    late PrintOutcome outcome;
    await tester.runAsync(() async {
      outcome = await container.read(printServiceProvider).printReceiptViewModel(ctx, _receipt(), jobName: 't');
    });
    // Flutter checks the override is unset when the test body ends, before any tearDown runs.
    debugDefaultTargetPlatformOverride = null;
    return outcome;
  }

  testWidgets('Bluetooth on Windows: the outcome carries the readable reason, in the app language', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final outcome = await printVia(tester, PrinterTransportType.bluetooth);
    expect(outcome.success, isFalse);
    expect(outcome.errorMessage, 'Bluetooth printing is not supported on Windows. Please use Windows printer, Network or USB.');
  });

  testWidgets('failureText turns the reason into "Print failed: ..." and falls back to the caller\'s text without one', (tester) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: const SizedBox(),
    ));
    final l10n = AppLocalizations.of(tester.element(find.byType(SizedBox)));
    const withReason = (success: false, errorMessage: 'No Bluetooth here');
    const without = (success: false, errorMessage: null);
    expect(withReason.failureText(l10n, 'generic'), 'Print failed: No Bluetooth here');
    expect(without.failureText(l10n, 'generic'), 'generic');
  });

  testWidgets('any other failure has no reason, so the screen keeps its own generic text', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    // Network with no host: a plain configuration error, not an unsupported connection.
    final outcome = await printVia(tester, PrinterTransportType.network);
    expect(outcome.success, isFalse);
    expect(outcome.errorMessage, isNull);
  });
}
