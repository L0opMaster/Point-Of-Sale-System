import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/qr_order_badge.dart';

import 'test_l10n_helper.dart';

void main() {
  group('HeldOrder.orderSource', () {
    test('isQrSelfOrder is true only for CUSTOMER', () {
      final qrOrder = HeldOrder.fromJson(const {
        'id': 1,
        'status': 'open',
        'orderSource': 'CUSTOMER',
      });
      final posOrder = HeldOrder.fromJson(const {
        'id': 2,
        'status': 'open',
        'orderSource': 'POS',
      });
      final waiterOrder = HeldOrder.fromJson(const {
        'id': 4,
        'status': 'open',
        'orderSource': 'WAITER',
      });
      final legacyOrder = HeldOrder.fromJson(const {
        'id': 3,
        'status': 'open',
      });

      expect(qrOrder.isQrSelfOrder, isTrue);
      expect(posOrder.isQrSelfOrder, isFalse);
      expect(waiterOrder.isQrSelfOrder, isFalse);
      // Tickets created before this field existed (or held offline) must
      // not be mistaken for QR orders.
      expect(legacyOrder.isQrSelfOrder, isFalse);
    });

    test('round-trips through toJson', () {
      final order = HeldOrder.fromJson(const {
        'id': 1,
        'status': 'open',
        'orderSource': 'CUSTOMER',
      });
      expect(order.toJson()['orderSource'], 'CUSTOMER');
    });
  });

  group('QrOrderBadge', () {
    testWidgets('renders the localized QR ORDER label', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: Scaffold(body: QrOrderBadge()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('QR ORDER'), findsOneWidget);
      expect(find.byIcon(Icons.qr_code_2), findsOneWidget);
    });
  });
}
