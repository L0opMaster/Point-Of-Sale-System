// The quantity still to arrive on a purchase-order line is sent back to the server by the Receive goods dialog, which
// pre-fills it from this getter. Purchasing documents hold at most 3 decimals (V161) and the server refuses anything wider,
// so the getter must return the exact decimal difference: with plain double arithmetic 0.3 - 0.1 is
// 0.19999999999999998, which the dialog would send untouched and the server would reject.
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/models/inventory_models.dart';

PurchaseOrderLine _line(double quantity, double? received) => PurchaseOrderLine(
      productId: 1,
      quantity: quantity,
      receivedQuantity: received,
      unitCost: 1,
    );

void main() {
  test('open quantity keeps the third decimal (documents hold 3 dp since V161)', () {
    expect(_line(1.125, 0).openQuantity, 1.125);
    expect(_line(1.125, 0.5).openQuantity, 0.625);
    expect(_line(2.375, 1.125).openQuantity, 1.25);
    expect(_line(0.3, 0.1).openQuantity, 0.2);
  });

  test('open quantity is the exact decimal difference, not a floating-point artefact', () {
    expect(_line(0.3, 0.1).openQuantity, 0.2);
    expect(_line(1.0, 0.9).openQuantity, 0.1);
    expect(_line(2.2, 1.1).openQuantity, 1.1);
    expect(_line(10, 3.3).openQuantity, 6.7);
    expect(_line(5.5, 2.2).openQuantity, 3.3);
  });

  test('open quantity text has at most three decimals', () {
    for (final pair in const [
      [0.3, 0.1],
      [1.0, 0.9],
      [4.35, 1.2],
      [7.7, 3.3],
    ]) {
      final text = _line(pair[0], pair[1]).openQuantity.toString();
      final decimals = text.contains('.') ? text.split('.').last.length : 0;
      expect(decimals <= 3, isTrue, reason: '${pair[0]} - ${pair[1]} gave "$text"');
    }
  });

  test('nothing received yet, fully received and over-received lines', () {
    expect(_line(5, null).openQuantity, 5);
    expect(_line(5, 5).openQuantity, 0);
    expect(_line(5, 6).openQuantity, 0);
  });
}
