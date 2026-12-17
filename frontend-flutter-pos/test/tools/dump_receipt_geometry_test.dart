// Prints the ACTUAL rendered geometry of a receipt at print sizing, so the
// column layout can be judged from numbers rather than from a photo.
//
// Run: flutter test test/tools/dump_receipt_geometry_test.dart
//
// This is a diagnostic, not an assertion: its output is the point. It reports
// where each column starts/ends and how much width the item name really gets,
// which is what the repeated "still cut on the right" reports needed.
@Tags(['slow'])
library;

import 'package:flutter/material.dart';
import 'dart:io' show Platform;

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/currency_utils.dart';
import 'package:frontend_flutter_pos/core/providers/language_provider.dart';
import 'package:frontend_flutter_pos/core/services/printing/print_typography.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_layout_spec.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_view_model.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/receipt_paper_view.dart';

void _tests() {
  testWidgets('dump receipt geometry', (tester) async {
    final lines = <ReceiptLineViewModel>[
      const ReceiptLineViewModel(
          name: 'ABC ម្ហូបខ្មែរ', qty: 1, unitPrice: 7500, lineTotal: 7500),
      const ReceiptLineViewModel(
          name: 'ABC ម្ហូបចិន', qty: 1, unitPrice: 9000, lineTotal: 9000),
    ];
    final subtotal = lines.fold(0.0, (s, l) => s + l.lineTotal);
    final r = ReceiptViewModel(
      language: AppLanguage.km,
      businessName: 'KAKNNEA POS System',
      address: 'Phnom Penh, Cambodia',
      phone: '+855 23 123 456',
      invoiceNumber: 'SR-2026-00028',
      date: '30/09/2026',
      time: '14:21',
      cashierName: 'Owner User',
      lines: lines,
      subtotal: subtotal,
      total: subtotal,
      paidAmount: subtotal,
      currencyCode: 'KHR',
      footer: 'Thank you for your purchase!',
    );

    // Render through the SAME container the print pipeline uses, so the
    // measured geometry is what actually gets rasterized. Rendering
    // `ReceiptContent` bare would skip the print path's edge inset and report
    // the pre-fix layout.
    const logicalWidth = kReceiptContentWidth;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Container(
          width: logicalWidth,
          color: Colors.white,
          padding: const EdgeInsets.only(
            left: kReceiptLeftInset,
            right: kReceiptEdgeInset,
            top: 4,
            bottom: 4,
          ),
          child: ReceiptContent(
            receipt: r,
            forPrint: true,
            typography: ReceiptTypography.forPrint(ReceiptFontSizes.mm80),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    void row(String label, Finder f) {
      if (f.evaluate().isEmpty) {
        // ignore: avoid_print
        print('  $label: NOT FOUND');
        return;
      }
      final rect = tester.getRect(f.first);
      // ignore: avoid_print
      print('  ${label.padRight(22)} '
          'left=${rect.left.toStringAsFixed(1)} '
          'right=${rect.right.toStringAsFixed(1)} '
          'w=${rect.width.toStringAsFixed(1)}');
    }

    // ignore: avoid_print
    print('=== RECEIPT GEOMETRY (logical width $logicalWidth) ===');
    row('businessName', find.text(r.businessName));
    row('item header', find.text(r.labels.item));
    row('qty header', find.text(r.labels.qty));
    row('total header', find.text(r.labels.total));
    row('item name 1', find.text('ABC ម្ហូបខ្មែរ'));
    row('qty 1', find.text('1'));
    row('amount 1', find.text(formatAmount(7500, 'KHR')));
    row('subtotal label', find.text(r.labels.subtotal));
    row('subtotal amount', find.text(formatAmount(subtotal, 'KHR')));
    // ignore: avoid_print
    print('=== END ===');
  });
}

/// A debugging tool, not a unit test: it can run for minutes, so a plain `flutter test` skips it.
/// Run it on purpose with `RUN_SLOW_TESTS=1 flutter test test/tools/dump_receipt_geometry_test.dart`.
void main() {
  if (Platform.environment['RUN_SLOW_TESTS'] != '1') {
    test('slow tool (set RUN_SLOW_TESTS=1 to run)', () {},
        skip: 'slow debugging tool - set RUN_SLOW_TESTS=1');
    return;
  }
  _tests();
}
