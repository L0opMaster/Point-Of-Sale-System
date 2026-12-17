// The Points History screen (opened from a customer's loyalty card):
//  - "Rewards" shows the first 3 rewards, with a See all / Hide toggle;
//  - "History" pages like the POS catalog (the card hands over the first 15
//    rows, the rest load 15 at a time as the list is scrolled);
//  - a scroll-to-top button appears once the page is scrolled well down.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/core/widgets/scroll_to_top_button.dart';
import 'package:frontend_flutter_pos/features/pos/models/loyalty_models.dart';
import 'package:frontend_flutter_pos/features/pos/screens/customer_loyalty_history_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/loyalty_service.dart';

import 'test_l10n_helper.dart';

/// Newest first: row 0 is the newest (highest id).
List<PointsTransaction> _ledger(int count) => [
      for (var i = 0; i < count; i++)
        PointsTransaction(
          id: 1000 - i,
          type: 'EARN',
          points: 5,
          balanceAfter: 5 * (count - i),
          note: 'Ledger row $i',
          createdAt: DateTime(2026, 9, 21, 12).subtract(Duration(minutes: i)),
        ),
    ];

class _FakeLoyaltyService extends LoyaltyService {
  _FakeLoyaltyService({this.ledger = const [], this.rewardCount = 0});

  final List<PointsTransaction> ledger;
  final int rewardCount;
  final List<Map<String, int>> pageRequests = [];

  @override
  Future<List<Reward>> listRewards() async => [
        for (var i = 1; i <= rewardCount; i++)
          Reward(
            id: i,
            nameEn: 'Reward $i',
            pointsCost: 10 * i,
            discountType: 'FIXED',
            discountValue: i.toDouble(),
            active: true,
          ),
      ];

  @override
  Future<List<PointsTransaction>> getPointsHistory(int customerId) async =>
      ledger;

  @override
  Future<List<PointsTransaction>> getPointsHistoryPage(
    int customerId, {
    int page = 0,
    int size = kPointsHistoryPageSize,
  }) async {
    pageRequests.add({'page': page, 'size': size});
    return ledger.skip(page * size).take(size).toList();
  }

  @override
  Future<Reward> createReward(Map<String, dynamic> request) =>
      throw UnimplementedError();

  @override
  Future<Reward> updateReward(int id, Map<String, dynamic> request) =>
      throw UnimplementedError();
}

/// Opens the screen the way the loyalty card does: the first page of [ledger]
/// as `history`, plus a `customerId` so it can fetch the rest — unless
/// [withCustomerId] is false (a caller with the whole ledger already).
Future<_FakeLoyaltyService> _open(
  WidgetTester tester, {
  List<PointsTransaction> ledger = const [],
  int rewardCount = 0,
  bool withCustomerId = true,
  Size size = const Size(900, 700),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final service = _FakeLoyaltyService(ledger: ledger, rewardCount: rewardCount);
  await tester.pumpWidget(ProviderScope(
    overrides: [loyaltyServiceProvider.overrideWithValue(service)],
    child: MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: CustomerLoyaltyHistoryScreen(
        customerName: 'Sothy Vatanak',
        points: 500,
        history: withCustomerId
            ? ledger.take(kPointsHistoryPageSize).toList()
            : ledger,
        customerId: withCustomerId ? 1 : null,
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return service;
}

/// Advances a bounded amount of time. Used instead of `pumpAndSettle` while
/// the load-more spinner may be on screen: an indeterminate spinner animates
/// forever, so the tree never "settles".
Future<void> _advance(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

void main() {
  tearDown(() => PosTheme.applyMainColor(const Color(0xFF009688)));

  group('Rewards', () {
    testWidgets(
        'collapsed to the first 3 rewards, See all shows the rest and Hide '
        'collapses it again', (tester) async {
      await _open(tester, rewardCount: 5);

      expect(find.text('Reward 1'), findsOneWidget);
      expect(find.text('Reward 3'), findsOneWidget);
      expect(find.text('Reward 4'), findsNothing);
      expect(find.text('Reward 5'), findsNothing);
      expect(find.text('See all'), findsOneWidget);
      expect(find.text('Hide'), findsNothing);

      await tester.tap(find.text('See all'));
      await tester.pumpAndSettle();
      expect(find.text('Reward 4'), findsOneWidget);
      expect(find.text('Reward 5'), findsOneWidget);
      expect(find.text('Hide'), findsOneWidget);
      expect(find.text('See all'), findsNothing);

      await tester.tap(find.text('Hide'));
      await tester.pumpAndSettle();
      expect(find.text('Reward 3'), findsOneWidget);
      expect(find.text('Reward 4'), findsNothing);
      expect(find.text('See all'), findsOneWidget);
    });

    testWidgets('no button when there are no more than 3 rewards',
        (tester) async {
      await _open(tester, rewardCount: 3);

      expect(find.text('Reward 3'), findsOneWidget);
      expect(find.text('See all'), findsNothing);
      expect(find.text('Hide'), findsNothing);
    });
  });

  group('History', () {
    testWidgets(
        'shows the first page it was handed with no request, then loads the '
        'next 15 as the list is scrolled, until a short page ends it',
        (tester) async {
      final service = await _open(tester, ledger: _ledger(40));

      // The card already fetched page 0 — opening costs no request.
      expect(service.pageRequests, isEmpty);
      expect(find.text('Ledger row 0'), findsOneWidget);

      for (var i = 0; i < 25; i++) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
        await _advance(tester);
      }
      await tester.pumpAndSettle(); // the last page has arrived: no spinner

      // 40 rows = 15 (handed over) + 15 + 10; the short page ends it.
      expect(service.pageRequests.map((r) => r['page']), [1, 2]);
      expect(service.pageRequests.every((r) => r['size'] == 15), isTrue);
      // Newest first, the oldest row is the very last one.
      expect(find.text('Ledger row 39'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets(
        'a screen tall enough to show a whole page keeps loading pages by '
        'itself', (tester) async {
      final service = await _open(tester,
          ledger: _ledger(40), size: const Size(900, 9000));

      expect(service.pageRequests.map((r) => r['page']), [1, 2]);
      expect(find.text('Ledger row 39'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('a ledger shorter than a page never asks for more',
        (tester) async {
      final service = await _open(tester,
          ledger: _ledger(5), size: const Size(900, 9000));

      expect(service.pageRequests, isEmpty);
      expect(find.text('Ledger row 4'), findsOneWidget);
    });

    testWidgets(
        'without a customer id there is nothing to fetch: the given history '
        'is shown as it is, even when it is a full page long', (tester) async {
      final service = await _open(tester,
          ledger: _ledger(15), withCustomerId: false, size: const Size(900, 9000));

      expect(service.pageRequests, isEmpty);
      expect(find.text('Ledger row 14'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  });

  group('scroll to top', () {
    testWidgets(
        'appears once the page is scrolled well down, and takes you back to '
        'the top', (tester) async {
      await _open(tester, ledger: _ledger(40));

      double offset() => tester
          .state<ScrollableState>(find.byType(Scrollable).last)
          .position
          .pixels;
      double buttonOpacity() => tester
          .widget<AnimatedOpacity>(find.descendant(
            of: find.byType(ScrollToTopButton),
            matching: find.byType(AnimatedOpacity),
          ))
          .opacity;

      expect(buttonOpacity(), 0);

      // Scroll past two screenfuls (2 × 700px).
      while (offset() < 1500) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
        await _advance(tester);
      }
      expect(buttonOpacity(), 1);

      await tester.tap(find.byType(ScrollToTopButton));
      // The scroll animation runs 400ms; the spinner may still be on screen.
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(offset(), 0);
      expect(buttonOpacity(), 0);
    });
  });
}
