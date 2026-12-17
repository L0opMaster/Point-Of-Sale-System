// Table admin (POS): a table nobody has placed in a store gets an "Assign to this store" action (for the store this device works in);
// a table that already has a store does not. The table list also shows which store it is.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/device_register_provider.dart';
import 'package:frontend_flutter_pos/core/services/device_register_service.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_pos/features/pos/models/table_models.dart';
import 'package:frontend_flutter_pos/features/pos/screens/table_management_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/table_service.dart';

import 'fixtures/role_permissions.dart';
import 'test_l10n_helper.dart';

RestaurantTable _table(int id, {int? storeId}) => RestaurantTable(
      id: id,
      tableNumber: 'T$id',
      displayName: 'Table $id',
      status: 'AVAILABLE',
      capacity: 4,
      isActive: true,
      createdAt: DateTime(2026, 9, 1),
      updatedAt: DateTime(2026, 9, 1),
      storeId: storeId,
    );

class _FakeTables extends TableService {
  _FakeTables(this.tables) : super(ApiService());
  final List<RestaurantTable> tables;

  @override
  Future<TablePage> searchTables({String? search, String? status, String? section, bool? isActive, int page = 0, int size = 20, String? sortBy}) async =>
      TablePage(content: tables, number: 0, size: tables.length, totalElements: tables.length, totalPages: 1);

  @override
  Future<TableStats> getStats() async => TableStats.sample();

  @override
  Future<RestaurantTable> createTable(TableCreateRequest request) => throw UnimplementedError();
  @override
  Future<RestaurantTable> updateTable(int id, TableUpdateRequest request) => throw UnimplementedError();
  @override
  Future<void> deleteTable(int id) => throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> getOrCreateQrToken(int id) => throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> regenerateQrToken(int id) => throw UnimplementedError();
}

class _FakeApi extends ApiService {
  final List<String> puts = [];

  @override
  Future<T> put<T>(String path, {Object? data, Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async {
    puts.add('$path $data');
    return <String, dynamic>{} as T;
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(StoreScopedReads.reset);

  testWidgets('only an unplaced table can be assigned to this device\'s store', (tester) async {
    StoreScopedReads.deviceStoreId = 7;
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final api = _FakeApi();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tableServiceProvider.overrideWithValue(_FakeTables([_table(1), _table(2, storeId: 7)])),
        apiServiceProvider.overrideWithValue(api),
        currentUserProvider.overrideWithValue(kManagerUser), // assigning a store needs DINING_TABLES_ASSIGN_STORE
        // a signed-in user makes the real provider fetch the device's register (a 400 here) and forget the device's store this test sets
        deviceRegisterProvider.overrideWith((ref) => DeviceRegisterNotifier(DeviceRegisterService(ApiService()))),
      ],
      child: const MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: TableManagementScreen(),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('assign-store-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('assign-store-2')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('assign-store-1')));
    await tester.pumpAndSettle();
    expect(api.puts.single, '/api/tables/1/store {storeId: 7}');
  });

  test('a table parses its store; the create request carries one only when given', () {
    final t = RestaurantTable.fromJson({
      'id': 1, 'tableNumber': 'A1', 'status': 'AVAILABLE', 'capacity': 4, 'isActive': true, 'storeId': 3, 'storeName': 'Branch'
    });
    expect(t.storeId, 3);
    expect(t.storeName, 'Branch');
    expect(RestaurantTable.fromJson({'id': 2, 'tableNumber': 'A2', 'status': 'AVAILABLE', 'capacity': 4, 'isActive': true}).storeId, isNull);
    expect(TableCreateRequest(tableNumber: 'A3', capacity: 2).toJson().containsKey('storeId'), isFalse);
    expect(TableCreateRequest(tableNumber: 'A3', capacity: 2, storeId: 3).toJson()['storeId'], 3);
  });
}
