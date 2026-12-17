import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/pos/models/dining_session_models.dart';

/// A realistic `GET /api/pos/dining-sessions/{id}` response for "Table 1:
/// Order #101/#102/#103 -> one DiningSession -> one openBill", matching the
/// backend's `DiningSessionDtos.DiningSessionResponse` shape exactly.
Map<String, dynamic> _sessionJson() => {
      'id': 501,
      'tableId': 1,
      'tableNumber': 'T1',
      'status': 'OPEN',
      'openedAt': '2026-08-28T01:58:03.964271204Z',
      'closedAt': null,
      'openedByName': 'Cashier User',
      'orders': [
        {
          'saleId': 101,
          'saleNumber': 'TKT-2026-00101',
          'status': 'HOLD',
          'orderSource': 'WAITER',
          'grandTotal': 5.00,
          'createdAt': '2026-08-28T01:58:03.982455784Z',
          'sentToKitchen': true,
        },
        {
          'saleId': 102,
          'saleNumber': 'TKT-2026-00102',
          'status': 'HOLD',
          'orderSource': 'WAITER',
          'grandTotal': 4.00,
          'createdAt': '2026-08-28T01:58:04.131331675Z',
          'sentToKitchen': true,
        },
        {
          'saleId': 103,
          'saleNumber': 'TKT-2026-00103',
          'status': 'HOLD',
          'orderSource': 'CUSTOMER',
          'grandTotal': 2.50,
          'createdAt': '2026-08-28T01:58:04.300000000Z',
          'sentToKitchen': false,
        },
      ],
      'openBill': {
        'items': [
          {
            'saleId': 101,
            'saleNumber': 'TKT-2026-00101',
            'productId': 435,
            'productNameEn': 'Lifecycle Coffee',
            'quantity': 2,
            'unitPrice': 2.50,
            'lineTotal': 5.00,
            'modifierSummary': 'Sugar Level: 50%',
            'note': null,
          },
          {
            'saleId': 102,
            'saleNumber': 'TKT-2026-00102',
            'productId': 436,
            'productNameEn': 'Lifecycle Cake',
            'quantity': 1,
            'unitPrice': 4.00,
            'lineTotal': 4.00,
            'modifierSummary': null,
            'note': 'no candles',
          },
          {
            'saleId': 103,
            'saleNumber': 'TKT-2026-00103',
            'productId': 435,
            'productNameEn': 'Lifecycle Coffee',
            'quantity': 1,
            'unitPrice': 2.50,
            'lineTotal': 2.50,
            'modifierSummary': 'Sugar Level: 100%, Toppings: Pearl',
            'note': null,
          },
        ],
        'subtotal': 11.50,
        'taxAmount': 0.00,
        'grandTotal': 11.50,
        'paidAmount': 0,
        'balanceDue': 11.50,
        'currency': 'USD',
      },
    };

void main() {
  group('DiningSessionBillItem.fromJson', () {
    test('parses every field, including modifier summary', () {
      final item = DiningSessionBillItem.fromJson({
        'saleId': 101,
        'saleNumber': 'TKT-2026-00101',
        'productId': 435,
        'productNameEn': 'Lifecycle Coffee',
        'quantity': 2,
        'unitPrice': 2.50,
        'lineTotal': 5.00,
        'modifierSummary': 'Sugar Level: 50%',
        'note': 'extra ice',
      });

      expect(item.saleId, 101);
      expect(item.saleNumber, 'TKT-2026-00101');
      expect(item.productId, 435);
      expect(item.productNameEn, 'Lifecycle Coffee');
      expect(item.quantity, 2.0);
      expect(item.unitPrice, 2.50);
      expect(item.lineTotal, 5.00);
      expect(item.modifierSummary, 'Sugar Level: 50%');
      expect(item.note, 'extra ice');
    });

    test('missing optional fields fall back to null/zero, not a crash', () {
      final item = DiningSessionBillItem.fromJson({'saleId': 101});

      expect(item.saleId, 101);
      expect(item.saleNumber, isNull);
      expect(item.productId, isNull);
      expect(item.quantity, 0);
      expect(item.unitPrice, 0);
      expect(item.lineTotal, 0);
      expect(item.modifierSummary, isNull);
      expect(item.note, isNull);
    });
  });

  group('DiningSessionOpenBill.fromJson', () {
    test('aggregates items and totals from a combined bill', () {
      final bill = DiningSessionOpenBill.fromJson(
          _sessionJson()['openBill'] as Map<String, dynamic>);

      expect(bill.items, hasLength(3));
      expect(bill.items.map((i) => i.saleId), [101, 102, 103]);
      expect(bill.subtotal, 11.50);
      expect(bill.taxAmount, 0.00);
      expect(bill.grandTotal, 11.50);
      expect(bill.paidAmount, 0);
      expect(bill.balanceDue, 11.50);
      expect(bill.currency, 'USD');
    });

    test('empty items list is safe (no orders billable yet)', () {
      final bill = DiningSessionOpenBill.fromJson({
        'items': [],
        'subtotal': 0,
        'taxAmount': 0,
        'grandTotal': 0,
        'paidAmount': 0,
        'balanceDue': 0,
        'currency': 'USD',
      });
      expect(bill.items, isEmpty);
      expect(bill.balanceDue, 0);
    });
  });

  group('DiningSessionOrderSummary.fromJson', () {
    test('parses a WAITER order summary', () {
      final order = DiningSessionOrderSummary.fromJson(
          (_sessionJson()['orders'] as List).first as Map<String, dynamic>);

      expect(order.saleId, 101);
      expect(order.saleNumber, 'TKT-2026-00101');
      expect(order.status, 'HOLD');
      expect(order.orderSource, 'WAITER');
      expect(order.grandTotal, 5.00);
      expect(order.createdAt, '2026-08-28T01:58:03.982455784Z');
      expect(order.sentToKitchen, isTrue);
    });

    test('parses a CUSTOMER (QR) order summary that has not been sent yet', () {
      final order = DiningSessionOrderSummary.fromJson(
          (_sessionJson()['orders'] as List).last as Map<String, dynamic>);

      expect(order.saleId, 103);
      expect(order.orderSource, 'CUSTOMER');
      expect(order.sentToKitchen, isFalse);
    });

    test('missing sentToKitchen defaults to false, not a crash', () {
      final order =
          DiningSessionOrderSummary.fromJson({'saleId': 104, 'status': 'HOLD'});

      expect(order.sentToKitchen, isFalse);
    });
  });

  group('DiningSession.fromJson', () {
    test(
      'maps Table 1 / Order #101+#102+#103 into one session with one combined open bill',
      () {
        final session = DiningSession.fromJson(_sessionJson());

        // ── Session identity ──
        expect(session.id, 501);
        expect(session.tableId, 1);
        expect(session.tableNumber, 'T1');
        expect(session.status, 'OPEN');
        expect(session.isOpen, isTrue);
        expect(session.openedByName, 'Cashier User');
        expect(session.closedAt, isNull);

        // ── Orders: every underlying Sale kept as its own entry, never merged ──
        expect(session.orders, hasLength(3));
        expect(
          session.orders.map((o) => o.saleId),
          containsAll([101, 102, 103]),
        );
        expect(
          session.orders.map((o) => o.saleNumber),
          containsAll(['TKT-2026-00101', 'TKT-2026-00102', 'TKT-2026-00103']),
        );
        expect(
          session.orders.map((o) => o.orderSource),
          containsAll(['WAITER', 'CUSTOMER']),
        );

        // ── Open bill: the combined aggregate, with modifier summaries intact ──
        final bill = session.openBill;
        expect(bill, isNotNull);
        expect(bill!.items, hasLength(3));
        expect(bill.grandTotal, 11.50);
        expect(bill.balanceDue, 11.50);
        expect(
          bill.items
              .firstWhere((i) => i.saleId == 101)
              .modifierSummary,
          'Sugar Level: 50%',
        );
        expect(
          bill.items
              .firstWhere((i) => i.saleId == 103)
              .modifierSummary,
          'Sugar Level: 100%, Toppings: Pearl',
        );
      },
    );

    test('status is CLOSED once the bill is settled', () {
      final json = _sessionJson();
      json['status'] = 'CLOSED';
      json['closedAt'] = '2026-08-28T02:10:00.000000000Z';

      final session = DiningSession.fromJson(json);

      expect(session.status, 'CLOSED');
      expect(session.isOpen, isFalse);
      expect(session.closedAt, '2026-08-28T02:10:00.000000000Z');
    });

    test('a session with no orders yet has an empty orders list and no crash', () {
      final session = DiningSession.fromJson({
        'id': 900,
        'tableId': 9,
        'tableNumber': 'T9',
        'status': 'OPEN',
      });

      expect(session.orders, isEmpty);
      expect(session.openBill, isNull);
    });
  });
}
