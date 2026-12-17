import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/unit_models.dart';

void main() {
  Map<String, dynamic> json([bool? flag]) => {
        'id': 1,
        'code': 'BOX',
        'symbol': 'box',
        'baseUnitGroup': 'COUNT',
        if (flag != null) 'allowsFraction': flag,
      };

  test('allowsFraction is read from the server', () {
    expect(Unit.fromJson(json(false)).allowsFraction, isFalse);
    expect(Unit.fromJson(json(true)).allowsFraction, isTrue);
  });

  test('an older server without the field blocks nothing client-side', () {
    expect(Unit.fromJson(json()).allowsFraction, isTrue);
  });
}
