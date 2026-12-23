import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/qr_order_event.dart';
import 'package:frontend_flutter_pos/features/pos/providers/order_notifications_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/qr_order_events_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/qr_order_events_client.dart';
import 'package:frontend_flutter_pos/features/pos/services/sale_service.dart';

Map<String, dynamic> _rawNotification({
  required int saleId,
  String orderSource = 'CUSTOMER',
  String tableNumber = 'T01',
  String? timestamp,
}) =>
    {
      'type': 'NEW_ORDER',
      'saleId': saleId,
      'saleNumber': 'TKT-2026-$saleId',
      'tableId': 1,
      'tableNumber': tableNumber,
      'orderSource': orderSource,
      'itemCount': 2,
      'deltaItemCount': 2,
      'grandTotal': 12000.0,
      'currency': 'KHR',
      'timestamp': timestamp ?? '2026-08-20T10:00:00Z',
    };

Map<String, dynamic> _rawResolution({
  required String type,
  required int saleId,
}) =>
    {
      'type': type,
      'saleId': saleId,
      'saleNumber': 'TKT-2026-$saleId',
      'tableId': 1,
      'tableNumber': 'T01',
      'orderSource': 'WAITER',
      'timestamp': '2026-08-20T10:01:00Z',
    };

class _FakeQrOrderEventsNotifier
    extends StateNotifier<QrOrderEventsConnectionState>
    implements QrOrderEventsNotifier {
  _FakeQrOrderEventsNotifier(this._controller)
      : super(QrOrderEventsConnectionState.disconnected);

  final StreamController<QrOrderEvent> _controller;
  int reconnectCalls = 0;

  @override
  Stream<QrOrderEvent> get events => _controller.stream;

  void setConnectionState(QrOrderEventsConnectionState next) {
    state = next;
  }

  @override
  Future<void> reconnectIfNeeded() async {
    reconnectCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSaleService extends SaleService {
  _FakeSaleService() : super(ApiService());

  Future<List<Map<String, dynamic>>> Function()? onPendingFetch;
  List<Map<String, dynamic>> pending = const [];

  @override
  Future<List<Map<String, dynamic>>> getPendingReviewNotifications() async {
    if (onPendingFetch != null) {
      return onPendingFetch!();
    }
    return pending;
  }
}

final _authFlagProvider = StateProvider<bool>((ref) => true);

void main() {
  late StreamController<QrOrderEvent> eventsController;
  late _FakeQrOrderEventsNotifier fakeEvents;
  late _FakeSaleService fakeSaleService;
  late ProviderContainer container;

  setUp(() {
    eventsController = StreamController<QrOrderEvent>.broadcast();
    fakeEvents = _FakeQrOrderEventsNotifier(eventsController);
    fakeSaleService = _FakeSaleService();

    container = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWithValue(const User(
          id: 1,
          email: 'cashier@test',
          fullName: 'Cashier',
          roles: ['CASHIER'],
          permissions: ['DINING_KITCHEN_SEND'],
        )),
        isAuthenticatedProvider.overrideWith(
          (ref) => ref.watch(_authFlagProvider),
        ),
        qrOrderEventsProvider.overrideWith((ref) => fakeEvents),
        saleServiceProvider.overrideWithValue(fakeSaleService),
      ],
    );
    // Keep the provider alive for the test.
    container.read(orderNotificationsProvider);
  });

  tearDown(() async {
    container.dispose();
    await eventsController.close();
  });

  test('live ORDER_ACCEPTED and ORDER_REJECTED remove notifications and update unread count',
      () async {
    eventsController.add(QrOrderEvent.fromJson(_rawNotification(saleId: 101)));
    eventsController.add(
      QrOrderEvent.fromJson(_rawNotification(saleId: 102, orderSource: 'WAITER')),
    );
    await pumpEventQueue();

    var state = container.read(orderNotificationsProvider);
    expect(state.notifications.map((e) => e.saleId).toList(), [102, 101]);
    expect(state.unreadCount, 2);

    // Device A accepts 101 -> Device B receives ORDER_ACCEPTED over WS.
    eventsController.add(
      QrOrderEvent.fromJson(_rawResolution(type: 'ORDER_ACCEPTED', saleId: 101)),
    );
    await pumpEventQueue();

    state = container.read(orderNotificationsProvider);
    expect(state.notifications.map((e) => e.saleId).toList(), [102]);
    expect(state.unreadCount, 1);

    // Cashier opens the dialog (marks read), then Device A rejects 102.
    container.read(orderNotificationsProvider.notifier).markAllRead();
    expect(container.read(orderNotificationsProvider).unreadCount, 0);

    eventsController.add(
      QrOrderEvent.fromJson(_rawResolution(type: 'ORDER_REJECTED', saleId: 102)),
    );
    await pumpEventQueue();

    state = container.read(orderNotificationsProvider);
    expect(state.notifications, isEmpty);
    expect(state.unreadCount, 0);
  });

  test('refresh reconciles cached notifications and removes orders no longer pending on server',
      () async {
    eventsController.add(QrOrderEvent.fromJson(_rawNotification(saleId: 201)));
    eventsController.add(QrOrderEvent.fromJson(_rawNotification(saleId: 202)));
    await pumpEventQueue();

    expect(
      container.read(orderNotificationsProvider).notifications.map((e) => e.saleId),
      [202, 201],
    );

    // Device A accepted 201 while Device B missed the WS event; 203 arrived meanwhile.
    fakeSaleService.pending = [
      _rawNotification(saleId: 202, timestamp: '2026-08-20T10:00:00Z'),
      _rawNotification(saleId: 203, orderSource: 'WAITER', timestamp: '2026-08-20T10:02:00Z'),
    ];

    await container.read(orderNotificationsProvider.notifier).refresh();

    final state = container.read(orderNotificationsProvider);
    expect(fakeEvents.reconnectCalls, 1);
    expect(state.notifications.map((e) => e.saleId).toList(), [203, 202]);
    // 201 removed (-1), 202 retained (0), 203 added (+1) => still 2 unread.
    expect(state.unreadCount, 2);

    // Now Device A accepts both remaining orders; Refresh clears the list completely.
    fakeSaleService.pending = const [];
    await container.read(orderNotificationsProvider.notifier).refresh();

    final afterAllAccepted = container.read(orderNotificationsProvider);
    expect(afterAllAccepted.notifications, isEmpty);
    expect(afterAllAccepted.unreadCount, 0);
  });

  test('socket reconnect reconciles and drops orders accepted while offline', () async {
    eventsController.add(QrOrderEvent.fromJson(_rawNotification(saleId: 301)));
    await pumpEventQueue();
    expect(container.read(orderNotificationsProvider).notifications.length, 1);

    fakeSaleService.pending = const [];
    fakeEvents.setConnectionState(QrOrderEventsConnectionState.connected);
    await pumpEventQueue();

    final state = container.read(orderNotificationsProvider);
    expect(state.notifications, isEmpty);
    expect(state.unreadCount, 0);
  });

  test('ORDER_ACCEPTED arriving while catch-up fetch is in flight prevents stale re-add',
      () async {
    final fetchGate = Completer<List<Map<String, dynamic>>>();
    fakeSaleService.onPendingFetch = () => fetchGate.future;

    final refreshFuture =
        container.read(orderNotificationsProvider.notifier).refresh();
    await pumpEventQueue();

    // While HTTP catch-up is in flight, Device A accepts 401 and WS broadcasts it.
    eventsController.add(
      QrOrderEvent.fromJson(_rawResolution(type: 'ORDER_ACCEPTED', saleId: 401)),
    );
    await pumpEventQueue();

    // Server snapshot read before accept completes with 401 still in list.
    fetchGate.complete([_rawNotification(saleId: 401)]);
    await refreshFuture;

    final state = container.read(orderNotificationsProvider);
    expect(state.notifications, isEmpty);
    expect(state.unreadCount, 0);
  });

  test('logging out clears cached notifications and resolved state', () async {
    eventsController.add(QrOrderEvent.fromJson(_rawNotification(saleId: 501)));
    await pumpEventQueue();
    expect(container.read(orderNotificationsProvider).notifications.length, 1);

    container.read(_authFlagProvider.notifier).state = false;
    await pumpEventQueue();

    final afterLogout = container.read(orderNotificationsProvider);
    expect(afterLogout.notifications, isEmpty);
    expect(afterLogout.unreadCount, 0);
  });
}
