import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/receipt_models.dart';

CartItem _item(int qty, double? perUnit) => CartItem(
      id: 'i',
      product: CartItem.sample().product,
      qty: qty,
      addedAt: 0,
      discountAmount: perUnit,
    );

void main() {
  group('held ticket payload', () {
    test('sends the line discount as a total in "discount"', () {
      final json = _item(3, 0.5).toHeldTicketJson();
      expect(json['discount'], 1.5);
      expect(json['discountAmount'], 0.5);
    });

    test('rounds to cents and leaves "discount" out when there is none', () {
      expect(_item(3, 0.3333).toHeldTicketJson()['discount'], 1.0);
      expect(_item(2, null).toHeldTicketJson().containsKey('discount'), isFalse);
      expect(_item(2, 0).toHeldTicketJson().containsKey('discount'), isFalse);
    });
  });

  group('receipt of a voided sale', () {
    test('reads who voided it, why and who approved', () {
      final r = ReceiptResponse.fromJson({
        'saleId': 7,
        'status': 'REFUNDED',
        'voided': true,
        'voidedAt': '2026-10-19T03:00:00Z',
        'voidReason': 'wrong order',
        'voidedBy': 'Cashier One',
        'voidApprover': 'Manager Two',
      });
      expect(r.voided, isTrue);
      expect(r.voidReason, 'wrong order');
      expect(r.voidedBy, 'Cashier One');
      expect(r.voidApprover, 'Manager Two');
    });

    test('an ordinary refund is not marked voided', () {
      final r = ReceiptResponse.fromJson({'saleId': 8, 'status': 'REFUNDED'});
      expect(r.voided, isFalse);
      expect(r.voidReason, isNull);
    });
  });
}
