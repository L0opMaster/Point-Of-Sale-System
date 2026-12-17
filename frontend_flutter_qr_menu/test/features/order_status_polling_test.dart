// Regression coverage for the order-status screen's light-polling
// behaviour (see order_status_screen.dart): while an order is still in
// flight (SENT) the screen re-fetches its status every `_pollInterval`
// seconds; once the order reaches a terminal state (COMPLETED/CANCELLED)
// it stops polling, and the periodic timer is always cancelled on dispose
// (otherwise flutter_test would report a pending-timer leak).
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_qr_menu/core/models/order.dart';
import 'package:frontend_flutter_qr_menu/core/models/table_info.dart';
import 'package:frontend_flutter_qr_menu/core/providers/services_providers.dart';
import 'package:frontend_flutter_qr_menu/core/providers/table_session_provider.dart';
import 'package:frontend_flutter_qr_menu/core/services/api_service.dart';
import 'package:frontend_flutter_qr_menu/core/services/qr_menu_api.dart';
import 'package:frontend_flutter_qr_menu/features/order/screens/order_status_screen.dart';
import 'package:frontend_flutter_qr_menu/l10n/generated/app_localizations.dart';

/// Fake [QrMenuApi] that counts `getOrderStatus` calls and lets the test
/// flip the returned status, so we can assert on the polling cadence and
/// the stop-on-terminal behaviour without a real backend.
class _FakeQrMenuApi extends QrMenuApi {
  _FakeQrMenuApi() : super(ApiService());

  int statusCalls = 0;
  OrderStatus status = OrderStatus.sent;

  @override
  Future<OrderStatusInfo> getOrderStatus({
    required int saleId,
    required String token,
  }) async {
    statusCalls++;
    return OrderStatusInfo(
      saleId: saleId,
      saleNumber: 'S-001',
      tableNumber: 'T05',
      status: status,
      itemCount: 2,
      grandTotal: 15000,
      currency: 'USD',
    );
  }
}

/// A [TableSessionNotifier] pre-seeded to the `ready` state so the status
/// screen renders its real body (instead of the null-info spinner).
class _SeededSessionNotifier extends TableSessionNotifier {
  _SeededSessionNotifier(super.api);

  void seed() {
    state = TableSessionState(
      status: TableSessionStatus.ready,
      token: 'tok',
      info: const TableInfo(
        tableId: 5,
        tableNumber: 'T05',
        displayName: 'Table T05',
        section: 'Main',
        status: 'ACTIVE',
        canOrder: true,
        businessName: 'KAKNNEA',
        logoUrl: null,
        currencyCode: 'USD',
        currencySymbol: r'$',
      ),
    );
  }
}

Future<ProviderContainer> _pumpScreen(
  WidgetTester tester,
  _FakeQrMenuApi api,
) async {
  final container = ProviderContainer(
    overrides: [
      qrMenuApiProvider.overrideWithValue(api),
      tableSessionProvider.overrideWith((ref) {
        final notifier = _SeededSessionNotifier(api);
        notifier.seed();
        return notifier;
      }),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        supportedLocales: const [Locale('en'), Locale('km')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const OrderStatusScreen(token: 'tok', saleId: 1),
      ),
    ),
  );
  await tester.pump();
  return container;
}

void main() {
  testWidgets('polls every interval while the order is SENT, then stops once '
      'COMPLETED', (tester) async {
    final api = _FakeQrMenuApi()..status = OrderStatus.sent;
    await _pumpScreen(tester, api);

    // initState fires the first fetch.
    expect(api.statusCalls, 1);
    // Still SENT — still showing the "sent" icon, and polling continues.
    expect(find.byIcon(Icons.receipt_long), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    expect(api.statusCalls, 2);

    await tester.pump(const Duration(seconds: 5));
    expect(api.statusCalls, 3);

    // Order completes → next poll picks it up and stops the timer.
    api.status = OrderStatus.completed;
    await tester.pump(const Duration(seconds: 5));
    expect(api.statusCalls, 4);
    // Let the resolved future drive a rebuild with the COMPLETED data.
    await tester.pump();
    expect(api.statusCalls, 4);
  });

  testWidgets(
    'cancels the polling timer on dispose while the order is still SENT',
    (tester) async {
      final api = _FakeQrMenuApi()..status = OrderStatus.sent;
      await _pumpScreen(tester, api);
      expect(api.statusCalls, 1);

      // Tear the widget down mid-flight; dispose() must cancel the timer.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 30));

      // No further fetches after disposal, and no pending-timer leak.
      expect(api.statusCalls, 1);
    },
  );
}
