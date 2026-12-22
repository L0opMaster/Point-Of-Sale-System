import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/services/printing/khmer_text_rasterizer.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/models/daily_purchase_models.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/services/inventory_report_pdfs.dart';
import 'package:frontend_flutter_mobile_app/features/reports/models/report_models.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';

int _imageXObjectCount(List<int> bytes) {
  final text = String.fromCharCodes(bytes);
  return RegExp(r'/Subtype\s*/Image').allMatches(text).length;
}

DailyPurchase _p(
  String name, {
  String date = '2026-10-06',
  double total = 1000,
}) => DailyPurchase(
  purchaseDate: date,
  itemName: name,
  quantity: 2,
  unit: 'kg',
  unitPrice: total / 2,
  totalPrice: total,
);

const _company = {
  'businessName': 'Test Shop',
  'address': 'Phnom Penh',
  'phone': '012',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(KhmerTextRasterizer.debugClearCache);

  final l10n = lookupAppLocalizations(const Locale('en'));

  group('Daily Purchases PDF', () {
    testWidgets('is a real PDF with the purchases in it', (tester) async {
      final bytes = await tester.runAsync(
        () => buildDailyPurchasesPdf(
          l10n: l10n,
          currency: 'KHR',
          rows: [_p('Pork', total: 45000), _p('Rice bag', total: 11500)],
          periodLabel: '2026-10-01 — 2026-10-06',
          company: _company,
          generatedAt: DateTime(2026, 10, 6, 14, 30),
        ),
      );

      expect(String.fromCharCodes(bytes!.sublist(0, 5)), '%PDF-');
      expect(
        _imageXObjectCount(bytes),
        lessThanOrEqualTo(2),
      ); // plain English: header logo (+ alpha mask) only, body rows stay vector text
    });

    testWidgets('more purchases make a bigger document, and none still works', (
      tester,
    ) async {
      Future<int> size(int n) async {
        final bytes = await tester.runAsync(
          () => buildDailyPurchasesPdf(
            l10n: l10n,
            currency: 'KHR',
            rows: [for (var i = 0; i < n; i++) _p('Item $i')],
            periodLabel: 'x',
            company: _company,
            generatedAt: DateTime(2026, 10, 6),
          ),
        );
        return bytes!.length;
      }

      expect(await size(40), greaterThan(await size(2)));
      expect(await size(0), greaterThan(0)); // an empty period still prints
    });

    testWidgets('a Khmer item name is rendered as an image (Khmer shaping)', (
      tester,
    ) async {
      final bytes = await tester.runAsync(
        () => buildDailyPurchasesPdf(
          l10n: l10n,
          currency: 'KHR',
          rows: [_p('សាច់ជ្រូក')],
          periodLabel: 'x',
          company: _company,
          generatedAt: DateTime(2026, 10, 6),
        ),
      );
      expect(_imageXObjectCount(bytes!), greaterThan(2));
    });
  });

  group('Inventory Summary PDF', () {
    const purchases = PurchaseSummaryReport(
      purchaseOrders: 3,
      goodsReceipts: 2,
      orderedValue: 42000,
      receivedValue: 30000,
      rows: [
        PurchaseSummaryRow(
          date: '2026-10-05',
          purchaseOrders: 3,
          goodsReceipts: 2,
          orderedValue: 42000,
          receivedValue: 30000,
        ),
      ],
    );
    final movements = StockMovementTotals.of([
      StockMovementRow(productId: 1, movementType: 'GRN', quantity: 30),
      StockMovementRow(productId: 1, movementType: 'SALE', quantity: -3),
    ]);

    for (final withDaily in [false, true]) {
      testWidgets(
        'is a real PDF (${withDaily ? 'Supplier + Daily purchases' : 'Supplier'} view)',
        (tester) async {
          final bytes = await tester.runAsync(
            () => buildInventorySummaryPdf(
              l10n: l10n,
              currency: 'KHR',
              purchases: purchases,
              movements: movements,
              daily: withDaily
                  ? [_p('Pork', date: '2026-10-04', total: 45000)]
                  : const [],
              withDaily: withDaily,
              periodLabel: '2026-10-01 — 2026-10-06',
              company: _company,
              generatedAt: DateTime(2026, 10, 6),
            ),
          );
          expect(String.fromCharCodes(bytes!.sublist(0, 5)), '%PDF-');
        },
      );
    }

    testWidgets(
      'the combined view adds the daily purchases (a bigger document)',
      (tester) async {
        Future<int> size(bool withDaily) async {
          final bytes = await tester.runAsync(
            () => buildInventorySummaryPdf(
              l10n: l10n,
              currency: 'KHR',
              purchases: purchases,
              movements: movements,
              daily: withDaily
                  ? [_p('Pork', date: '2026-10-04', total: 45000)]
                  : const [],
              withDaily: withDaily,
              periodLabel: 'x',
              company: _company,
              generatedAt: DateTime(2026, 10, 6),
            ),
          );
          return bytes!.length;
        }

        expect(await size(true), greaterThan(await size(false)));
      },
    );
  });
}
