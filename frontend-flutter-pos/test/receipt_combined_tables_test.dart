// A combined multi-table bill (`fromSessionBill`'s `tableSections` — paying
// or crediting several tables' open bills together in one document).
//
// Requested: no per-table ("TABLE B1") or per-ticket banner on the priced
// document, the included tables listed once instead (e.g. "B1, B2, O1"),
// and the same item ordered at more than one table merged into a single
// line with its quantities summed — but only when the lines are otherwise
// genuinely identical (same product, price, modifiers, note); a difference
// in any of those must NOT be hidden by merging.
//
// The ticket SLIP (no-prices kitchen picking slip) is a different document
// for a different reader (the kitchen, which needs to know which table
// ordered what) and keeps its per-table/per-ticket breakdown untouched.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/providers/language_provider.dart';
import 'package:frontend_flutter_pos/features/pos/models/dining_session_models.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_view_model.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/receipt_paper_view.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';

late AppLocalizations _l10n;

DiningSessionBillItem _item({
  required int? productId,
  required String name,
  required double qty,
  required double unitPrice,
  String? modifierSummary,
  String? note,
  int saleId = 1,
}) =>
    DiningSessionBillItem(
      saleId: saleId,
      productId: productId,
      productNameEn: name,
      quantity: qty,
      unitPrice: unitPrice,
      lineTotal: qty * unitPrice,
      modifierSummary: modifierSummary,
      note: note,
    );

TableBillSection _table({
  required String tableNumber,
  required List<DiningSessionBillItem> items,
}) =>
    TableBillSection(
      sessionId: 1,
      tableNumber: tableNumber,
      saleIds: items.map((i) => i.saleId!).toSet().toList(),
      items: items,
      tickets: [
        BillTicketSummary(
          saleId: items.first.saleId,
          items: items,
          subtotal: items.fold(0.0, (s, i) => s + i.lineTotal),
          discountAmount: 0,
          taxAmount: 0,
          grandTotal: items.fold(0.0, (s, i) => s + i.lineTotal),
        ),
      ],
      subtotal: items.fold(0.0, (s, i) => s + i.lineTotal),
      taxAmount: 0,
      grandTotal: items.fold(0.0, (s, i) => s + i.lineTotal),
    );

ReceiptViewModel _combinedBill(
  List<TableBillSection> sections, {
  bool isTicketSlip = false,
}) {
  final items = sections.expand((s) => s.items).toList();
  final total = items.fold(0.0, (s, i) => s + i.lineTotal);
  return ReceiptViewModel.fromSessionBill(
    language: AppLanguage.en,
    l10n: _l10n,
    items: items,
    tableSections: sections,
    subtotal: total,
    total: total,
    paidAmount: total,
    invoiceNumber: 'CBILL-2026-00019',
    isBill: false,
    isDineIn: true,
    isTicketSlip: isTicketSlip,
  );
}

void main() {
  setUpAll(() async {
    _l10n = await AppLocalizations.delegate.load(const Locale('en'));
  });

  group('merging identical items across tables', () {
    test('same product, price, modifiers and note merge with summed qty',
        () {
      final receipt = _combinedBill([
        _table(tableNumber: 'B1', items: [
          _item(productId: 1, name: 'Fried Rice', qty: 1, unitPrice: 7000),
        ]),
        _table(tableNumber: 'B2', items: [
          _item(productId: 1, name: 'Fried Rice', qty: 1, unitPrice: 7000),
        ]),
      ]);

      expect(receipt.lines, hasLength(1));
      expect(receipt.lines.single.qty, 2);
      expect(receipt.lines.single.lineTotal, 14000);
    });

    test('a different unit price keeps the lines separate', () {
      final receipt = _combinedBill([
        _table(tableNumber: 'B1', items: [
          _item(productId: 1, name: 'Fried Rice', qty: 1, unitPrice: 7000),
        ]),
        _table(tableNumber: 'B2', items: [
          // Discounted at this table — must not be averaged/merged away.
          _item(productId: 1, name: 'Fried Rice', qty: 1, unitPrice: 5000),
        ]),
      ]);

      expect(receipt.lines, hasLength(2));
      expect(receipt.lines.map((l) => l.qty), everyElement(1));
    });

    test('a different modifier summary keeps the lines separate', () {
      final receipt = _combinedBill([
        _table(tableNumber: 'B1', items: [
          _item(
              productId: 2,
              name: 'Coffee',
              qty: 1,
              unitPrice: 2000,
              modifierSummary: 'No sugar'),
        ]),
        _table(tableNumber: 'B2', items: [
          _item(
              productId: 2,
              name: 'Coffee',
              qty: 1,
              unitPrice: 2000,
              modifierSummary: 'Extra sugar'),
        ]),
      ]);

      expect(receipt.lines, hasLength(2),
          reason: 'different modifiers must stay distinguishable');
    });

    test('a different note keeps the lines separate', () {
      final receipt = _combinedBill([
        _table(tableNumber: 'B1', items: [
          _item(
              productId: 3, name: 'Soup', qty: 1, unitPrice: 3000, note: null),
        ]),
        _table(tableNumber: 'B2', items: [
          _item(
              productId: 3,
              name: 'Soup',
              qty: 1,
              unitPrice: 3000,
              note: 'Spicy'),
        ]),
      ]);

      expect(receipt.lines, hasLength(2));
    });

    test('items with no productId never merge, even with each other', () {
      final receipt = _combinedBill([
        _table(tableNumber: 'B1', items: [
          _item(productId: null, name: 'Anchor', qty: 1, unitPrice: 4000),
        ]),
        _table(tableNumber: 'B2', items: [
          _item(productId: null, name: 'Anchor', qty: 1, unitPrice: 4000),
        ]),
      ]);

      expect(receipt.lines, hasLength(2),
          reason: 'productId-less items are never a reliable merge key');
    });

    test('three tables, two of which share an item: only those two merge',
        () {
      final receipt = _combinedBill([
        _table(tableNumber: 'B1', items: [
          _item(productId: 1, name: 'Fried Rice', qty: 1, unitPrice: 7000),
          _item(productId: 4, name: 'Water', qty: 1, unitPrice: 1000),
        ]),
        _table(tableNumber: 'B2', items: [
          _item(productId: 1, name: 'Fried Rice', qty: 1, unitPrice: 7000),
        ]),
        _table(tableNumber: 'O1', items: [
          _item(productId: 5, name: 'Noodles', qty: 2, unitPrice: 4000),
        ]),
      ]);

      expect(receipt.lines, hasLength(3));
      final friedRice =
          receipt.lines.firstWhere((l) => l.name == 'Fried Rice');
      expect(friedRice.qty, 2);
      expect(friedRice.lineTotal, 14000);
    });
  });

  group('combinedTableNumbers / tableDisplayValue', () {
    test('lists every distinct table, in order, for a priced combined bill',
        () {
      final receipt = _combinedBill([
        _table(tableNumber: 'B1', items: [
          _item(productId: 1, name: 'Fried Rice', qty: 1, unitPrice: 7000),
        ]),
        _table(tableNumber: 'B2', items: [
          _item(productId: 4, name: 'Water', qty: 1, unitPrice: 1000),
        ]),
      ]);

      expect(receipt.combinedTableNumbers, ['B1', 'B2']);
      expect(receipt.tableDisplayValue, 'B1, B2');
    });

    test('a single-table (non-combined) bill still uses the plain table row',
        () {
      final receipt = ReceiptViewModel.fromSessionBill(
        language: AppLanguage.en,
        l10n: _l10n,
        items: const [],
        subtotal: 0,
        total: 0,
        tableNumber: 'T1',
      );

      expect(receipt.combinedTableNumbers, isNull);
      expect(receipt.tableDisplayValue, 'T1');
    });

    test('the ticket slip keeps the per-table breakdown, not the merged list',
        () {
      final receipt = _combinedBill([
        _table(tableNumber: 'B1', items: [
          _item(productId: 1, name: 'Fried Rice', qty: 1, unitPrice: 7000),
        ]),
        _table(tableNumber: 'B2', items: [
          _item(productId: 1, name: 'Fried Rice', qty: 1, unitPrice: 7000),
        ]),
      ], isTicketSlip: true);

      expect(receipt.tableGroups, isNotNull,
          reason: 'the kitchen slip still needs to know which table '
              'ordered what');
      expect(receipt.tableGroups!.map((g) => g.tableNumber), ['B1', 'B2']);
      expect(receipt.combinedTableNumbers, isNull);
    });
  });

  group('rendered priced bill', () {
    Future<void> pump(WidgetTester tester, ReceiptViewModel r) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(width: 300, child: ReceiptContent(receipt: r)),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('shows no per-table banner, one merged line, and the table '
        'list in the Table row', (tester) async {
      final receipt = _combinedBill([
        _table(tableNumber: 'B1', items: [
          _item(productId: 1, name: 'Fried Rice', qty: 1, unitPrice: 7000),
        ]),
        _table(tableNumber: 'B2', items: [
          _item(productId: 1, name: 'Fried Rice', qty: 1, unitPrice: 7000),
        ]),
      ]);
      await pump(tester, receipt);

      expect(find.textContaining('TABLE B1'), findsNothing);
      expect(find.textContaining('TABLE B2'), findsNothing);
      expect(find.text('Fried Rice'), findsOneWidget,
          reason: 'one merged line, not one per table');
      expect(find.text('B1, B2'), findsOneWidget);
    });
  });
}
