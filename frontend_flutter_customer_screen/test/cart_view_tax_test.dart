// The customer display mirrors the POS's totals: it must never invent tax of
// its own, and — like every other screen and receipt — it hides the Tax row
// when no tax is charged (Global Tax off, or nothing taxable in the cart).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_customer_screen/features/display/models/display_message.dart';
import 'package:frontend_flutter_customer_screen/features/display/widgets/cart_view.dart';

CartSnapshot _snapshot({
  required double taxAmount,
  double discountAmount = 0,
  double loyaltyAmount = 0,
}) => CartSnapshot(
  orderMode: 'dineIn',
  items: const [
    CartItemSnapshot(
      nameEn: 'Coffee',
      nameKm: 'កាហ្វេ',
      qty: 1,
      unitPrice: 100,
      lineTotal: 100,
    ),
  ],
  subtotal: 100,
  taxAmount: taxAmount,
  discountAmount: discountAmount,
  loyaltyAmount: loyaltyAmount,
  total: 100 - discountAmount - loyaltyAmount + taxAmount,
  currencySymbol: r'$',
);

Future<void> _pump(WidgetTester tester, CartSnapshot cart) => tester.pumpWidget(
  MaterialApp(home: Scaffold(body: CartView(cart: cart))),
);

void main() {
  testWidgets('shows Subtotal, Tax and Total when tax is charged', (
    tester,
  ) async {
    await _pump(tester, _snapshot(taxAmount: 10));

    expect(find.text('Subtotal'), findsOneWidget);
    expect(find.text('Tax'), findsOneWidget);
    expect(find.text(r'$10.00'), findsWidgets);
    expect(find.text(r'$110.00'), findsWidgets);
  });

  testWidgets('hides the Tax row entirely when no tax is charged', (
    tester,
  ) async {
    await _pump(tester, _snapshot(taxAmount: 0));

    expect(find.text('Tax'), findsNothing);
    expect(find.text('Subtotal'), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
  });

  testWidgets('a discounted, taxed cart lists Subtotal, Discount, Tax, Total', (
    tester,
  ) async {
    // 100 - 20 = 80 taxable, tax 8, total 88.
    await _pump(tester, _snapshot(taxAmount: 8, discountAmount: 20));

    expect(find.text('Subtotal'), findsOneWidget);
    expect(find.text('Discount'), findsOneWidget);
    expect(find.text('Tax'), findsOneWidget);
    expect(find.text(r'$88.00'), findsWidgets);
  });
}
