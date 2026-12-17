// The Tables screen's status filter: a dropdown on the same toolbar row as
// ADD TABLE / the search box. It narrows the (already loaded) list to one
// status, works together with search and paging, and never overflows the row.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/table_models.dart';
import 'package:frontend_flutter_pos/features/pos/screens/table_management_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/table_service.dart';

import 'fixtures/role_permissions.dart';
import 'test_l10n_helper.dart';

RestaurantTable _table(int id, String name, String status, {String? section}) =>
    RestaurantTable(
      id: id,
      tableNumber: 'T$id',
      displayName: name,
      status: status,
      capacity: 4,
      isActive: true,
      createdAt: DateTime(2026, 9, 1),
      updatedAt: DateTime(2026, 9, 1),
      section: section,
    );

/// Serves [tables] as one page and applies the search text like the backend,
/// so the filter can be tried together with a real search.
class _FakeTableService extends TableService {
  _FakeTableService(this.tables) : super(ApiService());

  final List<RestaurantTable> tables;

  @override
  Future<TablePage> searchTables({
    String? search,
    String? status,
    String? section,
    bool? isActive,
    int page = 0,
    int size = 20,
    String? sortBy,
  }) async {
    final q = (search ?? '').toLowerCase();
    final matches = tables
        .where((t) => q.isEmpty || t.displayName.toLowerCase().contains(q))
        .toList();
    return TablePage(
      content: matches,
      number: 0,
      size: matches.length,
      totalElements: matches.length,
      totalPages: 1,
    );
  }

  @override
  Future<TableStats> getStats() async => TableStats.sample();

  @override
  Future<RestaurantTable> createTable(TableCreateRequest request) =>
      throw UnimplementedError();

  @override
  Future<RestaurantTable> updateTable(int id, TableUpdateRequest request) =>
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

final _mixedTables = [
  _table(1, 'Table A1', 'OCCUPIED'),
  _table(2, 'Bar 1', 'OCCUPIED'),
  _table(3, 'Bar 2', 'AVAILABLE'),
  _table(4, 'Outdoor 1', 'AVAILABLE'),
  _table(5, 'Outdoor 2', 'RESERVED'),
  _table(6, 'Outdoor 3', 'OUT_OF_ORDER'),
];

Future<void> _open(
  WidgetTester tester,
  List<RestaurantTable> tables, {
  Size size = const Size(1400, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(ProviderScope(
    overrides: [
      tableServiceProvider.overrideWithValue(_FakeTableService(tables)),
      currentUserProvider.overrideWithValue(kManagerUser), // ADD TABLE needs DINING_TABLES_EDIT
    ],
    child: const MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: TableManagementScreen(),
    ),
  ));
  await tester.pumpAndSettle();
}

/// Opens the status dropdown and picks [label].
Future<void> _pickStatus(WidgetTester tester, String label) async {
  await tester.tap(find.byType(DropdownButton<String?>));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => PosTheme.applyMainColor(const Color(0xFF009688)));

  testWidgets(
      'sits on the same toolbar row as ADD TABLE and the search box, showing '
      'every table until a status is picked', (tester) async {
    await _open(tester, _mixedTables);

    final filter = find.byType(DropdownButton<String?>);
    expect(filter, findsOneWidget);
    expect(find.text('All statuses'), findsOneWidget);

    // Same row: vertically level with the Add button and the search field.
    final rowY = tester.getCenter(find.text('ADD TABLE')).dy;
    expect((tester.getCenter(filter).dy - rowY).abs(), lessThan(4));
    expect((tester.getCenter(find.byType(TextField)).dy - rowY).abs(),
        lessThan(4));
    // ...and left of the search box.
    expect(tester.getCenter(filter).dx,
        lessThan(tester.getCenter(find.byType(TextField)).dx));

    for (final name in ['Table A1', 'Bar 1', 'Bar 2', 'Outdoor 1', 'Outdoor 2', 'Outdoor 3']) {
      expect(find.text(name), findsOneWidget);
    }
    expect(find.text('Showing 6 of 6'), findsOneWidget);
  });

  testWidgets('picking a status lists only those tables, with matching counts',
      (tester) async {
    await _open(tester, _mixedTables);

    await _pickStatus(tester, 'Occupied');
    expect(find.text('Table A1'), findsOneWidget);
    expect(find.text('Bar 1'), findsOneWidget);
    expect(find.text('Bar 2'), findsNothing);
    expect(find.text('Outdoor 2'), findsNothing);
    expect(find.text('Showing 2 of 2'), findsOneWidget);

    await _pickStatus(tester, 'Available');
    expect(find.text('Bar 2'), findsOneWidget);
    expect(find.text('Outdoor 1'), findsOneWidget);
    expect(find.text('Table A1'), findsNothing);
    expect(find.text('Showing 2 of 2'), findsOneWidget);

    await _pickStatus(tester, 'Reserved');
    expect(find.text('Outdoor 2'), findsOneWidget);
    expect(find.text('Showing 1 of 1'), findsOneWidget);

    await _pickStatus(tester, 'Out of order');
    expect(find.text('Outdoor 3'), findsOneWidget);
    expect(find.text('Showing 1 of 1'), findsOneWidget);

    // Back to everything.
    await _pickStatus(tester, 'All statuses');
    expect(find.text('Showing 6 of 6'), findsOneWidget);
    expect(find.text('Table A1'), findsOneWidget);
  });

  testWidgets(
      'a status with no tables says so, and clearing the filter brings the '
      'list back', (tester) async {
    await _open(tester, [
      _table(1, 'Table A1', 'AVAILABLE'),
      _table(2, 'Bar 1', 'AVAILABLE'),
    ]);

    await _pickStatus(tester, 'Occupied');
    expect(find.text('No tables found'), findsOneWidget);
    expect(find.text('Table A1'), findsNothing);

    await _pickStatus(tester, 'All statuses');
    expect(find.text('No tables found'), findsNothing);
    expect(find.text('Table A1'), findsOneWidget);
  });

  testWidgets(
      'paging follows the filter: it counts and pages only the matching '
      'tables, and changing the filter goes back to page 1', (tester) async {
    // 8 available (2 pages of 6/2) and 3 occupied.
    await _open(tester, [
      for (var i = 1; i <= 8; i++) _table(i, 'Free $i', 'AVAILABLE'),
      for (var i = 9; i <= 11; i++) _table(i, 'Busy $i', 'OCCUPIED'),
    ]);
    expect(find.text('Page 1 of 2'), findsOneWidget); // 11 tables → 2 pages

    await _pickStatus(tester, 'Available');
    expect(find.text('Showing 6 of 8'), findsOneWidget);
    expect(find.text('Page 1 of 2'), findsOneWidget);

    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    expect(find.text('Page 2 of 2'), findsOneWidget);
    expect(find.text('Free 7'), findsOneWidget);

    // Switching to a filter with a single page must not strand us on page 2.
    await _pickStatus(tester, 'Occupied');
    expect(find.text('Page 1 of 1'), findsOneWidget);
    expect(find.text('Busy 9'), findsOneWidget);
    expect(find.text('Showing 3 of 3'), findsOneWidget);
  });

  testWidgets('works together with the search box', (tester) async {
    await _open(tester, _mixedTables);

    await _pickStatus(tester, 'Available');
    await tester.enterText(find.byType(TextField), 'Outdoor');
    await tester.pumpAndSettle();

    // Search matches Outdoor 1/2/3; the status keeps only the available one.
    expect(find.text('Outdoor 1'), findsOneWidget);
    expect(find.text('Outdoor 2'), findsNothing);
    expect(find.text('Outdoor 3'), findsNothing);
    expect(find.text('Bar 2'), findsNothing);
    expect(find.text('Showing 1 of 1'), findsOneWidget);

    // Clearing the search keeps the status filter.
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.text('Bar 2'), findsOneWidget);
    expect(find.text('Outdoor 1'), findsOneWidget);
    expect(find.text('Table A1'), findsNothing);
  });

  testWidgets('the table avatar circles follow the main color, not a fixed green',
      (tester) async {
    const orange = Color(0xFFFF9800);
    PosTheme.applyMainColor(orange);
    await _open(tester, _mixedTables);

    final avatars = tester.widgetList<CircleAvatar>(find.byType(CircleAvatar));
    expect(avatars, hasLength(6));
    expect(avatars.every((a) => a.backgroundColor == orange), isTrue);
  });

  testWidgets('is outlined in the main color only while a status is selected',
      (tester) async {
    const orange = Color(0xFFFF9800);
    PosTheme.applyMainColor(orange);
    await _open(tester, _mixedTables);

    Color outline() {
      final box = tester.widget<Container>(find
          .ancestor(
            of: find.byType(DropdownButton<String?>),
            matching: find.byType(Container),
          )
          .first);
      return ((box.decoration! as BoxDecoration).border! as Border).top.color;
    }

    expect(outline(), Colors.transparent);
    await _pickStatus(tester, 'Occupied');
    expect(outline(), orange);
    await _pickStatus(tester, 'All statuses');
    expect(outline(), Colors.transparent);
  });

  testWidgets(
      'the toolbar wraps instead of overflowing on a narrow window, even '
      'with a selection count showing', (tester) async {
    await _open(tester, _mixedTables, size: const Size(800, 900));

    // Selecting a row adds the "N selected" text to the same row.
    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(DropdownButton<String?>), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
  });
}
