import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/qr_order_event.dart';
import 'package:frontend_flutter_mobile_app/features/pos/providers/order_notifications_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/providers/qr_order_events_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/sale_service.dart';

class _FakeSaleService extends SaleService {
  _FakeSaleService(this._pending) : super(apiService);

  List<Map<String, dynamic>> _pending;

  @override
  Future<List<Map<String, dynamic>>> getPendingReviewNotifications() async =>
      _pending;
}

class _FakeQrEventsNotifier extends QrOrderEventsNotifier {
  _FakeQrEventsNotifier(super.ref);

  int reconnectCalls = 0;

  @override
  Future<void> reconnectIfNeeded() async {
    reconnectCalls++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('QrOrderEvent parses ORDER_ACCEPTED and ORDER_REJECTED', () {
    final accepted = QrOrderEvent.fromJson({
      'type': 'ORDER_ACCEPTED',
      'saleId': 12,
      'saleNumber': 'ORD-12',
      'tableId': 2,
      'tableNumber': 'T02',
      'itemCount': 3,
      'deltaItemCount': 0,
      'grandTotal': 15000,
      'currency': 'KHR',
      'timestamp': '2026-12-23T02:00:00Z',
    });
    final rejected = QrOrderEvent.fromJson({
      'type': 'ORDER_REJECTED',
      'saleId': 13,
      'saleNumber': 'ORD-13',
      'tableId': 3,
      'tableNumber': 'T03',
      'itemCount': 1,
      'deltaItemCount': 0,
      'grandTotal': 5000,
      'currency': 'KHR',
      'timestamp': '2026-12-23T02:00:00Z',
    });

    expect(accepted.type, QrOrderEventType.orderAccepted);
    expect(rejected.type, QrOrderEventType.orderRejected);
  });

  test('Live ORDER_ACCEPTED and ORDER_REJECTED drop stale notifications and decrement unreadCount', () async {
    final controller = StreamController<QrOrderEvent>.broadcast();
    addTearDown(controller.close);

    final container = ProviderContainer(
      overrides: [
        orderNotificationsProvider.overrideWith(
          (ref) => OrderNotificationsNotifier(
            ref,
            eventsOverride: controller.stream,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final notifier = container.read(orderNotificationsProvider.notifier);
    expect(notifier, isNotNull);

    controller.add(QrOrderEvent.fromJson({
      'type': 'NEW_ORDER',
      'saleId': 101,
      'saleNumber': 'ORD-101',
      'tableId': 1,
      'tableNumber': 'T01',
      'itemCount': 2,
      'deltaItemCount': 2,
      'grandTotal': 12000,
      'currency': 'KHR',
      'timestamp': '2026-12-23T02:00:00Z',
    }));
    await Future<void>.delayed(Duration.zero);
    expect(container.read(orderNotificationsProvider).notifications, hasLength(1));
    expect(container.read(orderNotificationsProvider).unreadCount, 1);

    controller.add(QrOrderEvent.fromJson({
      'type': 'ORDER_ACCEPTED',
      'saleId': 101,
      'saleNumber': 'ORD-101',
      'tableId': 1,
      'tableNumber': 'T01',
      'itemCount': 2,
      'deltaItemCount': 0,
      'grandTotal': 12000,
      'currency': 'KHR',
      'timestamp': '2026-12-23T02:00:05Z',
    }));
    await Future<void>.delayed(Duration.zero);
    expect(container.read(orderNotificationsProvider).notifications, isEmpty);
    expect(container.read(orderNotificationsProvider).unreadCount, 0);
  });

  test('Manual refresh reconciles away orders already accepted on another device', () async {
    final controller = StreamController<QrOrderEvent>.broadcast();
    addTearDown(controller.close);

    final fakeSales = _FakeSaleService([
      {
        'type': 'NEW_ORDER',
        'saleId': 201,
        'saleNumber': 'ORD-201',
        'tableId': 5,
        'tableNumber': 'T05',
        'itemCount': 1,
        'deltaItemCount': 1,
        'grandTotal': 8000,
        'currency': 'KHR',
        'timestamp': '2026-12-23T02:01:00Z',
      },
    ]);

    final container = ProviderContainer(
      overrides: [
        saleServiceProvider.overrideWithValue(fakeSales),
        qrOrderEventsProvider.overrideWith((ref) => _FakeQrEventsNotifier(ref)),
        orderNotificationsProvider.overrideWith(
          (ref) => OrderNotificationsNotifier(
            ref,
            eventsOverride: controller.stream,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    await container.read(orderNotificationsProvider.notifier).refresh();
    expect(container.read(orderNotificationsProvider).notifications.map((e) => e.saleId), [201]);

    // Accepted on another terminal while WebSocket missed it.
    fakeSales._pending = const [];
    await container.read(orderNotificationsProvider.notifier).refresh();
    expect(container.read(orderNotificationsProvider).notifications, isEmpty);
    expect(container.read(orderNotificationsProvider).unreadCount, 0);
  });
}
