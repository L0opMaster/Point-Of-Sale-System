import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_qr_menu/core/config/app_config.dart';
import 'package:frontend_flutter_qr_menu/core/models/order.dart';
import 'package:frontend_flutter_qr_menu/core/models/table_info.dart';
import 'package:frontend_flutter_qr_menu/core/providers/cart_provider.dart';
import 'package:frontend_flutter_qr_menu/core/providers/catalog_events_provider.dart';
import 'package:frontend_flutter_qr_menu/core/providers/services_providers.dart';
import 'package:frontend_flutter_qr_menu/core/providers/table_session_provider.dart';
import 'package:frontend_flutter_qr_menu/core/services/api_service.dart';
import 'package:frontend_flutter_qr_menu/core/services/catalog_events_client.dart';
import 'package:frontend_flutter_qr_menu/core/services/qr_menu_api.dart';
import 'package:frontend_flutter_qr_menu/features/order/screens/order_status_screen.dart';
import 'package:frontend_flutter_qr_menu/l10n/generated/app_localizations.dart';

class _FakeQrMenuApi extends QrMenuApi {
  _FakeQrMenuApi({this.onGetTable, this.onGetOrderStatus})
      : super(ApiService());

  final Future<TableInfo> Function(String token)? onGetTable;
  final Future<OrderStatusInfo> Function(int saleId, String token)? onGetOrderStatus;

  @override
  Future<TableInfo> getTable(String token) =>
      onGetTable != null ? onGetTable!(token) : throw UnimplementedError();

  @override
  Future<OrderStatusInfo> getOrderStatus({
    required int saleId,
    required String token,
  }) =>
      onGetOrderStatus != null
          ? onGetOrderStatus!(saleId, token)
          : throw UnimplementedError();
}

class _FakeCatalogEventsClient extends CatalogEventsClient {
  final StreamController<CatalogEventsConnectionState> _states =
      StreamController<CatalogEventsConnectionState>.broadcast();
  final StreamController<void> _events = StreamController<void>.broadcast();
  int connectCalls = 0;

  @override
  Stream<CatalogEventsConnectionState> get connectionStates => _states.stream;

  @override
  Stream<void> get events => _events.stream;

  void drop() => _states.add(CatalogEventsConnectionState.disconnected);

  @override
  Future<void> connect({required String serverBaseUrl}) async {
    connectCalls++;
    _states.add(CatalogEventsConnectionState.connected);
  }

  @override
  Future<void> disconnect() async {
    _states.add(CatalogEventsConnectionState.disconnected);
  }

  @override
  Future<void> dispose() async {
    await _states.close();
    await _events.close();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('TableSessionNotifier clears stale saved token on invalidToken and handles non-ApiException', () async {
    SharedPreferences.setMockInitialValues({
      AppConfig.tableTokenKey: 'dead-token',
    });

    final api = _FakeQrMenuApi(
      onGetTable: (_) async => throw ApiException('Not found', statusCode: 404),
    );
    final notifier = TableSessionNotifier(api);
    await notifier.resolve('dead-token');

    expect(notifier.state.status, TableSessionStatus.invalidToken);
    expect(await notifier.lastKnownToken(), isNull);

    final badJsonApi = _FakeQrMenuApi(
      onGetTable: (_) async => throw const FormatException('bad json'),
    );
    final notifier2 = TableSessionNotifier(badJsonApi);
    await notifier2.resolve('some-token');
    expect(notifier2.state.status, TableSessionStatus.networkError);
  });

  test('CartNotifier.updateQuantity ignores missing lineId instead of throwing StateError', () {
    final notifier = CartNotifier();
    final res = notifier.updateQuantity('nonexistent-line', 2);
    expect(res.ok, isTrue);
  });

  test('CatalogEventsNotifier auto-reconnects after unexpected disconnect', () async {
    final client = _FakeCatalogEventsClient();
    final container = ProviderContainer(
      overrides: [
        catalogEventsProvider.overrideWith(
          (ref) => CatalogEventsNotifier(ref, client: client),
        ),
      ],
    );
    addTearDown(container.dispose);

    final notifier = container.read(catalogEventsProvider.notifier);
    await notifier.connect();
    expect(client.connectCalls, 1);

    client.drop();
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    expect(client.connectCalls, 2);
  });

  testWidgets('OrderStatusScreen background poll does not flicker spinner or throw on error', (tester) async {
    int calls = 0;
    final api = _FakeQrMenuApi(
      onGetTable: (_) async => const TableInfo(
        tableId: 1,
        tableNumber: 'T1',
        displayName: 'Table 1',
        section: 'Main',
        status: 'AVAILABLE',
        canOrder: true,
        businessName: 'KAKNNEA',
        logoUrl: null,
        storeName: 'Central',
        currencyCode: 'USD',
        currencySymbol: r'$',
      ),
      onGetOrderStatus: (saleId, token) async {
        calls++;
        if (calls == 1) {
          return const OrderStatusInfo(
            saleId: 10,
            saleNumber: 'QR-10',
            tableNumber: 'T1',
            status: OrderStatus.sent,
            itemCount: 2,
            grandTotal: 15.0,
            currency: 'USD',
          );
        }
        throw ApiException('offline', isNetworkError: true);
      },
    );

    final sessionNotifier = TableSessionNotifier(api);
    await sessionNotifier.resolve('tok');

    await tester.pumpWidget(ProviderScope(
      overrides: [
        qrMenuApiProvider.overrideWithValue(api),
        tableSessionProvider.overrideWith((_) => sessionNotifier),
      ],
      child: const MaterialApp(
        localizationsDelegates: [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: [Locale('en'), Locale('km')],
        home: OrderStatusScreen(token: 'tok', saleId: 10),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('QR-10'), findsOneWidget);

    // Advance past 5s poll: second poll fails silently, status stays visible without spinner or error screen.
    await tester.pump(const Duration(seconds: 6));
    expect(calls, greaterThanOrEqualTo(2));
    expect(find.textContaining('QR-10'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
