// A new product's opening stock is sent with the store it goes to (`storeId`); with no store chosen nothing is sent
// and the server uses the caller's own store (or answers 400) - the app never picks a store for the user.
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/product_models.dart';

void main() {
  test('opening stock carries the store it is for', () {
    final json = Product.sample().copyWith(stock: 5).toJson();
    expect(json.containsKey('storeId'), isFalse, reason: 'no store chosen: none sent');
    final withStore = Product(
      id: 0,
      sku: 'S',
      barcode: 'B',
      nameEn: 'N',
      nameKm: 'N',
      cost: 1,
      price: 1,
      taxRate: 0,
      active: true,
      categoryId: 1,
      stock: 5,
      openingStockStoreId: 7,
    ).toJson();
    expect(withStore['storeId'], 7);
    expect(withStore['initialStock'], 5);
  });
}
