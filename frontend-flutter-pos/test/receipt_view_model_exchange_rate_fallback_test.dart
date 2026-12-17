// Regression coverage for a reprint (PrintService.printReceipt) that shows
// no exchange rate at all: ReceiptViewModel.fromReceiptResponse used to read
// only the backend-frozen Sale.exchangeRateKhr, with no fallback. A sale
// created before HeldTicketService started freezing one (or before that
// field existed) permanently has exchangeRateKhr == null, so reprinting it
// showed nothing regardless of how Settings' live rate is configured today.
// PrintService.printReceipt now supplies today's live rate as
// exchangeRateKhrFallback, only used when the sale's own value is missing.
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/providers/language_provider.dart';
import 'package:frontend_flutter_pos/features/pos/models/receipt_models.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_view_model.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';

void main() {
  final en = AppLocalizationsEn();

  test(
      'uses the frozen rate on the sale itself when present, ignoring the '
      'live fallback', () {
    final response = ReceiptResponse(
      saleId: 1,
      currency: 'USD',
      total: 10,
      exchangeRateKhr: 4100,
    );

    final vm = ReceiptViewModel.fromReceiptResponse(
        response, AppLanguage.en, en,
        exchangeRateKhrFallback: 9999);

    expect(vm.showExchangeRate, isTrue);
    expect(vm.exchangeRateKhr, 4100);
  });

  test(
      'falls back to the live rate when the sale never had one frozen '
      '(old sale, or one created through a path that missed it)', () {
    final response = ReceiptResponse(
      saleId: 2,
      currency: 'USD',
      total: 10,
      exchangeRateKhr: null,
    );

    final vm = ReceiptViewModel.fromReceiptResponse(
        response, AppLanguage.en, en,
        exchangeRateKhrFallback: 4000);

    expect(vm.showExchangeRate, isTrue);
    expect(vm.exchangeRateKhr, 4000);
    expect(vm.khrTotal, 40000);
  });

  test(
      'omits the exchange rate entirely when neither the sale nor the live '
      'fallback has one', () {
    final response = ReceiptResponse(
      saleId: 3,
      currency: 'USD',
      total: 10,
      exchangeRateKhr: null,
    );

    final vm = ReceiptViewModel.fromReceiptResponse(
        response, AppLanguage.en, en,
        exchangeRateKhrFallback: null);

    expect(vm.showExchangeRate, isFalse);
  });

  test('still omits it for a KHR-denominated sale even with a live fallback',
      () {
    final response = ReceiptResponse(
      saleId: 4,
      currency: 'KHR',
      total: 40000,
      exchangeRateKhr: null,
    );

    final vm = ReceiptViewModel.fromReceiptResponse(
        response, AppLanguage.en, en,
        exchangeRateKhrFallback: 4000);

    expect(vm.showExchangeRate, isFalse,
        reason: 'a KHR sale has nothing to convert');
  });
}
