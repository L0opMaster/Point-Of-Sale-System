// Coverage for the KHR receipt/bill's informational "Exchange rate" block:
//   Exchange rate
//   1$ = 4000៛
//   Total $ = 10.00$
//
// KhrUsdExchangeDisplay.build() (and ReceiptViewModel.khrToUsdDisplay, the
// single call site every renderer — on-screen preview, PDF, ESC/POS — reads
// from) is the one shared calculation/formatting path all four surfaces
// (receipt, invoice/reprint view, bill-before-payment, print/reprint) use,
// so a bug fixed here can't drift back in on just one of them.
//
// Deliberately separate from receipt_view_model_exchange_rate_fallback_test
// .dart, which covers the *other* (backend-driven, USD->KHR,
// historical/frozen) exchange-rate feature — ReceiptViewModel.
// showExchangeRate/.khrTotal/.exchangeRateKhr.
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/providers/khr_usd_exchange_rate_provider.dart';
import 'package:frontend_flutter_pos/core/providers/language_provider.dart';
import 'package:frontend_flutter_pos/features/pos/models/receipt_models.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_view_model.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final en = AppLocalizationsEn();

  group('KhrUsdExchangeDisplay.build (pure calculation)', () {
    test('1. 40,000៛ at rate 4000 => 10.00\$', () {
      final display = KhrUsdExchangeDisplay.build(
        currencyCode: 'KHR',
        khrAmount: 40000,
        rateKhrPerUsd: 4000,
      );

      expect(display, isNotNull);
      expect(display!.usdAmount, 10.0);
      expect(display.rateLine, '1\$ = 4000៛');
      expect(display.totalLine, 'Total \$ = 10.00\$');
    });

    test('2. 25,000៛ at rate 4000 => 6.25\$', () {
      final display = KhrUsdExchangeDisplay.build(
        currencyCode: 'KHR',
        khrAmount: 25000,
        rateKhrPerUsd: 4000,
      );

      expect(display, isNotNull);
      expect(display!.usdAmount, 6.25);
      expect(display.totalLine, 'Total \$ = 6.25\$');
    });

    test('3. no saved rate => exchange-rate section hidden', () {
      final display = KhrUsdExchangeDisplay.build(
        currencyCode: 'KHR',
        khrAmount: 40000,
        rateKhrPerUsd: null,
      );

      expect(display, isNull);
    });

    test('3b. a non-positive saved rate also hides the section', () {
      expect(
        KhrUsdExchangeDisplay.build(
            currencyCode: 'KHR', khrAmount: 40000, rateKhrPerUsd: 0),
        isNull,
      );
      expect(
        KhrUsdExchangeDisplay.build(
            currencyCode: 'KHR', khrAmount: 40000, rateKhrPerUsd: -4000),
        isNull,
      );
    });

    test('4. a USD transaction is never divided by the KHR rate', () {
      final display = KhrUsdExchangeDisplay.build(
        currencyCode: 'USD',
        khrAmount: 10, // this bill's own total, already in USD
        rateKhrPerUsd: 4000,
      );

      expect(display, isNull,
          reason: 'a USD bill has nothing to convert — dividing its own '
              'USD total by a KHR rate would be nonsensical');
    });

    test('4b. an unset currency code defaults to KHR (store default) and '
        'still converts', () {
      final display = KhrUsdExchangeDisplay.build(
        currencyCode: null,
        khrAmount: 40000,
        rateKhrPerUsd: 4000,
      );

      expect(display, isNotNull);
      expect(display!.usdAmount, 10.0);
    });

    test('5. changing Settings from 4000 to 4100 changes the displayed '
        'conversion', () {
      final before = KhrUsdExchangeDisplay.build(
          currencyCode: 'KHR', khrAmount: 40000, rateKhrPerUsd: 4000)!;
      final after = KhrUsdExchangeDisplay.build(
          currencyCode: 'KHR', khrAmount: 40000, rateKhrPerUsd: 4100)!;

      expect(before.rateLine, '1\$ = 4000៛');
      expect(before.usdAmount, 10.0);

      expect(after.rateLine, '1\$ = 4100៛');
      expect(after.usdAmount, closeTo(9.756, 0.001));
      expect(after.usdAmount, isNot(before.usdAmount));
    });
  });

  group('ReceiptViewModel.khrToUsdDisplay (the shared renderer call site)',
      () {
    test('reads the live localKhrUsdRate, not any backend/frozen rate', () {
      final response = ReceiptResponse(
        saleId: 1,
        currency: 'KHR',
        total: 40000,
        paidAmount: 40000,
        exchangeRateKhr: null, // no backend-frozen rate on this sale at all
      );

      final vm = ReceiptViewModel.fromReceiptResponse(
          response, AppLanguage.en, en,
          localKhrUsdRate: 4000);

      expect(vm.khrToUsdDisplay, isNotNull);
      expect(vm.khrToUsdDisplay!.usdAmount, 10.0);
    });

    test('3. no saved rate => hidden on a reprinted receipt too', () {
      final response = ReceiptResponse(
        saleId: 2,
        currency: 'KHR',
        total: 40000,
        paidAmount: 40000,
      );

      final vm = ReceiptViewModel.fromReceiptResponse(
          response, AppLanguage.en, en,
          localKhrUsdRate: null);

      expect(vm.khrToUsdDisplay, isNull);
    });

    test('4. a USD sale shows no KHR->USD block, even with a rate saved',
        () {
      final response = ReceiptResponse(
        saleId: 3,
        currency: 'USD',
        total: 12.5,
        paidAmount: 12.5,
      );

      final vm = ReceiptViewModel.fromReceiptResponse(
          response, AppLanguage.en, en,
          localKhrUsdRate: 4000);

      expect(vm.khrToUsdDisplay, isNull);
    });

    test(
        '6. the informational USD amount never affects payment/change/total '
        'fields', () {
      final response = ReceiptResponse(
        saleId: 4,
        currency: 'KHR',
        total: 25000,
        paidAmount: 30000,
        changeAmount: 5000,
        taxAmount: 1000,
        discountAmount: 500,
      );

      final withRate = ReceiptViewModel.fromReceiptResponse(
          response, AppLanguage.en, en,
          localKhrUsdRate: 4000);
      final withoutRate = ReceiptViewModel.fromReceiptResponse(
          response, AppLanguage.en, en,
          localKhrUsdRate: null);

      for (final vm in [withRate, withoutRate]) {
        expect(vm.total, 25000);
        expect(vm.paidAmount, 30000);
        expect(vm.changeAmount, 5000);
        expect(vm.taxAmount, 1000);
        expect(vm.discountAmount, 500);
      }
    });
  });

  group('end-to-end via the Settings provider', () {
    test(
        '5. a rate change saved in Settings changes what a freshly-built '
        'receipt shows, without touching the sale itself', () async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 200));

      final response = ReceiptResponse(
        saleId: 5,
        currency: 'KHR',
        total: 40000,
        paidAmount: 40000,
      );

      await container
          .read(khrUsdExchangeRateProvider.notifier)
          .setRate(4000);
      final vmAt4000 = ReceiptViewModel.fromReceiptResponse(
          response, AppLanguage.en, en,
          localKhrUsdRate: container.read(khrUsdExchangeRateProvider));
      expect(vmAt4000.khrToUsdDisplay!.usdAmount, 10.0);
      expect(vmAt4000.total, 40000);

      await container
          .read(khrUsdExchangeRateProvider.notifier)
          .setRate(4100);
      final vmAt4100 = ReceiptViewModel.fromReceiptResponse(
          response, AppLanguage.en, en,
          localKhrUsdRate: container.read(khrUsdExchangeRateProvider));
      expect(vmAt4100.khrToUsdDisplay!.usdAmount, closeTo(9.756, 0.001));
      expect(vmAt4100.total, 40000,
          reason: 'the sale/receipt total itself must never move');
    });
  });
}
