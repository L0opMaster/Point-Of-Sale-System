import '../../../../core/providers/language_provider.dart';
import 'receipt_view_model.dart';

/// Which text a test print uses.
enum SampleContent { english, khmer, mixed }

/// A fixed receipt for Settings → Printers → Print test (and for tests): a few
/// items so the Item/Qty/Total columns, the totals and the footer all show up.
ReceiptViewModel sampleReceipt(SampleContent content, {int itemCount = 5}) {
  final lines = <ReceiptLineViewModel>[];
  for (var i = 0; i < itemCount; i++) {
    final n = i + 1;
    final name = switch (content) {
      SampleContent.english => 'Iced Coffee #$n',
      SampleContent.khmer => 'ទឹកក្រឡុកកាហ្វេទឹកកក #$n',
      SampleContent.mixed => 'Smoothie ទឹកក្រឡុក #$n',
    };
    final qty = (n % 3) + 1;
    final unitPrice = 1.25 + (n % 5) * 0.75;
    lines.add(
      ReceiptLineViewModel(
        name: name,
        qty: qty.toDouble(),
        unitPrice: unitPrice,
        lineTotal: unitPrice * qty,
      ),
    );
  }
  final subtotal = lines.fold(0.0, (s, l) => s + l.lineTotal);
  final tax = subtotal * 0.10;
  final total = subtotal + tax;
  return ReceiptViewModel(
    language: content == SampleContent.khmer ? AppLanguage.km : AppLanguage.en,
    businessName: 'KAKNNEA POS',
    address: 'Phnom Penh, Cambodia',
    phone: '+855 23 123 456',
    invoiceNumber: 'TEST-${itemCount.toString().padLeft(3, '0')}',
    date: '2026-08-07',
    time: '14:30:00',
    cashierName: 'Test Cashier',
    lines: lines,
    subtotal: subtotal,
    taxAmount: tax,
    total: total,
    paidAmount: total,
    // USD and no riel line keep the English sample pure ASCII, so it takes the
    // text print path; the Khmer samples show riel and the rate.
    currencyCode: content == SampleContent.english ? 'USD' : 'KHR',
    exchangeRateKhr: content == SampleContent.english ? null : 4100,
    // An English sample must stay pure Latin so it takes the text print path.
    footer: content == SampleContent.english
        ? 'Thank you!'
        : 'Thank you! អរគុណ',
  );
}
