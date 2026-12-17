import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_qr_menu/core/utils/money_formatter.dart';

void main() {
  group('MoneyFormatter', () {
    test('KHR formats with 0 decimals and the ៛ symbol', () {
      const formatter = MoneyFormatter(
        currencyCode: 'KHR',
        currencySymbol: '៛',
      );
      final formatted = formatter.format(26000);
      expect(formatted, contains('៛'));
      expect(formatted, isNot(contains('.')));
    });

    test(
      'non-zero-decimal currencies format with 2 decimals and their symbol',
      () {
        const formatter = MoneyFormatter(
          currencyCode: 'USD',
          currencySymbol: r'$',
        );
        final formatted = formatter.format(7.5);
        expect(formatted, contains(r'$'));
        expect(formatted, contains('7.50'));
      },
    );

    test(
      'currency symbol always comes from the table response, never hardcoded',
      () {
        const formatter = MoneyFormatter(
          currencyCode: 'EUR',
          currencySymbol: '€',
        );
        expect(formatter.format(10), contains('€'));
      },
    );
  });
}
