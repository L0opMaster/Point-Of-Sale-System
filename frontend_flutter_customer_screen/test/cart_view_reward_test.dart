// The customer display has no backend of its own — see
// display_message.dart's own doc comments — so a redeemed loyalty reward's
// cash value and already-resolved name arrive ready-made in the POS's
// broadcast rather than being looked up here. These tests cover parsing
// that wire data and the "Reward Applied" row it produces on CartView.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_customer_screen/features/display/models/display_message.dart';
import 'package:frontend_flutter_customer_screen/features/display/widgets/cart_view.dart';

CartSnapshot _snapshot({
  double loyaltyAmount = 0,
  String? redeemedRewardNameEn,
  String? redeemedRewardNameKm,
  double discountAmount = 0,
}) => CartSnapshot(
  orderMode: 'dineIn',
  items: const [
    CartItemSnapshot(
      nameEn: 'Iced Latte',
      nameKm: 'កាហ្វេទឹកកក',
      qty: 1,
      unitPrice: 3.5,
      lineTotal: 3.5,
    ),
  ],
  subtotal: 3.5,
  taxAmount: 0.35,
  discountAmount: discountAmount,
  total: 3.85 - loyaltyAmount,
  currencySymbol: r'$',
  loyaltyAmount: loyaltyAmount,
  redeemedRewardNameEn: redeemedRewardNameEn,
  redeemedRewardNameKm: redeemedRewardNameKm,
);

Future<void> _pump(WidgetTester tester, CartSnapshot cart) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: CartView(cart: cart)),
    ),
  );
}

void main() {
  group('CartSnapshot.fromJson', () {
    test('parses the loyalty amount and reward name the POS sends', () {
      final cart = CartSnapshot.fromJson({
        'orderMode': 'dineIn',
        'items': <dynamic>[],
        'subtotal': 10.0,
        'taxAmount': 1.0,
        'discountAmount': 0.0,
        'total': 7.0,
        'currencySymbol': r'$',
        'loyaltyAmount': 3.0,
        'redeemedRewardNameEn': 'Free Iced Latte',
        'redeemedRewardNameKm': 'កាហ្វេទឹកកកឥតគិតថ្លៃ',
      });

      expect(cart.loyaltyAmount, 3.0);
      expect(cart.redeemedRewardNameEn, 'Free Iced Latte');
      expect(cart.redeemedRewardNameKm, 'កាហ្វេទឹកកកឥតគិតថ្លៃ');
    });

    test('an older POS build that never sends these fields at all parses '
        'as "no reward" rather than throwing', () {
      final cart = CartSnapshot.fromJson({
        'orderMode': 'dineIn',
        'items': <dynamic>[],
        'subtotal': 10.0,
        'taxAmount': 1.0,
        'discountAmount': 0.0,
        'total': 11.0,
        'currencySymbol': r'$',
      });

      expect(cart.loyaltyAmount, 0);
      expect(cart.redeemedRewardNameEn, isNull);
      expect(cart.redeemedRewardNameKm, isNull);
    });
  });

  group('CartView reward row', () {
    testWidgets('no reward redeemed → no reward row at all', (tester) async {
      await _pump(tester, _snapshot());

      expect(find.textContaining('Reward'), findsNothing);
    });

    testWidgets('a redeemed reward shows its name and the amount taken off', (
      tester,
    ) async {
      await _pump(
        tester,
        _snapshot(loyaltyAmount: 3.5, redeemedRewardNameEn: 'Free Iced Latte'),
      );

      expect(find.text('Reward: Free Iced Latte'), findsOneWidget);
      expect(find.text(r'-$3.50'), findsOneWidget);
    });

    testWidgets('a reward with no name (should not normally happen, but the '
        'field is nullable) falls back to a generic label instead of '
        'showing blank', (tester) async {
      await _pump(tester, _snapshot(loyaltyAmount: 2.0));

      expect(find.text('Reward Applied'), findsOneWidget);
      expect(find.text(r'-$2.00'), findsOneWidget);
    });

    testWidgets('the discount row and the reward row are independent — '
        'both can show at once', (tester) async {
      await _pump(
        tester,
        _snapshot(
          discountAmount: 1.0,
          loyaltyAmount: 3.5,
          redeemedRewardNameEn: 'Free Iced Latte',
        ),
      );

      expect(find.text(r'-$1.00'), findsOneWidget, reason: 'the discount row');
      expect(find.text(r'-$3.50'), findsOneWidget, reason: 'the reward row');
    });

    testWidgets('a very long reward name does not overflow the row', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await _pump(
        tester,
        _snapshot(
          loyaltyAmount: 3.5,
          redeemedRewardNameEn:
              'Free Large Iced Caramel Macchiato With Extra Shot And Oat Milk',
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
    });
  });
}
