import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/features/pos/models/qr_order_event.dart';
import 'package:frontend_flutter_pos/features/pos/providers/order_notifications_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/sale_service.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/order_notifications_button.dart';

import 'test_l10n_helper.dart';

QrOrderEvent _event({
  int saleId = 2048,
  String saleNumber = 'TKT-2026-02048',
  String tableNumber = 'T07',
  String? orderSource = 'CUSTOMER',
  int itemCount = 3,
  double grandTotal = 18000,
  String currency = 'KHR',
}) => QrOrderEvent.fromJson({
      'type': 'NEW_ORDER',
      'saleId': saleId,
      'saleNumber': saleNumber,
      'tableId': 7,
      'tableNumber': tableNumber,
      'orderSource': orderSource,
      'itemCount': itemCount,
      'deltaItemCount': itemCount,
      'grandTotal': grandTotal,
      'currency': currency,
      'timestamp': DateTime.now().toUtc().toIso8601String(),
    });

/// Test double for [OrderNotificationsNotifier] — same seam
/// `order_notifications_button_test.dart` already uses.
class _SeededOrderNotificationsNotifier extends OrderNotificationsNotifier {
  _SeededOrderNotificationsNotifier(super.ref, OrderNotificationsState initial)
      : super(eventsOverride: const Stream.empty()) {
    state = initial;
  }
}

/// Fake [SaleService] — overrides only accept/reject so the widget test
/// exercises UI behavior (double-tap guard, list update, snackbar) without
/// depending on `sale_service_accept_reject_test.dart`'s API-shape
/// coverage. Every call is recorded; [acceptError]/[rejectError], when set,
/// make the corresponding call throw instead of succeeding.
class _FakeSaleService extends SaleService {
  _FakeSaleService() : super(ApiService());

  final List<int> acceptedIds = [];
  final List<int> rejectedIds = [];
  Object? acceptError;
  Object? rejectError;

  /// Lets a test hold `acceptOrder`/`rejectOrder` open mid-flight (to
  /// exercise the double-tap guard before the call resolves) by awaiting
  /// this completer before returning.
  Completer<void>? gate;

  @override
  Future<SaleResponse> acceptOrder(int saleId) async {
    acceptedIds.add(saleId);
    if (gate != null) await gate!.future;
    if (acceptError != null) throw acceptError!;
    return SaleResponse(
        id: saleId, status: 'HOLD', grandTotal: 0, paidAmount: 0);
  }

  @override
  Future<SaleResponse> rejectOrder(int saleId) async {
    rejectedIds.add(saleId);
    if (gate != null) await gate!.future;
    if (rejectError != null) throw rejectError!;
    return SaleResponse(
        id: saleId, status: 'HOLD', grandTotal: 0, paidAmount: 0);
  }
}

Future<_FakeSaleService> _pump(
  WidgetTester tester,
  OrderNotificationsState initial, {
  _FakeSaleService? saleService,
}) async {
  final fake = saleService ?? _FakeSaleService();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(const User(
          id: 1,
          email: 'cashier@test',
          fullName: 'Cashier',
          roles: ['CASHIER'],
          permissions: ['DINING_KITCHEN_SEND'],
        )),
        orderNotificationsProvider.overrideWith(
          (ref) => _SeededOrderNotificationsNotifier(ref, initial),
        ),
        saleServiceProvider.overrideWithValue(fake),
      ],
      child: MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: Scaffold(
          appBar: AppBar(actions: const [OrderNotificationsButton()]),
        ),
      ),
    ),
  );
  return fake;
}

Future<void> _openList(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('order_notifications_button')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Accept calls acceptOrder and removes the notification',
      (tester) async {
    final fake = await _pump(
      tester,
      OrderNotificationsState(notifications: [_event(saleId: 2048)]),
    );
    await _openList(tester);
    expect(find.textContaining('TKT-2026-02048'), findsOneWidget);

    await tester.tap(find.byKey(const Key('accept_order_2048')));
    await tester.pumpAndSettle();

    expect(fake.acceptedIds, [2048]);
    expect(find.textContaining('TKT-2026-02048'), findsNothing);
    expect(find.text('Order accepted'), findsOneWidget);
  });

  testWidgets('Reject requires confirmation before calling rejectOrder',
      (tester) async {
    final fake = await _pump(
      tester,
      OrderNotificationsState(
          notifications: [_event(saleId: 3001, saleNumber: 'TKT-2026-03001')]),
    );
    await _openList(tester);

    await tester.tap(find.byKey(const Key('reject_order_3001')));
    await tester.pumpAndSettle();
    expect(find.text('Reject this order?'), findsOneWidget);

    // Cancel — no API call, notification stays.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(fake.rejectedIds, isEmpty);
    expect(find.textContaining('TKT-2026-03001'), findsOneWidget);
  });

  testWidgets('confirming Reject calls rejectOrder and removes the notification',
      (tester) async {
    final fake = await _pump(
      tester,
      OrderNotificationsState(
          notifications: [_event(saleId: 3001, saleNumber: 'TKT-2026-03001')]),
    );
    await _openList(tester);

    await tester.tap(find.byKey(const Key('reject_order_3001')));
    await tester.pumpAndSettle();
    // Two "Reject" texts now exist: the tile's own button (still in the
    // tree under the dialog barrier) and the dialog's confirm action —
    // tap the dialog's (added last).
    await tester.tap(find.text('Reject').last);
    await tester.pumpAndSettle();

    expect(fake.rejectedIds, [3001]);
    expect(find.textContaining('TKT-2026-03001'), findsNothing);
    expect(find.text('Order rejected'), findsOneWidget);
  });

  testWidgets(
      'tapping Accept twice before the first call resolves only fires one request',
      (tester) async {
    final fake = _FakeSaleService()..gate = Completer<void>();
    await _pump(
      tester,
      OrderNotificationsState(notifications: [_event(saleId: 2048)]),
      saleService: fake,
    );
    await _openList(tester);

    await tester.tap(find.byKey(const Key('accept_order_2048')));
    await tester.pump(); // starts the (gated) call, disables the button
    await tester.tap(find.byKey(const Key('accept_order_2048'))); // second tap while still in-flight
    await tester.pump();

    expect(fake.acceptedIds, [2048], reason: 'button must be disabled while busy');

    fake.gate!.complete();
    await tester.pumpAndSettle();
    expect(fake.acceptedIds, [2048], reason: 'still only ever called once');
  });

  testWidgets(
      'a failed accept keeps the notification and shows the error message',
      (tester) async {
    final fake = _FakeSaleService()
      ..acceptError = ApiException('Cannot accept an order with acceptance '
          'status ACCEPTED');
    await _pump(
      tester,
      OrderNotificationsState(notifications: [_event(saleId: 2048)]),
      saleService: fake,
    );
    await _openList(tester);

    await tester.tap(find.byKey(const Key('accept_order_2048')));
    await tester.pumpAndSettle();

    expect(fake.acceptedIds, [2048]);
    // Notification stays — the dialog is still open with the tile visible.
    expect(find.textContaining('TKT-2026-02048'), findsOneWidget);
    expect(find.textContaining('acceptance status ACCEPTED'), findsOneWidget);
    // Button is enabled again for a retry.
    final acceptButton =
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Accept'));
    expect(acceptButton.onPressed, isNotNull);
  });
}
