import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_qr_menu/core/models/table_info.dart';
import 'package:frontend_flutter_qr_menu/core/providers/table_session_provider.dart';
import 'package:frontend_flutter_qr_menu/core/services/api_service.dart';
import 'package:frontend_flutter_qr_menu/core/services/qr_menu_api.dart';

/// Test double that returns/throws whatever the test configures, so
/// [TableSessionNotifier] can be exercised without a real HTTP call — the
/// notifier only cares about `QrMenuApi.getTable`'s return value / thrown
/// `ApiException`, exactly what a real 200 vs 400 vs network-failure
/// response would produce.
class _FakeQrMenuApi extends QrMenuApi {
  _FakeQrMenuApi(this._behavior) : super(ApiService());

  final Future<TableInfo> Function(String token) _behavior;

  @override
  Future<TableInfo> getTable(String token) => _behavior(token);
}

TableInfo _tableInfo() => const TableInfo(
  tableId: 15,
  tableNumber: 'T05',
  displayName: 'Table 5',
  section: 'First Floor',
  status: 'AVAILABLE',
  canOrder: true,
  businessName: 'KAKASHI',
  logoUrl: null,
  currencyCode: 'KHR',
  currencySymbol: '៛',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('TableSessionNotifier.resolve', () {
    test('a valid, active table resolves to ready with its info', () async {
      final notifier = TableSessionNotifier(
        _FakeQrMenuApi((token) async => _tableInfo()),
      );

      await notifier.resolve('good-token');

      expect(notifier.state.status, TableSessionStatus.ready);
      expect(notifier.state.info?.tableNumber, 'T05');
      expect(notifier.state.token, 'good-token');
    });

    test('an unknown token maps to invalidToken', () async {
      final notifier = TableSessionNotifier(
        _FakeQrMenuApi(
          (token) async => throw const ApiException(
            'Table not found. Please rescan the QR code.',
            statusCode: 400,
          ),
        ),
      );

      await notifier.resolve('unknown-token');

      expect(notifier.state.status, TableSessionStatus.invalidToken);
    });

    test('an inactive table maps to inactiveTable', () async {
      final notifier = TableSessionNotifier(
        _FakeQrMenuApi(
          (token) async => throw const ApiException(
            'This table is currently inactive.',
            statusCode: 400,
          ),
        ),
      );

      await notifier.resolve('inactive-token');

      expect(notifier.state.status, TableSessionStatus.inactiveTable);
    });

    test(
      'a connectivity failure maps to networkError, distinct from invalid/inactive',
      () async {
        final notifier = TableSessionNotifier(
          _FakeQrMenuApi(
            (token) async =>
                throw const ApiException('Network error', isNetworkError: true),
          ),
        );

        await notifier.resolve('any-token');

        expect(notifier.state.status, TableSessionStatus.networkError);
      },
    );

    test(
      'an empty token is treated as invalid without calling the API',
      () async {
        var called = false;
        final notifier = TableSessionNotifier(
          _FakeQrMenuApi((token) async {
            called = true;
            return _tableInfo();
          }),
        );

        await notifier.resolve('');

        expect(notifier.state.status, TableSessionStatus.invalidToken);
        expect(called, isFalse);
      },
    );

    test('a resolved table can be recalled as the last known token', () async {
      final notifier = TableSessionNotifier(
        _FakeQrMenuApi((token) async => _tableInfo()),
      );
      await notifier.resolve('sticky-token');

      final last = await notifier.lastKnownToken();

      expect(last, 'sticky-token');
    });
  });
}
