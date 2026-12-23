import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_customer_screen/core/l10n/app_strings.dart';
import 'package:frontend_flutter_customer_screen/core/providers/language_provider.dart';
import 'package:frontend_flutter_customer_screen/core/utils/pairing_qr_data.dart';

void main() {
  group('Display currency and rounding guards', () {
    test('does not show negative zero for tiny negative float dust', () {
      expect(formatDisplayMoney('\$', -0.001), '\$0.00');
      expect(formatDisplayMoney('៛', -0.4), '៛0');
      expect(formatDisplayMoney('\$', -1.25), '-\$1.25');
      expect(formatDisplayMoney('៛', -1500), '-៛1,500');
    });

    test('handles zero-decimal currencies uniformly', () {
      expect(formatDisplayMoney('VND ', 12500), 'VND 12,500');
      expect(formatDisplayMoney('¥', 500), '¥500');
      expect(isPositiveDisplayAmount('\$', 0.004), isFalse);
      expect(isPositiveDisplayAmount('\$', 0.01), isTrue);
      expect(isPositiveDisplayAmount('៛', 0.4), isFalse);
      expect(isPositiveDisplayAmount('៛', 1.0), isTrue);
    });

    test('localizes split payment method codes cleanly', () {
      const en = AppStrings(AppLanguage.en);
      const km = AppStrings(AppLanguage.km);
      expect(en.paymentMethodLabel('CASH'), 'Cash');
      expect(km.paymentMethodLabel('CASH'), 'សាច់ប្រាក់');
      expect(en.paymentMethodLabel('QR_KHQR'), 'KHQR');
    });
  });

  group('PairingQrData.validate', () {
    test('accepts scheme-less host:port server overrides', () {
      const data = PairingQrData(
        type: PairingQrType.customerDisplay,
        server: '192.168.1.50:8081',
        sessionCode: '7KMX4P2R',
      );
      expect(data.validate(), isTrue);
    });
  });
}
