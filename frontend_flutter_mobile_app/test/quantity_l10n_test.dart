// The "Allows fractions" switch and the quantity validation messages exist in every supported locale (English and
// Khmer), are not empty, and differ between the two (a Khmer entry that is a copy of the English one is a missed
// translation).
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations_en.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations_km.dart';

void main() {
  final en = AppLocalizationsEn();
  final km = AppLocalizationsKm();
  final pairs = <String, List<String>>{
    'unitAllowsFractionTitle': [en.unitAllowsFractionTitle, km.unitAllowsFractionTitle],
    'unitAllowsFractionSubtitle': [en.unitAllowsFractionSubtitle, km.unitAllowsFractionSubtitle],
    'quantityErrorInvalid': [en.quantityErrorInvalid, km.quantityErrorInvalid],
    'quantityErrorTooManyDecimals': [en.quantityErrorTooManyDecimals, km.quantityErrorTooManyDecimals],
    'quantityErrorWholeOnly': [en.quantityErrorWholeOnly, km.quantityErrorWholeOnly],
    'quantityErrorNotPositive': [en.quantityErrorNotPositive, km.quantityErrorNotPositive],
    'quantityErrorTooLarge': [en.quantityErrorTooLarge, km.quantityErrorTooLarge],
  };

  pairs.forEach((key, texts) {
    test('$key has English and Khmer text', () {
      expect(texts[0].trim(), isNotEmpty);
      expect(texts[1].trim(), isNotEmpty);
      expect(texts[1], isNot(texts[0]));
    });
  });

  test('the English wording is what the form shows', () {
    expect(en.unitAllowsFractionTitle, 'Allows fractions');
    expect(en.quantityErrorWholeOnly, 'This unit allows whole numbers only');
  });
}
