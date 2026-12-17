// The Edit Table screen lets the table NUMBER be changed (it used to be a
// locked field), and sends the new number with the update.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/table_models.dart';
import 'package:frontend_flutter_pos/features/pos/screens/create_table.dart';
import 'package:frontend_flutter_pos/features/pos/services/table_service.dart';

import 'test_l10n_helper.dart';

class _RecordingTableService extends TableService {
  _RecordingTableService() : super(ApiService());

  final List<TableUpdateRequest> updates = [];
  Object? updateError;

  RestaurantTable _table() => RestaurantTable(
        id: 7,
        tableNumber: 'A1',
        displayName: 'Window',
        status: 'AVAILABLE',
        capacity: 4,
        isActive: true,
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );

  @override
  Future<RestaurantTable> updateTable(int id, TableUpdateRequest request) async {
    if (updateError != null) throw updateError!;
    updates.add(request);
    return _table();
  }

  @override
  Future<TablePage> searchTables({
    String? search,
    String? status,
    String? section,
    bool? isActive,
    int page = 0,
    int size = 20,
    String? sortBy,
  }) async =>
      TablePage(
          content: [_table()], number: 0, size: size, totalElements: 1, totalPages: 1);

  @override
  Future<TableStats> getStats() => throw UnimplementedError();
  @override
  Future<RestaurantTable> createTable(TableCreateRequest request) =>
      throw UnimplementedError();
  @override
  Future<void> deleteTable(int id) => throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> getOrCreateQrToken(int id) =>
      throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> regenerateQrToken(int id) =>
      throw UnimplementedError();
}

RestaurantTable _existing() => RestaurantTable(
      id: 7,
      tableNumber: 'A1',
      displayName: 'Window',
      status: 'AVAILABLE',
      capacity: 4,
      isActive: true,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

Future<void> _pump(WidgetTester tester, _RecordingTableService service) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [tableServiceProvider.overrideWithValue(service)],
    child: MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: CreateTable(initialTable: _existing()),
    ),
  ));
  await tester.pumpAndSettle();
}

// The number field is the first field on the form; found by position because
// its text changes during a test.
Finder get _numberField => find.byType(TextFormField).first;

Finder get _saveButton => find.widgetWithText(TextButton, 'Save');

void main() {
  testWidgets('the table number field is editable when editing a table',
      (tester) async {
    await _pump(tester, _RecordingTableService());

    final field = tester.widget<TextField>(
        find.descendant(of: _numberField, matching: find.byType(TextField)));
    expect(field.enabled, isNot(false));
    expect(find.text('Table number cannot be changed'), findsNothing);
  });

  testWidgets('saving sends the new table number', (tester) async {
    final service = _RecordingTableService();
    await _pump(tester, service);

    await tester.enterText(_numberField, '  B7 ');
    await tester.tap(_saveButton);
    await tester.pumpAndSettle();

    expect(service.updates, hasLength(1));
    expect(service.updates.single.tableNumber, 'B7');
    expect(service.updates.single.toJson()['tableNumber'], 'B7');
  });

  testWidgets('a blank table number is refused before anything is sent',
      (tester) async {
    final service = _RecordingTableService();
    await _pump(tester, service);

    await tester.enterText(_numberField, '   ');
    await tester.tap(_saveButton);
    await tester.pumpAndSettle();

    expect(service.updates, isEmpty);
  });

  testWidgets('a duplicate-number refusal from the server is shown',
      (tester) async {
    final service = _RecordingTableService()
      ..updateError = Exception('Table number already exists: B7');
    await _pump(tester, service);

    await tester.enterText(_numberField, 'B7');
    await tester.tap(_saveButton);
    await tester.pumpAndSettle();

    expect(find.textContaining('Table number already exists: B7'),
        findsOneWidget);
  });

  testWidgets('the table number is capped at 20 characters', (tester) async {
    await _pump(tester, _RecordingTableService());

    await tester.enterText(_numberField, '1' * 30);
    await tester.pump();

    final controller = tester
        .widget<TextField>(
            find.descendant(of: _numberField, matching: find.byType(TextField)))
        .controller!;
    expect(controller.text.length, 20);
  });
}
