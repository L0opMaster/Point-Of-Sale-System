// Locks in the requirement that the order type — Dine In, Takeaway or
// Delivery — appears on the pre-payment bill, the paid receipt and a
// reprint alike, so the same sale is identifiable the same way no matter
// which document is in hand.
//
// The row is driven by ReceiptViewModel.orderMode via ReceiptLabels
// .orderModeLabel, and every renderer (on-screen preview, PDF, ESC/POS,
// Khmer bitmap) reads that same field — this exercises the ESC/POS path,
// which shares the exact view-model/labels branching the others use.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/providers/language_provider.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/escpos_receipt_builder.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/printer_profile.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_view_model.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';

void main() {
  final l10n = AppLocalizationsEn();

  ReceiptViewModel buildReceipt({
    OrderMode? orderMode,
    bool isBill = false,
  }) {
    return ReceiptViewModel.fromCart(
      language: AppLanguage.en,
      l10n: l10n,
      total: 29000,
      subtotal: 29000,
      items: const [],
      paidAmount: isBill ? 0 : 29000,
      invoiceNumber: '#024',
      // Latin-only currency so this takes the fast native-text path rather
      // than the Khmer bitmap fallback (see receipt_bill_status_test.dart).
      currency: 'USD',
      orderMode: orderMode,
      isBill: isBill,
    );
  }

  group('ReceiptViewModel.orderModeLabel', () {
    test('is null when the sale carries no order type', () {
      expect(buildReceipt().orderModeLabel, isNull);
    });

    test('resolves each mode to its own localized label', () {
      expect(buildReceipt(orderMode: OrderMode.dineIn).orderModeLabel,
          l10n.receiptDineIn);
      expect(buildReceipt(orderMode: OrderMode.takeaway).orderModeLabel,
          l10n.receiptTakeaway);
      expect(buildReceipt(orderMode: OrderMode.delivery).orderModeLabel,
          l10n.receiptDelivery);
    });
  });

  group('orderModeFromBackend', () {
    test('parses the backend wire values case-insensitively', () {
      expect(orderModeFromBackend('DINE_IN'), OrderMode.dineIn);
      expect(orderModeFromBackend('takeaway'), OrderMode.takeaway);
      expect(orderModeFromBackend(' Delivery '), OrderMode.delivery);
    });

    test('returns null for missing/unknown values rather than guessing', () {
      expect(orderModeFromBackend(null), isNull);
      expect(orderModeFromBackend(''), isNull);
      expect(orderModeFromBackend('SOMETHING_ELSE'), isNull);
    });
  });

  group('EscPosReceiptBuilder — order type on every document', () {
    late BuildContext capturedContext;

    Future<String> renderText(
        WidgetTester tester, ReceiptViewModel receipt) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (context) {
          capturedContext = context;
          return const SizedBox();
        }),
      ));
      // EscPosReceiptBuilder.build loads a real asset (capabilities.json),
      // so the real I/O has to escape testWidgets' fake-async pump zone.
      final bytes = await tester.runAsync(() => const EscPosReceiptBuilder()
          .build(capturedContext, receipt, PrinterPaperSize.mm80));
      return latin1.decode(bytes!, allowInvalid: true);
    }

    testWidgets('a pre-payment bill for a takeaway ticket says Takeaway',
        (tester) async {
      final receipt = buildReceipt(orderMode: OrderMode.takeaway, isBill: true);
      final text = await renderText(tester, receipt);

      expect(text.contains(receipt.labels.orderType), isTrue,
          reason: 'the bill must label the order-type row');
      expect(text.contains(l10n.receiptTakeaway), isTrue,
          reason: 'a takeaway ticket must print "Takeaway", not "Dine In"');
    });

    testWidgets('a paid receipt carries the order type too', (tester) async {
      final receipt = buildReceipt(orderMode: OrderMode.delivery);
      final text = await renderText(tester, receipt);

      expect(text.contains(receipt.labels.orderType), isTrue);
      expect(text.contains(l10n.receiptDelivery), isTrue);
    });

    testWidgets(
        'a sale with no order type omits the row entirely rather than '
        'defaulting to Dine In', (tester) async {
      final receipt = buildReceipt();
      final text = await renderText(tester, receipt);

      expect(text.contains(receipt.labels.orderType), isFalse);
      expect(text.contains(l10n.receiptDineIn), isFalse);
    });
  });
}
