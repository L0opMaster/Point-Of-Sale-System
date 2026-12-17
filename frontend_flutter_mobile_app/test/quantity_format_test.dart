// formatQuantity is display-only: it never changes the number it is given, and it trims trailing zeros
// (1, 1.25, 1.375), so a receipt line of 0.375 kg is no longer printed as "0".
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/utils/quantity_format.dart';

void main() {
  test('whole numbers have no decimals', () {
    expect(formatQuantity(1), '1');
    expect(formatQuantity(1.0), '1');
    expect(formatQuantity(0), '0');
    expect(formatQuantity(1000000), '1000000');
  });

  test('fractions keep up to three decimals and lose trailing zeros', () {
    expect(formatQuantity(1.25), '1.25');
    expect(formatQuantity(1.375), '1.375');
    expect(formatQuantity(0.375), '0.375');
    expect(formatQuantity(2.5), '2.5');
    expect(formatQuantity(1.2500), '1.25');
    expect(formatQuantity(0.001), '0.001');
  });

  test('floating-point noise is not shown', () {
    expect(formatQuantity(0.1 + 0.2), '0.3');
    expect(formatQuantity(0.3 - 0.1), '0.2');
    expect(formatQuantity(1.0 - 0.9), '0.1');
    expect(formatQuantity(4.35 - 1.2), '3.15');
  });

  test('more decimals than allowed are rounded for display only', () {
    expect(formatQuantity(1.0004), '1');
    expect(formatQuantity(1.9996), '2');
    expect(formatQuantity(0.1234567), '0.123');
    expect(formatQuantity(0.1234567, maxDecimals: 6), '0.123457');
  });

  test('large numbers are written in full, without an exponent', () {
    expect(formatQuantity(1234567.891), '1234567.891');
    expect(formatQuantity(9999999999.5), '9999999999.5');
    expect(formatQuantity(123456789012345), '123456789012345');
    expect(formatQuantity(1e20), '100000000000000000000');
  });

  test('negative numbers keep their sign, and a tiny negative is not shown as -0', () {
    expect(formatQuantity(-1), '-1');
    expect(formatQuantity(-1.5), '-1.5');
    expect(formatQuantity(-0.375), '-0.375');
    expect(formatQuantity(-0.0004), '0');
    expect(formatQuantity(-0.0), '0');
  });

  test('integers and other num inputs are accepted', () {
    expect(formatQuantity(5), '5');
    expect(formatQuantity(-5), '-5');
  });

  test('the given value is never modified', () {
    const original = 0.1 + 0.2;
    final text = formatQuantity(original);
    expect(text, '0.3');
    expect(original, 0.1 + 0.2); // still the exact double
    expect(original == 0.3, isFalse);
  });

  test('NaN and infinity are not turned into numbers', () {
    expect(formatQuantity(double.nan), '-');
    expect(formatQuantity(double.infinity), '-');
  });
}
