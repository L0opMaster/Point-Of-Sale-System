// Inventory count state in the mobile app: "not counted" (null) is not "counted
// zero", a POSTED line is final, and Post is offered whenever some line is
// counted and not yet posted - whatever else in the count is already posted.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/models/inventory_models.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/inventory_counts_screen.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/services/inventory_service.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/utils/inventory_count_format.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/store_context_support.dart';

Map<String, dynamic> _line(
  int id,
  String name, {
  String status = 'SNAPSHOT',
  num snapshot = 10,
  num? expectedAtCount,
  num? counted,
  num? variance,
  num? applied,
  String? countedBy,
  String? countedAt,
  String? postedBy,
  String? postedAt,
}) => {
  'snapshotId': id,
  'productId': id,
  'productNameEn': name,
  'expectedQuantity': snapshot,
  'expectedAtCount': expectedAtCount,
  'countedQuantity': counted,
  'varianceQuantity': variance,
  'countStatus': status,
  'appliedVariance': applied,
  'countedBy': countedBy,
  'countedAt': countedAt,
  'postedBy': postedBy,
  'postedAt': postedAt,
};

InventoryCountItem _item(Map<String, dynamic> json) =>
    InventoryCountItem.fromJson(json);

/// Serves one count from memory and records what the screen asks of it.
class _FakeCountService implements InventoryService {
  _FakeCountService(this.items);

  List<InventoryCountItem> items;
  bool postShouldFail = false;
  int postCalls = 0;
  int entryCalls = 0;

  /// Every store id the screen asked for, in order.
  final List<int> storeIds = [];

  @override
  Future<InventoryCount> getCount(
    String snapshotDate, {
    required int storeId,
  }) async {
    storeIds.add(storeId);
    return InventoryCount(
      snapshotDate: snapshotDate,
      status: CountStatus.inProgress,
      items: List.of(items),
    );
  }

  @override
  Future<void> postCount(String snapshotDate, {required int storeId}) async {
    storeIds.add(storeId);
    postCalls++;
    if (postShouldFail) {
      throw Exception('Posting the count would take stock below zero');
    }
    items = [
      for (final i in items)
        i.canPost
            ? _item(
                _line(
                  i.snapshotId!,
                  i.productName,
                  status: 'POSTED',
                  counted: i.countedStock,
                  variance: i.discrepancy,
                  postedAt: '2026-10-08T10:00:00Z',
                ),
              )
            : i,
    ];
  }

  @override
  Future<void> recordCountEntry({
    required String snapshotDate,
    required int storeId,
    required int snapshotId,
    required double countedQuantity,
    String? notes,
  }) async {
    storeIds.add(storeId);
    entryCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

Future<void> _pump(
  WidgetTester tester,
  _FakeCountService service, {
  Size size = const Size(412, 900),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        inventoryServiceProvider.overrideWithValue(service),
        // The screen is gated on the user's selected store: one permitted store, so it is selected automatically.
        signedInAs(testUser),
        storesAre(FakeStoreContextService([storeA])),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: const InventoryCountsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The same "dd/MM/yyyy HH:mm" in local time, built independently of the app's formatter.
String _expectedWhen(String iso) {
  final t = DateTime.parse(iso).toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(t.day)}/${two(t.month)}/${t.year} ${two(t.hour)}:${two(t.minute)}';
}

Finder _rowOf(String name) => find.widgetWithText(ListTile, name);

IconButton _actionOf(WidgetTester tester, String name) =>
    tester.widget<IconButton>(
      find.descendant(of: _rowOf(name), matching: find.byType(IconButton)),
    );

void main() {
  group('InventoryCountItem', () {
    test('an uncounted line keeps counted and variance null (not 0)', () {
      final i = _item(_line(1, 'A'));
      expect(i.countedStock, isNull);
      expect(i.discrepancy, isNull);
      expect(i.isCounted, isFalse);
      expect(i.canPost, isFalse);
      expect(i.canEdit, isTrue);
      expect(i.expectedStock, 10, reason: 'before counting: the snapshot');
    });

    test('a counted zero is a count: 0, not null', () {
      final i = _item(
        _line(
          1,
          'A',
          status: 'COUNTED',
          expectedAtCount: 4,
          counted: 0,
          variance: -4,
        ),
      );
      expect(i.countedStock, 0);
      expect(i.isCounted, isTrue);
      expect(i.discrepancy, -4);
      expect(i.expectedStock, 4, reason: 'after counting: expected at count');
      expect(i.canPost, isTrue);
    });

    test('a zero variance stays 0 (counted and matching)', () {
      final i = _item(
        _line(
          1,
          'A',
          status: 'COUNTED',
          expectedAtCount: 10,
          counted: 10,
          variance: 0,
        ),
      );
      expect(i.discrepancy, 0);
      expect(i.discrepancy, isNotNull);
    });

    test('a legacy posted line has no P2B fields and none are invented', () {
      final i = _item(
        _line(
          1,
          'A',
          status: 'POSTED',
          snapshot: 20,
          counted: 18,
          variance: -2,
        ),
      );
      expect(i.expectedAtCount, isNull);
      expect(i.appliedVariance, isNull);
      expect(i.countedAt, isNull);
      expect(i.countedBy, isNull);
      expect(i.postedBy, isNull);
      expect(i.isPosted, isTrue);
      expect(i.canEdit, isFalse);
      expect(i.canPost, isFalse);
    });

    test('P2B fields are parsed when present', () {
      final i = InventoryCountItem.fromJson({
        ..._line(
          1,
          'A',
          status: 'POSTED',
          counted: 8,
          variance: 1,
          expectedAtCount: 7,
        ),
        'appliedVariance': 1,
        'countedBy': 'Sok',
        'postedBy': 'Dara',
        'countedAt': '2026-10-08T09:00:00Z',
        'postedAt': '2026-10-08T10:00:00Z',
      });
      expect(i.appliedVariance, 1);
      expect(i.countedBy, 'Sok');
      expect(i.postedBy, 'Dara');
      expect(i.countedAt, isNotNull);
      expect(i.isPosted, isTrue);
    });
  });

  group('InventoryCount.hasUnpostedCountedLines', () {
    InventoryCount count(List<Map<String, dynamic>> lines) => InventoryCount(
      snapshotDate: '2026-10-08',
      status: CountStatus.inProgress,
      items: lines.map(_item).toList(),
    );

    test('POSTED + COUNTED + SNAPSHOT can still be posted', () {
      expect(
        count([
          _line(
            1,
            'A',
            status: 'POSTED',
            counted: 5,
            variance: 0,
            postedAt: '2026-10-08T10:00:00Z',
          ),
          _line(
            2,
            'B',
            status: 'COUNTED',
            expectedAtCount: 10,
            counted: 8,
            variance: -2,
          ),
          _line(3, 'C'),
        ]).hasUnpostedCountedLines,
        isTrue,
      );
    });

    test('POSTED + POSTED has nothing to post', () {
      expect(
        count([
          _line(1, 'A', status: 'POSTED', counted: 5, variance: 0),
          _line(2, 'B', status: 'POSTED', counted: 8, variance: -2),
        ]).hasUnpostedCountedLines,
        isFalse,
      );
    });

    test('POSTED + SNAPSHOT (nothing counted since) has nothing to post', () {
      expect(
        count([
          _line(1, 'A', status: 'POSTED', counted: 5, variance: 0),
          _line(2, 'C'),
        ]).hasUnpostedCountedLines,
        isFalse,
      );
    });
  });

  group('inventory counts screen', () {
    testWidgets('the count is loaded for the selected store, shown in the banner', (
      tester,
    ) async {
      final service = _FakeCountService([_item(_line(1, 'Cola'))]);
      await _pump(tester, service);
      expect(service.storeIds, [storeA.id]);
      expect(find.text('Store: ${storeA.name}'), findsOneWidget);
    });

    testWidgets(
      'an uncounted line shows "Counted —" and a — variance, never the expected as counted',
      (tester) async {
        await _pump(
          tester,
          _FakeCountService([_item(_line(1, 'Cola', snapshot: 10))]),
        );
        expect(
          find.textContaining('System at start: 10 • Expected at count: —'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Counted: — • Variance: — • Applied variance: —'),
          findsOneWidget,
        );
        expect(find.textContaining('Counted: 10'), findsNothing);
        expect(find.text('NOT COUNTED'), findsOneWidget);
        expect(
          find.descendant(of: _rowOf('Cola'), matching: find.text('—')),
          findsOneWidget,
        );
      },
    );

    testWidgets('a counted zero shows 0 as counted and a real variance', (
      tester,
    ) async {
      await _pump(
        tester,
        _FakeCountService([
          _item(
            _line(
              1,
              'Cola',
              status: 'COUNTED',
              expectedAtCount: 4,
              counted: 0,
              variance: -4,
            ),
          ),
        ]),
      );
      expect(find.textContaining('Expected at count: 4'), findsOneWidget);
      expect(find.textContaining('Counted: 0 • Variance: -4'), findsOneWidget);
      expect(find.text('-4'), findsOneWidget);
      expect(find.text('COUNTED'), findsOneWidget);
    });

    testWidgets('a zero variance shows 0 (counted and matching), not —', (
      tester,
    ) async {
      await _pump(
        tester,
        _FakeCountService([
          _item(
            _line(
              1,
              'Cola',
              status: 'COUNTED',
              expectedAtCount: 10,
              counted: 10,
              variance: 0,
            ),
          ),
        ]),
      );
      expect(
        find.descendant(of: _rowOf('Cola'), matching: find.text('0')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _rowOf('Cola'), matching: find.text('—')),
        findsNothing,
      );
    });

    testWidgets(
      'a POSTED line has no edit action; SNAPSHOT and COUNTED lines keep theirs',
      (tester) async {
        final service = _FakeCountService([
          _item(
            _line(
              1,
              'Posted',
              status: 'POSTED',
              counted: 8,
              variance: -2,
              postedAt: '2026-10-08T10:00:00Z',
            ),
          ),
          _item(
            _line(
              2,
              'Counted',
              status: 'COUNTED',
              expectedAtCount: 10,
              counted: 9,
              variance: -1,
            ),
          ),
          _item(_line(3, 'Fresh')),
        ]);
        await _pump(tester, service);
        expect(_actionOf(tester, 'Posted').onPressed, isNull);
        expect(_actionOf(tester, 'Counted').onPressed, isNotNull);
        expect(_actionOf(tester, 'Fresh').onPressed, isNotNull);

        await tester.tap(
          find.descendant(
            of: _rowOf('Posted'),
            matching: find.byType(IconButton),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byType(AlertDialog),
          findsNothing,
          reason: 'no count dialog for a posted line',
        );
        expect(service.entryCalls, 0);
      },
    );

    testWidgets('POSTED + COUNTED + SNAPSHOT: Post is offered', (tester) async {
      await _pump(
        tester,
        _FakeCountService([
          _item(
            _line(
              1,
              'A',
              status: 'POSTED',
              counted: 8,
              variance: -2,
              postedAt: '2026-10-08T10:00:00Z',
            ),
          ),
          _item(
            _line(
              2,
              'B',
              status: 'COUNTED',
              expectedAtCount: 10,
              counted: 9,
              variance: -1,
            ),
          ),
          _item(_line(3, 'C')),
        ]),
      );
      expect(find.text('POST COUNT'), findsOneWidget);
    });

    testWidgets('POSTED + POSTED: no Post action', (tester) async {
      await _pump(
        tester,
        _FakeCountService([
          _item(_line(1, 'A', status: 'POSTED', counted: 8, variance: -2)),
          _item(_line(2, 'B', status: 'POSTED', counted: 9, variance: -1)),
        ]),
      );
      expect(find.text('POST COUNT'), findsNothing);
    });

    testWidgets('a successful post reloads the count from the backend', (
      tester,
    ) async {
      final service = _FakeCountService([
        _item(
          _line(
            1,
            'A',
            status: 'POSTED',
            counted: 8,
            variance: -2,
            postedAt: '2026-10-08T10:00:00Z',
          ),
        ),
        _item(
          _line(
            2,
            'B',
            status: 'COUNTED',
            expectedAtCount: 10,
            counted: 9,
            variance: -1,
          ),
        ),
        _item(_line(3, 'C')),
      ]);
      await _pump(tester, service);
      await tester.tap(find.text('POST COUNT'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('POST'));
      await tester.pumpAndSettle();

      expect(service.postCalls, 1);
      expect(
        _actionOf(tester, 'B').onPressed,
        isNull,
        reason: 'B is POSTED after the reload',
      );
      expect(
        _actionOf(tester, 'C').onPressed,
        isNotNull,
        reason: 'C was never counted',
      );
      expect(
        find.text('POST COUNT'),
        findsNothing,
        reason: 'nothing left to post',
      );
    });

    testWidgets('a failed post marks nothing as posted and shows the error', (
      tester,
    ) async {
      final service = _FakeCountService([
        _item(
          _line(
            1,
            'B',
            status: 'COUNTED',
            expectedAtCount: 10,
            counted: 9,
            variance: -1,
          ),
        ),
      ])..postShouldFail = true;
      await _pump(tester, service);
      await tester.tap(find.text('POST COUNT'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('POST'));
      await tester.pumpAndSettle();

      expect(service.postCalls, 1);
      expect(
        find.textContaining('would take stock below zero'),
        findsOneWidget,
      );
      expect(
        find.text('COUNTED'),
        findsOneWidget,
        reason: 'still COUNTED, not locally POSTED',
      );
      expect(_actionOf(tester, 'B').onPressed, isNotNull);
      expect(
        find.text('POST COUNT'),
        findsOneWidget,
        reason: 'the line can still be posted',
      );
    });
  });

  group('P2C-2A: count detail and audit information', () {
    testWidgets('snapshot and expected-at-count are shown separately', (
      tester,
    ) async {
      await _pump(
        tester,
        _FakeCountService([
          _item(
            _line(
              1,
              'Cola',
              status: 'COUNTED',
              snapshot: 20,
              expectedAtCount: 17,
              counted: 18,
              variance: 1,
            ),
          ),
        ]),
      );
      expect(
        find.textContaining('System at start: 20 • Expected at count: 17'),
        findsOneWidget,
      );
      expect(find.textContaining('Counted: 18 • Variance: +1'), findsOneWidget);
      expect(
        find.textContaining('Expected 17'),
        findsNothing,
        reason: 'no lone "Expected" label',
      );
    });

    testWidgets('a legacy line does not fabricate an expected-at-count', (
      tester,
    ) async {
      await _pump(
        tester,
        _FakeCountService([
          _item(
            _line(
              1,
              'Legacy',
              status: 'POSTED',
              snapshot: 20,
              counted: 18,
              variance: -2,
            ),
          ),
        ]),
      );
      expect(
        find.textContaining('System at start: 20 • Expected at count: —'),
        findsOneWidget,
      );
      expect(find.textContaining('Expected at count: 20'), findsNothing);
      expect(
        find.textContaining('Applied variance: —'),
        findsOneWidget,
        reason: 'legacy: not recorded, not 0',
      );
    });

    testWidgets(
      'a posted line shows the applied variance next to the variance',
      (tester) async {
        await _pump(
          tester,
          _FakeCountService([
            _item(
              _line(
                1,
                'Cola',
                status: 'POSTED',
                snapshot: 20,
                expectedAtCount: 17,
                counted: 18,
                variance: 1,
                applied: 1,
                postedAt: '2026-10-08T10:45:00Z',
              ),
            ),
          ]),
        );
        expect(
          find.textContaining('Variance: +1 • Applied variance: +1'),
          findsOneWidget,
        );
      },
    );

    testWidgets('an unposted line shows — for the applied variance', (
      tester,
    ) async {
      await _pump(
        tester,
        _FakeCountService([
          _item(
            _line(
              1,
              'Cola',
              status: 'COUNTED',
              expectedAtCount: 10,
              counted: 9,
              variance: -1,
            ),
          ),
        ]),
      );
      expect(
        find.textContaining('Variance: -1 • Applied variance: —'),
        findsOneWidget,
      );
    });

    testWidgets('counted by / at are displayed when present', (tester) async {
      await _pump(
        tester,
        _FakeCountService([
          _item(
            _line(
              1,
              'Cola',
              status: 'COUNTED',
              expectedAtCount: 10,
              counted: 9,
              variance: -1,
              countedBy: 'Sok',
              countedAt: '2026-10-08T03:30:00Z',
            ),
          ),
        ]),
      );
      expect(
        find.textContaining(
          'Counted by: Sok • Counted at: ${_expectedWhen('2026-10-08T03:30:00Z')}',
        ),
        findsOneWidget,
      );
    });

    testWidgets('posted by / at are displayed when present', (tester) async {
      await _pump(
        tester,
        _FakeCountService([
          _item(
            _line(
              1,
              'Cola',
              status: 'POSTED',
              expectedAtCount: 10,
              counted: 9,
              variance: -1,
              applied: -1,
              postedBy: 'Dara',
              postedAt: '2026-10-08T03:45:00Z',
            ),
          ),
        ]),
      );
      expect(
        find.textContaining(
          'Posted by: Dara • Posted at: ${_expectedWhen('2026-10-08T03:45:00Z')}',
        ),
        findsOneWidget,
      );
    });

    testWidgets('missing audit fields show — (never null or 0)', (
      tester,
    ) async {
      await _pump(tester, _FakeCountService([_item(_line(1, 'Fresh'))]));
      expect(
        find.textContaining('Counted by: — • Counted at: —'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Posted by: — • Posted at: —'),
        findsOneWidget,
      );
      expect(find.textContaining('null'), findsNothing);
    });

    testWidgets('a fully populated posted row does not overflow at 360 dp', (
      tester,
    ) async {
      await _pump(
        tester,
        _FakeCountService([
          _item(
            _line(
              1,
              'A Rather Long Product Name That Must Not Break The Count Row',
              status: 'POSTED',
              snapshot: 1234.5,
              expectedAtCount: 1200.25,
              counted: 1199.75,
              variance: -0.5,
              applied: -0.5,
              countedBy: 'A Long Counter Name',
              countedAt: '2026-10-08T03:30:00Z',
              postedBy: 'A Long Manager Name',
              postedAt: '2026-10-08T03:45:00Z',
            ),
          ),
        ]),
        size: const Size(360, 780),
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Applied variance: -0.5'), findsOneWidget);
    });

    testWidgets(
      'the count dialog explains where expected-at-count comes from',
      (tester) async {
        await _pump(
          tester,
          _FakeCountService([
            _item(_line(1, 'Fresh', snapshot: 20)),
            _item(
              _line(
                2,
                'Again',
                status: 'COUNTED',
                snapshot: 20,
                expectedAtCount: 17,
                counted: 18,
                variance: 1,
              ),
            ),
          ]),
        );
        await tester.tap(
          find.descendant(
            of: _rowOf('Fresh'),
            matching: find.byType(IconButton),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('System at start: 20'), findsOneWidget);
        expect(
          find.text('Expected at count: captured when you save the count'),
          findsOneWidget,
        );
        await tester.tap(find.text('CANCEL'));
        await tester.pumpAndSettle();

        await tester.tap(
          find.descendant(
            of: _rowOf('Again'),
            matching: find.byType(IconButton),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Expected at count: captured again when you save the count',
          ),
          findsOneWidget,
        );
      },
    );
  });

  group('P2C-2A: PDF tables', () {
    final l10n = AppLocalizationsEn();

    InventoryCount count(List<Map<String, dynamic>> lines) => InventoryCount(
      snapshotDate: '2026-10-08',
      status: CountStatus.inProgress,
      items: lines.map(_item).toList(),
    );

    test(
      'the report separates both system quantities, the variance and the applied variance',
      () {
        final columns = countReportColumns(l10n);
        expect(
          columns,
          containsAll([
            'System at start',
            'Expected at count',
            'Counted',
            'Variance',
            'Applied variance',
            'Status',
          ]),
        );
        final rows = countReportRows(
          count([
            _line(
              1,
              'Cola',
              status: 'POSTED',
              snapshot: 20,
              expectedAtCount: 17,
              counted: 18,
              variance: 1,
              applied: 1,
              countedBy: 'Sok',
              countedAt: '2026-10-08T03:30:00Z',
              postedBy: 'Dara',
              postedAt: '2026-10-08T03:45:00Z',
            ),
          ]),
          l10n,
        );
        expect(rows.single.sublist(0, 7), [
          'Cola',
          '20',
          '17',
          '18',
          '+1',
          '+1',
          'POSTED',
        ]);
        expect(
          rows.single[7],
          contains('Counted by: Sok, ${_expectedWhen('2026-10-08T03:30:00Z')}'),
        );
        expect(
          rows.single[7],
          contains('Posted by: Dara, ${_expectedWhen('2026-10-08T03:45:00Z')}'),
        );
        expect(rows.single.length, columns.length);
      },
    );

    test(
      'the report prints - for anything not recorded, and 0 for a real zero',
      () {
        final rows = countReportRows(
          count([
            _line(1, 'Fresh'),
            _line(
              2,
              'Zero',
              status: 'COUNTED',
              expectedAtCount: 4,
              counted: 0,
              variance: -4,
            ),
            _line(
              3,
              'Match',
              status: 'COUNTED',
              expectedAtCount: 6,
              counted: 6,
              variance: 0,
            ),
          ]),
          l10n,
        );
        expect(rows[0].sublist(2, 6), ['-', '-', '-', '-']);
        expect(rows[0][7], 'Counted by: -, -\nPosted by: -, -');
        expect(rows[1][3], '0');
        expect(rows[1][4], '-4');
        expect(rows[2][4], '0', reason: 'zero variance is a value, not "-"');
      },
    );

    test('the count sheet labels the first quantity "System at start"', () {
      final c = count([_line(1, 'Cola', snapshot: 20)]);
      expect(countSheetColumns(l10n)[1], 'System at start');
      expect(countSheetRows(c).single, ['Cola', '20', '', '']);
    });
  });

  group('P2C-2B: net and gross variance totals', () {
    final l10n = AppLocalizationsEn();

    /// A line that takes part in the totals: COUNTED against a frozen expected-at-count.
    Map<String, dynamic> counted(
      num variance, {
      String status = 'COUNTED',
      int id = 1,
      num? applied,
    }) => _line(
      id,
      'P$id',
      status: status,
      expectedAtCount: 10,
      counted: 10 + variance,
      variance: variance,
      applied: applied,
    );

    InventoryCount count(List<Map<String, dynamic>> lines) => InventoryCount(
      snapshotDate: '2026-10-08',
      status: CountStatus.inProgress,
      items: lines.map(_item).toList(),
    );

    ({String net, String gross, int counted}) totals(
      List<Map<String, dynamic>> lines,
    ) {
      final s = count(lines).varianceSummary;
      return (
        net: countHundredths(s.netHundredths, signed: true),
        gross: countHundredths(s.grossHundredths),
        counted: s.countedLineCount,
      );
    }

    test('+3, -2, +1: net +2, gross 6, three counted lines', () {
      final t = totals([
        counted(3, id: 1),
        counted(-2, id: 2),
        counted(1, id: 3),
      ]);
      expect((t.net, t.gross, t.counted), ('+2', '6', 3));
    });

    test('an uncounted line does not take part: +3, null, -2', () {
      final t = totals([counted(3, id: 1), _line(2, 'P2'), counted(-2, id: 3)]);
      expect((t.net, t.gross, t.counted), ('+1', '5', 2));
    });

    test(
      'decimals are summed exactly, not rounded per line: +0.40, -0.25, +0.10',
      () {
        final t = totals([
          counted(0.40, id: 1),
          counted(-0.25, id: 2),
          counted(0.10, id: 3),
        ]);
        expect((t.net, t.gross, t.counted), ('+0.25', '0.75', 3));
      },
    );

    test('+3 and -3 cancel in the net but not in the gross', () {
      final t = totals([counted(3, id: 1), counted(-3, id: 2)]);
      expect((t.net, t.gross, t.counted), ('0', '6', 2));
    });

    test('a SNAPSHOT line with no variance contributes nothing', () {
      final t = totals([_line(1, 'P1')]);
      expect((t.net, t.gross, t.counted), ('0', '0', 0));
    });

    test('a COUNTED line with zero variance is counted but adds nothing', () {
      final t = totals([counted(0)]);
      expect((t.net, t.gross, t.counted), ('0', '0', 1));
    });

    test('a POSTED line takes part', () {
      final t = totals([counted(-2, status: 'POSTED')]);
      expect((t.net, t.gross, t.counted), ('-2', '2', 1));
    });

    test(
      'a legacy POSTED line (no expectedAtCount) keeps its stored variance',
      () {
        final t = totals([
          _line(
            1,
            'Legacy',
            status: 'POSTED',
            snapshot: 20,
            counted: 18,
            variance: -2,
          ),
        ]);
        expect((t.net, t.gross, t.counted), ('-2', '2', 1));
      },
    );

    test('a legacy COUNTED line (no expectedAtCount) is left out', () {
      final t = totals([
        _line(
          1,
          'Legacy',
          status: 'COUNTED',
          snapshot: 20,
          counted: 18,
          variance: -2,
        ),
      ]);
      expect((t.net, t.gross, t.counted), ('0', '0', 0));
    });

    test(
      'the applied variance is ignored: variance +2, applied +1 counts as 2',
      () {
        final t = totals([counted(2, status: 'POSTED', applied: 1)]);
        expect((t.net, t.gross, t.counted), ('+2', '2', 1));
      },
    );

    test(
      'mixed statuses: SNAPSHOT null, COUNTED +2, POSTED -1, COUNTED +0',
      () {
        final t = totals([
          _line(1, 'A'),
          counted(2, id: 2),
          counted(-1, status: 'POSTED', id: 3),
          counted(0, id: 4),
        ]);
        expect((t.net, t.gross, t.counted), ('+1', '3', 3));
      },
    );

    test('no eligible lines at all', () {
      final t = totals([]);
      expect((t.net, t.gross, t.counted), ('0', '0', 0));
    });

    test('no floating-point artifacts: 0.10 + 0.20 and 0.30 - 0.10 - 0.20', () {
      var t = totals([counted(0.10, id: 1), counted(0.20, id: 2)]);
      expect((t.net, t.gross), ('+0.30', '0.30'));
      t = totals([
        counted(0.30, id: 1),
        counted(-0.10, id: 2),
        counted(-0.20, id: 3),
      ]);
      expect(t.net, '0', reason: 'exactly zero, not 0.00 or 5e-17');
      expect(t.gross, '0.60');
    });

    test('countHundredths formats exactly', () {
      expect(countHundredths(25), '0.25');
      expect(countHundredths(600), '6');
      expect(countHundredths(-200), '-2');
      expect(countHundredths(200, signed: true), '+2');
      expect(countHundredths(-5, signed: true), '-0.05');
      expect(countHundredths(0, signed: true), '0');
      expect(countHundredths(150), '1.50');
    });

    test(
      'the PDF summary: Products, Counted lines, Net variance, Gross variance',
      () {
        final c = count([
          counted(0.40, id: 1),
          counted(-0.25, id: 2),
          counted(0.10, id: 3),
          _line(4, 'P4'),
          _line(5, 'P5'),
        ]);
        final summary = countReportSummary(c, l10n);
        expect(summary.map((e) => e.key).toList(), [
          'Products',
          'Counted lines',
          'Net variance',
          'Gross variance',
        ]);
        expect(summary.map((e) => e.value).toList(), [
          '5',
          '3',
          '+0.25',
          '0.75',
        ]);
        expect(
          summary.map((e) => e.key),
          isNot(contains('Variance')),
          reason: 'the old single total is gone',
        );
      },
    );

    test('the P2C-2A PDF detail columns are unchanged', () {
      expect(countReportColumns(l10n).sublist(1, 7), [
        'System at start',
        'Expected at count',
        'Counted',
        'Variance',
        'Applied variance',
        'Status',
      ]);
    });
  });

  group('P2C-2B: count header', () {
    InventoryCountItem line(
      int id,
      num? variance, {
      String status = 'COUNTED',
    }) => _item(
      variance == null
          ? _line(id, 'P$id')
          : _line(
              id,
              'P$id',
              status: status,
              expectedAtCount: 10,
              counted: 10 + variance,
              variance: variance,
            ),
    );

    testWidgets(
      'shows products, counted lines, net and gross (decimals kept)',
      (tester) async {
        await _pump(
          tester,
          _FakeCountService([
            line(1, 0.40),
            line(2, -0.25),
            line(3, 0.10),
            line(4, null),
            line(5, null),
          ]),
        );
        expect(find.text('5 products • 3 counted'), findsOneWidget);
        expect(
          find.text('Net variance: +0.25 • Gross variance: 0.75'),
          findsOneWidget,
        );
        expect(find.textContaining('unit(s) off'), findsNothing);
      },
    );

    testWidgets('a zero net with a non-zero gross', (tester) async {
      await _pump(tester, _FakeCountService([line(1, 3), line(2, -3)]));
      expect(find.text('Net variance: 0 • Gross variance: 6'), findsOneWidget);
    });

    testWidgets('a negative net', (tester) async {
      await _pump(tester, _FakeCountService([line(1, -2), line(2, null)]));
      expect(find.text('2 products • 1 counted'), findsOneWidget);
      expect(find.text('Net variance: -2 • Gross variance: 2'), findsOneWidget);
    });

    testWidgets('nothing counted yet: 0 counted, net 0, gross 0', (
      tester,
    ) async {
      await _pump(tester, _FakeCountService([line(1, null), line(2, null)]));
      expect(find.text('2 products • 0 counted'), findsOneWidget);
      expect(find.text('Net variance: 0 • Gross variance: 0'), findsOneWidget);
    });

    testWidgets('the header does not overflow at 360 dp', (tester) async {
      await _pump(
        tester,
        _FakeCountService([
          line(1, 1234.56),
          line(2, -987.65, status: 'POSTED'),
          line(3, null),
        ]),
        size: const Size(360, 780),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('3 products • 2 counted'), findsOneWidget);
      expect(
        find.text('Net variance: +246.91 • Gross variance: 2222.21'),
        findsOneWidget,
      );
    });
  });
}
