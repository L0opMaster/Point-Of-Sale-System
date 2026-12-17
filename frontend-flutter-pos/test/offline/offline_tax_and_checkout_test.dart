import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/storage/offline_database.dart';
import 'package:frontend_flutter_pos/core/utils/tax_calculator.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/offline_checkout_service.dart';

void main() {
  test('TaxCalculator supports exclusive and inclusive modes matching backend rules', () {
    const lines = <TaxLine>[
      TaxLine(netMinor: 1100, rate: 0.10),
    ];

    final excl = TaxCalculator.compute(lines, inclusive: false);
    expect(excl.lines.first.taxableMinor, 1100);
    expect(excl.taxMinor, 110);

    final incl = TaxCalculator.compute(lines, inclusive: true);
    expect(incl.taxMinor, 100);
    expect(incl.lines.first.taxableMinor, 1000);
  });

  test('OfflineCheckoutService creates local OFF receipt, outbox payload, and ReceiptResponse', () async {
    final db = OfflineDatabase.inMemory();
    await db.open();
    addTearDown(db.close);

    await db.replaceBootstrapSnapshot(
      storeId: 1,
      settingsJson: <String, dynamic>{
        'businessName': 'MenaLeab Shop',
        'businessAddress': 'St 271',
        'currency': 'USD',
        'taxInclusive': false,
        'exchangeRateKhr': 4100,
      },
      categoriesJson: const <Map<String, dynamic>>[],
      productsJson: const <Map<String, dynamic>>[],
      paymentMethodsJson: const <Map<String, dynamic>>[],
      customersJson: const <Map<String, dynamic>>[],
      generatedAt: '2026-12-16T09:00:00Z',
    );

    final product = Product(
      id: 9,
      sku: 'TEA-1',
      barcode: '888',
      nameEn: 'Green Tea',
      nameKm: 'តែបៃតង',
      cost: 2.50,
      price: 5.00,
      taxRate: 0.10,
      taxEnabled: true,
      effectiveTaxRate: 0.10,
      active: true,
      categoryId: 1,
    );

    final cart = CartState(
      items: <CartItem>[
        CartItem(
          id: 'item-1',
          product: product,
          qty: 2,
          addedAt: 1000,
        ),
      ],
    );

    final checkout = OfflineCheckoutService(database: db);
    final res = await checkout.completeOfflineCheckout(
      clientRef: 'offline-checkout-1',
      terminalId: 'POS-ABCD-99',
      storeId: 1,
      shiftId: 4,
      cashierName: 'Sokha',
      cart: cart,
      saleLinesPayload: <Map<String, dynamic>>[
        <String, dynamic>{'productId': 9, 'quantity': 2},
      ],
      paymentsPayload: <Map<String, dynamic>>[
        <String, dynamic>{'method': 'CASH', 'amount': 15.00},
      ],
      customerId: null,
    );

    expect(res.record.offlineReceiptRef, startsWith('OFF-POSA-'));
    expect(res.saleResponse.invoiceNumber, res.record.offlineReceiptRef);
    expect(res.saleResponse.grandTotal, 11.00); // 10.00 + 10% tax
    expect(res.receiptResponse.businessName, 'MenaLeab Shop');
    expect(res.receiptResponse.taxAmount, 1.00);
    expect(res.receiptResponse.changeAmount, 4.00);

    final counts = await db.getOutboxCounts();
    expect(counts.pending, 1);
  });
}
