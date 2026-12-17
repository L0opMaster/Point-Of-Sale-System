// The quantity input rules the inventory/purchasing/transfer/count forms apply while typing and on submit. They mirror
// the backend's QuantityMath: at most 3 decimals, whole numbers only for a unit that does not allow fractions, a sign only
// where stock may go down (adjustments, counts), trailing zeros ignored.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/utils/quantity_input.dart';

TextEditingValue _v(String text) => TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));

String _typed(List<TextInputFormatter> formatters, String from, String to) {
  var value = _v(from);
  final next = _v(to);
  for (final f in formatters) {
    value = f.formatEditUpdate(value, next);
  }
  return value.text;
}

void main() {
  group('checkQuantityText', () {
    test('accepts plain whole and fractional numbers up to 3 decimals', () {
      for (final t in ['1', '0', '12', '1.5', '0.001', '123.456', '.5', '5.', '007']) {
        expect(checkQuantityText(t), isNull, reason: t);
      }
    });

    test('rejects more than 3 real decimals, ignores trailing zeros like the server', () {
      expect(checkQuantityText('1.2345'), QuantityIssue.tooManyDecimals);
      expect(checkQuantityText('0.0001'), QuantityIssue.tooManyDecimals);
      expect(checkQuantityText('1.2500'), isNull);
      expect(checkQuantityText('2.000000'), isNull);
    });

    test('whole-only unit: only whole numbers, 2.0 is fine, 2.5 is not', () {
      expect(checkQuantityText('2', allowsFraction: false), isNull);
      expect(checkQuantityText('2.0', allowsFraction: false), isNull);
      expect(checkQuantityText('2.000', allowsFraction: false), isNull);
      expect(checkQuantityText('2.5', allowsFraction: false), QuantityIssue.wholeOnly);
      expect(checkQuantityText('0.001', allowsFraction: false), QuantityIssue.wholeOnly);
    });

    test('empty / garbage / minus sign', () {
      expect(checkQuantityText(''), QuantityIssue.empty);
      expect(checkQuantityText('  '), QuantityIssue.empty);
      expect(checkQuantityText('', required: false), isNull);
      for (final t in ['abc', '1,5', '1.2.3', '-', '.', '1e3', '--1']) {
        expect(checkQuantityText(t), QuantityIssue.invalid, reason: t);
      }
      expect(checkQuantityText('-1'), QuantityIssue.invalid, reason: 'unsigned field');
      expect(checkQuantityText('-1.5', signed: true), isNull);
      expect(checkQuantityText('-', signed: true), QuantityIssue.invalid);
    });

    test('requirePositive rejects zero in every spelling, and negatives', () {
      for (final t in ['0', '0.0', '0.000', '.0', '000']) {
        expect(checkQuantityText(t, requirePositive: true), QuantityIssue.notPositive, reason: t);
      }
      expect(checkQuantityText('0.001', requirePositive: true), isNull);
      expect(checkQuantityText('-2', signed: true, requirePositive: true), QuantityIssue.notPositive);
    });

    test('too many integer digits (the backend caps a document quantity at 19)', () {
      expect(checkQuantityText('1' * 19), isNull);
      expect(checkQuantityText('1' * 20), QuantityIssue.tooLarge);
      expect(checkQuantityText('${'0' * 30}5'), isNull, reason: 'leading zeros are not digits');
    });
  });

  group('quantityInputFormatters', () {
    test('a 4th decimal is refused, 3 are fine', () {
      final f = quantityInputFormatters();
      expect(_typed(f, '1.23', '1.234'), '1.234');
      expect(_typed(f, '1.234', '1.2345'), '1.234');
      expect(_typed(f, '', '0.5'), '0.5');
      expect(_typed(f, '', '.5'), '.5');
    });

    test('a pasted value that breaks the rule is refused whole', () {
      final f = quantityInputFormatters();
      expect(_typed(f, '1', '12.34567'), '1');
      expect(_typed(f, '1', 'abc'), '1');
      expect(_typed(f, '1', '1,5'), '1');
      expect(_typed(f, '1', '-1'), '1', reason: 'unsigned');
    });

    test('whole-only: no decimal point at all', () {
      final f = quantityInputFormatters(allowsFraction: false);
      expect(_typed(f, '2', '25'), '25');
      expect(_typed(f, '2', '2.'), '2');
      expect(_typed(f, '2', '2.5'), '2');
    });

    test('signed fields take a leading minus', () {
      final f = quantityInputFormatters(signed: true);
      expect(_typed(f, '', '-'), '-');
      expect(_typed(f, '-', '-2.5'), '-2.5');
      expect(_typed(f, '-2.5', '-2.5555'), '-2.5');
      expect(_typed(f, '2', '2-'), '2');
      final whole = quantityInputFormatters(allowsFraction: false, signed: true);
      expect(_typed(whole, '-2', '-2.'), '-2');
    });

    test('whatever the formatter lets through is never a shape the validator calls too-many-decimals or whole-only', () {
      final f = quantityInputFormatters();
      for (final to in ['1.234', '0.5', '99999.999', '5.']) {
        final out = _typed(f, '', to);
        expect(checkQuantityText(out), isNull, reason: to);
      }
    });
  });
}
