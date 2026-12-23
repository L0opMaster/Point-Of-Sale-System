import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/pos/models/qr_order_event.dart';

void main() {
  group('QrOrderEvent.fromJson', () {
    test('parses a NEW_QR_ORDER event', () {
      final event = QrOrderEvent.fromJson(const {
        'type': 'NEW_QR_ORDER',
        'saleId': 1024,
        'saleNumber': 'TKT-2026-01024',
        'tableId': 15,
        'tableNumber': 'T05',
        'section': 'First Floor',
        'itemCount': 4,
        'deltaItemCount': 4,
        'grandTotal': 26000.00,
        'currency': 'KHR',
        'timestamp': '2026-08-20T10:15:30Z',
      });

      expect(event.type, QrOrderEventType.newOrder);
      expect(event.saleId, 1024);
      expect(event.saleNumber, 'TKT-2026-01024');
      expect(event.tableId, 15);
      expect(event.tableNumber, 'T05');
      expect(event.section, 'First Floor');
      expect(event.itemCount, 4);
      expect(event.deltaItemCount, 4);
      expect(event.grandTotal, 26000.0);
      expect(event.currency, 'KHR');
      // .toLocal(): the wire value is always UTC (see fromJson's doc
      // comment) — parsed events carry local wall-clock time so display
      // code never needs to convert (or forget to).
      expect(event.timestamp, DateTime.parse('2026-08-20T10:15:30Z').toLocal());
      expect(event.timestamp.isUtc, isFalse);
    });

    test('parses HELD_TICKETS_UPDATED and keeps timestamped dedupeKey', () {
      final first = QrOrderEvent.fromJson(const {
        'type': 'HELD_TICKETS_UPDATED',
        'saleId': 88,
        'saleNumber': 'H-088',
        'timestamp': '2026-12-23T09:00:00Z',
      });
      final second = QrOrderEvent.fromJson(const {
        'type': 'HELD_TICKETS_UPDATED',
        'saleId': 88,
        'saleNumber': 'H-088',
        'timestamp': '2026-12-23T09:00:05Z',
      });

      expect(first.type, QrOrderEventType.heldTicketsUpdated);
      expect(first.dedupeKey, isNot(second.dedupeKey));
    });

    test('parses a NEW_ORDER event (order-notifications bell) with orderSource', () {
      final event = QrOrderEvent.fromJson(const {
        'type': 'NEW_ORDER',
        'saleId': 2048,
        'saleNumber': 'TKT-2026-02048',
        'tableId': 7,
        'tableNumber': 'T07',
        'orderSource': 'CUSTOMER',
        'itemCount': 3,
        'deltaItemCount': 3,
        'grandTotal': 18000.00,
        'currency': 'KHR',
        'timestamp': '2026-08-20T10:30:00Z',
      });

      expect(event.type, QrOrderEventType.orderNotification);
      expect(event.orderSource, 'CUSTOMER');
    });

    test('orderSource is null when the wire payload omits it (older backend)', () {
      final event = QrOrderEvent.fromJson(const {
        'type': 'NEW_QR_ORDER',
        'saleId': 1,
        'saleNumber': 'A',
        'tableId': 1,
        'tableNumber': 'T1',
        'itemCount': 1,
        'deltaItemCount': 1,
        'grandTotal': 1.0,
        'currency': 'KHR',
        'timestamp': '2026-08-20T10:00:00Z',
      });

      expect(event.orderSource, isNull);
    });

    test('parses a QR_ORDER_UPDATED event', () {
      final event = QrOrderEvent.fromJson(const {
        'type': 'QR_ORDER_UPDATED',
        'saleId': 1024,
        'saleNumber': 'TKT-2026-01024',
        'tableId': 15,
        'tableNumber': 'T05',
        'itemCount': 6,
        'deltaItemCount': 2,
        'grandTotal': 39000.00,
        'currency': 'KHR',
        'timestamp': '2026-08-20T10:20:00Z',
      });

      expect(event.type, QrOrderEventType.orderUpdated);
      expect(event.deltaItemCount, 2);
      expect(event.itemCount, 6);
      expect(event.section, isNull);
    });

    test('falls back to unknown for an unrecognized type instead of throwing',
        () {
      final event = QrOrderEvent.fromJson(const {
        'type': 'SOMETHING_FUTURE',
        'saleId': 1,
        'saleNumber': 'X',
        'tableId': 1,
        'tableNumber': 'T1',
        'itemCount': 1,
        'deltaItemCount': 1,
        'grandTotal': 1.0,
        'currency': 'KHR',
        'timestamp': '2026-08-20T10:20:00Z',
      });

      expect(event.type, QrOrderEventType.unknown);
    });

    test('dedupeKey combines saleId and timestamp', () {
      final a = QrOrderEvent.fromJson(const {
        'type': 'NEW_QR_ORDER',
        'saleId': 42,
        'saleNumber': 'A',
        'tableId': 1,
        'tableNumber': 'T1',
        'itemCount': 1,
        'deltaItemCount': 1,
        'grandTotal': 1.0,
        'currency': 'KHR',
        'timestamp': '2026-08-20T10:00:00Z',
      });
      final sameKey = QrOrderEvent.fromJson(const {
        'type': 'NEW_QR_ORDER',
        'saleId': 42,
        'saleNumber': 'A',
        'tableId': 1,
        'tableNumber': 'T1',
        'itemCount': 1,
        'deltaItemCount': 1,
        'grandTotal': 1.0,
        'currency': 'KHR',
        'timestamp': '2026-08-20T10:00:00Z',
      });
      final differentTimestamp = QrOrderEvent.fromJson(const {
        'type': 'QR_ORDER_UPDATED',
        'saleId': 42,
        'saleNumber': 'A',
        'tableId': 1,
        'tableNumber': 'T1',
        'itemCount': 2,
        'deltaItemCount': 1,
        'grandTotal': 2.0,
        'currency': 'KHR',
        'timestamp': '2026-08-20T10:05:00Z',
      });

      expect(a.dedupeKey, sameKey.dedupeKey);
      expect(a.dedupeKey, isNot(differentTimestamp.dedupeKey));
    });

    test('parses ORDER_ACCEPTED and ORDER_REJECTED events with saleId dedupeKey', () {
      final accepted = QrOrderEvent.fromJson(const {
        'type': 'ORDER_ACCEPTED',
        'saleId': 55,
        'saleNumber': 'TKT-2026-00055',
        'tableId': 3,
        'tableNumber': 'T03',
        'orderSource': 'WAITER',
        'timestamp': '2026-08-20T10:35:00Z',
      });
      final rejected = QrOrderEvent.fromJson(const {
        'type': 'ORDER_REJECTED',
        'saleId': 56,
        'saleNumber': 'TKT-2026-00056',
        'tableId': 4,
        'tableNumber': 'T04',
        'orderSource': 'CUSTOMER',
        'timestamp': '2026-08-20T10:36:00Z',
      });

      expect(accepted.type, QrOrderEventType.orderAccepted);
      expect(accepted.saleId, 55);
      expect(accepted.dedupeKey, '55|orderAccepted');

      expect(rejected.type, QrOrderEventType.orderRejected);
      expect(rejected.saleId, 56);
      expect(rejected.dedupeKey, '56|orderRejected');
    });
  });
}
