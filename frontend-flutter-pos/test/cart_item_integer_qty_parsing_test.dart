import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';

/// Pins how the POS client parses a cart / held-ticket line's quantity TODAY.
///
/// `CartItem.fromJson` reads the quantity with `as int` in both response shapes (the
/// nested local/held-ticket shape reads `qty`, the flattened cart-API shape reads
/// `quantity`). That has two consequences the fractional-quantity work must respect:
///
///  * a whole number must reach an old client as a JSON integer (`2`), because Dart's
///    `jsonDecode` turns `2.0` into a double and `as int` rejects it;
///  * a fractional quantity is rejected, never rounded into the integer field.
///
/// These tests describe current behaviour; they do NOT claim fractional quantities are
/// supported. The rejection tests are a deliberate tripwire: when the later
/// compatibility phase changes the model to carry fractions, they must be rewritten on
/// purpose rather than left to pass or fail by accident. Pure unit tests: no network,
/// no widgets, no backend.
void main() {
  Map<String, dynamic> nestedLine(Object? qty) {
    final json = CartItem.sample().toJson();
    json['qty'] = qty;
    return json;
  }

  Map<String, dynamic> flatLine(Object? quantity) => <String, dynamic>{
        'id': 9,
        'productId': 5,
        'productSku': 'SKU-5',
        'productNameEn': 'Flour',
        'productNameKm': 'ម្សៅ',
        'unitPrice': 2.5,
        'quantity': quantity,
        'discountAmount': 0.0,
      };

  group('whole-number quantity (the legacy-compatible path)', () {
    test('nested shape: qty 2 parses to the int 2', () {
      expect(CartItem.fromJson(nestedLine(2)).qty, 2);
    });

    test('flattened shape: quantity 2 parses to the int 2', () {
      expect(CartItem.fromJson(flatLine(2)).qty, 2);
    });
  });

  group('non-integer quantity is rejected, never rounded', () {
    test('nested shape: 0.375 throws instead of becoming 0', () {
      expect(() => CartItem.fromJson(nestedLine(0.375)), throwsA(isA<TypeError>()));
    });

    test('flattened shape: 1.25 throws instead of becoming 1', () {
      expect(() => CartItem.fromJson(flatLine(1.25)), throwsA(isA<TypeError>()));
    });

    test('a whole number sent as a double (2.0) is also rejected, so the server must send 2 to old clients', () {
      expect(() => CartItem.fromJson(nestedLine(2.0)), throwsA(isA<TypeError>()));
      expect(() => CartItem.fromJson(flatLine(2.0)), throwsA(isA<TypeError>()));
    });
  });
}
