import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/providers/language_provider.dart';
import 'package:frontend_flutter_pos/features/pos/models/dining_session_models.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_view_model.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';

/// [ReceiptViewModel.fromSessionBill] needs a live [AppLocalizations]
/// instance (for the default footer text/labels) — this pumps a throwaway
/// widget tree just to resolve one via [AppLocalizations.of], the same way
/// the widgets that actually call this factory (`dining_session_ticket_card
/// .dart`, `payment_screen.dart`) always have a `BuildContext` to do so.
Future<AppLocalizations> _l10n(WidgetTester tester) async {
  late AppLocalizations resolved;
  await tester.pumpWidget(MaterialApp(
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [Locale('en'), Locale('km')],
    home: Builder(builder: (context) {
      resolved = AppLocalizations.of(context);
      return const SizedBox();
    }),
  ));
  return resolved;
}

/// Three orders' worth of combined bill items — "Table 1: #101/#102/#103" —
/// mirroring what `DiningSessionOpenBill`/`SessionBillReceipt` actually
/// carry from the backend.
List<DiningSessionBillItem> _threeOrderItems() => const [
      DiningSessionBillItem(
        saleId: 101,
        saleNumber: 'TKT-101',
        productNameEn: 'Iced Coffee',
        quantity: 2,
        unitPrice: 2.50,
        lineTotal: 5.00,
        modifierSummary: 'Sugar Level: 50%',
      ),
      DiningSessionBillItem(
        saleId: 102,
        saleNumber: 'TKT-102',
        productNameEn: 'Beef Lok Lak',
        quantity: 1,
        unitPrice: 6.00,
        lineTotal: 6.00,
        note: 'no onions',
      ),
      DiningSessionBillItem(
        saleId: 103,
        saleNumber: 'TKT-103',
        productNameEn: 'Iced Coffee',
        quantity: 1,
        unitPrice: 2.50,
        lineTotal: 2.50,
        modifierSummary: 'Sugar Level: 100%',
      ),
    ];

void main() {
  testWidgets(
    'fromSessionBill includes items from every order in the session, not just the first',
    (tester) async {
      final l10n = await _l10n(tester);

      final receipt = ReceiptViewModel.fromSessionBill(
        language: AppLanguage.en,
        l10n: l10n,
        items: _threeOrderItems(),
        subtotal: 13.50,
        taxAmount: 0,
        total: 13.50,
        paidAmount: 13.50,
        invoiceNumber: 'BILL-501',
        tableNumber: 'T1',
      );

      expect(receipt.lines, hasLength(3));
      expect(
        receipt.lines.map((l) => l.name),
        ['Iced Coffee', 'Beef Lok Lak', 'Iced Coffee'],
      );
      expect(receipt.lines[0].modifierSummary, 'Sugar Level: 50%');
      expect(receipt.lines[1].note, 'no onions');
      expect(receipt.lines[2].modifierSummary, 'Sugar Level: 100%');
      // The combined total is the whole bill's, never just one order's.
      expect(receipt.subtotal, 13.50);
      expect(receipt.total, 13.50);
      expect(receipt.paidAmount, 13.50);
      expect(receipt.tableNumber, 'T1');
      expect(receipt.invoiceNumber, 'BILL-501');
    },
  );

  testWidgets('fromSessionBill isBill:true renders as an unpaid pre-payment bill', (tester) async {
    final l10n = await _l10n(tester);

    final receipt = ReceiptViewModel.fromSessionBill(
      language: AppLanguage.en,
      l10n: l10n,
      items: _threeOrderItems(),
      subtotal: 13.50,
      total: 13.50,
      paidAmount: 0,
      isBill: true,
      isDineIn: true,
      tableNumber: 'T1',
    );

    expect(receipt.isBill, isTrue);
    expect(receipt.isDineIn, isTrue);
    expect(receipt.paidAmount, 0);
  });

  testWidgets(
    'fromSessionBill still triggers Khmer rendering when a combined item has Khmer text',
    (tester) async {
      final l10n = await _l10n(tester);

      final receipt = ReceiptViewModel.fromSessionBill(
        language: AppLanguage.en,
        l10n: l10n,
        items: const [
          DiningSessionBillItem(
            saleId: 101,
            productNameEn: 'កាហ្វេទឹកកក', // Khmer product name
            quantity: 1,
            unitPrice: 2.50,
            lineTotal: 2.50,
          ),
        ],
        subtotal: 2.50,
        total: 2.50,
        paidAmount: 2.50,
      );

      // Same `containsKhmer` the PDF/ESC-POS/bitmap pipelines all branch on
      // to decide whether to fall back to bitmap rendering — reused
      // unchanged by this factory, exactly like `.fromCart`/
      // `.fromReceiptResponse`.
      expect(receipt.containsKhmer, isTrue);
    },
  );

  testWidgets(
    'fromSessionBill with only English text does not spuriously trigger Khmer rendering',
    (tester) async {
      final l10n = await _l10n(tester);

      final receipt = ReceiptViewModel.fromSessionBill(
        language: AppLanguage.en,
        l10n: l10n,
        items: _threeOrderItems(),
        subtotal: 13.50,
        total: 13.50,
        paidAmount: 13.50,
      );

      expect(receipt.containsKhmer, isFalse);
    },
  );

  testWidgets('fromSessionBill under the Khmer UI language always renders Khmer', (tester) async {
    final l10n = await _l10n(tester);

    final receipt = ReceiptViewModel.fromSessionBill(
      language: AppLanguage.km,
      l10n: l10n,
      items: _threeOrderItems(),
      subtotal: 13.50,
      total: 13.50,
      paidAmount: 13.50,
    );

    expect(receipt.containsKhmer, isTrue);
  });
}
