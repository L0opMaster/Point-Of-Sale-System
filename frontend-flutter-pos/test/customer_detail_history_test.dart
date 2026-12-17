// The customer detail screen (opened from the customer list):
//  - "Credit Sales" shows the first 3 sales, with a See all / Hide toggle;
//  - "Purchase History" pages like the POS catalog (15 per request, newest
//    first, the next page as the list is scrolled);
//  - a scroll-to-top button appears once the page is scrolled well down.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/widgets/scroll_to_top_button.dart';
import 'package:frontend_flutter_pos/features/pos/models/customer_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/loyalty_models.dart';
import 'package:frontend_flutter_pos/features/pos/screens/customer_management_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/customer_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/loyalty_service.dart';

import 'test_l10n_helper.dart';

final Map<String, dynamic> _customerJson = {
  'id': 1,
  'nameEn': 'Sothy Vatanak',
  'displayName': 'Sothy Vatanak',
  'loyaltyPoints': 100,
};

class _FakeLoyaltyService extends LoyaltyService {
  @override
  Future<List<Reward>> listRewards() async => const [];

  @override
  Future<List<PointsTransaction>> getPointsHistory(int customerId) async =>
      const [];

  @override
  Future<Reward> createReward(Map<String, dynamic> request) =>
      throw UnimplementedError();

  @override
  Future<Reward> updateReward(int id, Map<String, dynamic> request) =>
      throw UnimplementedError();
}

class _FakeCustomerService extends CustomerService {
  _FakeCustomerService(this.creditSales);

  final int creditSales;

  @override
  Future<List<Customer>> listCustomers({String query = ''}) async =>
      [Customer.fromJson(_customerJson)];

  @override
  Future<Customer?> getCustomer(int id) async =>
      Customer.fromJson(_customerJson);

  @override
  Future<Customer> createCustomer(CreateCustomerRequest request) =>
      throw UnimplementedError();

  @override
  Future<Customer> updateCustomer(int id, CreateCustomerRequest request) =>
      throw UnimplementedError();

  @override
  Future<void> deleteCustomer(int id) => throw UnimplementedError();

  @override
  Future<CreditLedgerResponse> getCreditLedger(int customerId) async =>
      CreditLedgerResponse(
        customerId: customerId,
        customerName: 'Sothy Vatanak',
        creditBalance: 0,
        creditLimit: 1000000,
        creditHold: false,
        entries: [
          for (var i = 1; i <= creditSales; i++)
            CreditLedgerEntry(
              entryType: 'CREDIT_SALE',
              saleId: i,
              invoiceNumber: 'TKT-$i',
              amount: 1000.0 * i,
              remainingAmount: 0,
              createdAt: '2026-09-21T10:00:00',
            ),
        ],
      );
}

/// Serves the customer plus [historyCount] sales one page at a time, newest
/// first (sale ids counting down), like the real backend, and records which
/// pages were asked for.
class _PagedApi extends ApiService {
  _PagedApi(this.historyCount);

  final int historyCount;
  final List<Map<String, dynamic>> historyRequests = [];

  @override
  Future<T> get<T>(String path,
      {Map<String, dynamic>? queryParameters,
      T Function(Object? data)? fromJson}) async {
    if (path.endsWith('/history')) {
      historyRequests.add({...?queryParameters});
      final page = (queryParameters?['page'] as int?) ?? 0;
      final size = (queryParameters?['size'] as int?) ?? historyCount;
      final all = [
        for (var i = 0; i < historyCount; i++)
          {
            'saleId': 1000 - i,
            'grandTotal': 10.0,
            'status': 'PAID',
            'createdAt': '2026-09-21T10:00:00',
          },
      ];
      return all.skip(page * size).take(size).toList() as T;
    }
    return _customerJson as T;
  }
}

Future<_PagedApi> _openDetail(
  WidgetTester tester, {
  int creditSales = 0,
  int historyCount = 0,
  Size size = const Size(900, 700),
  bool openFirstCustomer = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final api = _PagedApi(historyCount);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      loyaltyServiceProvider.overrideWithValue(_FakeLoyaltyService()),
      customerServiceProvider
          .overrideWithValue(_FakeCustomerService(creditSales)),
      apiServiceProvider.overrideWithValue(api),
      currencyCodeProvider.overrideWith((ref) async => 'USD'),
    ],
    child: const MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: CustomerManagementScreen(),
    ),
  ));
  await tester.pumpAndSettle();
  if (openFirstCustomer) {
    await tester.tap(find.text('Sothy Vatanak').first);
    await tester.pumpAndSettle();
  }
  return api;
}

/// The detail screen's own list (the customer list behind it is offstage).
Finder get _detailList => find.byType(ListView).last;

/// Advances a bounded amount of time. Used instead of `pumpAndSettle` while
/// the load-more spinner may be on screen: an indeterminate spinner animates
/// forever, so the tree never "settles".
Future<void> _advance(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => PosTheme.applyMainColor(const Color(0xFF009688)));

  testWidgets(
      'the customer list avatar circles follow the main color, not a fixed '
      'green', (tester) async {
    const orange = Color(0xFFFF9800);
    PosTheme.applyMainColor(orange);
    await _openDetail(tester, openFirstCustomer: false);

    final avatars = tester.widgetList<CircleAvatar>(find.byType(CircleAvatar));
    expect(avatars, isNotEmpty);
    expect(avatars.every((a) => a.backgroundColor == orange), isTrue);
  });

  group('Credit Sales', () {
    testWidgets(
        'collapsed to the first 3 sales, See all shows the rest and Hide '
        'collapses it again', (tester) async {
      await _openDetail(tester, creditSales: 5);
      await tester.scrollUntilVisible(find.text('TKT-1'), 300,
          scrollable: find.byType(Scrollable).last);

      expect(find.text('TKT-1'), findsOneWidget);
      expect(find.text('TKT-3'), findsOneWidget);
      expect(find.text('TKT-4'), findsNothing);
      expect(find.text('TKT-5'), findsNothing);
      expect(find.text('See all'), findsOneWidget);
      expect(find.text('Hide'), findsNothing);

      await tester.tap(find.text('See all'));
      await tester.pumpAndSettle();
      expect(find.text('TKT-4'), findsOneWidget);
      expect(find.text('TKT-5'), findsOneWidget);
      expect(find.text('Hide'), findsOneWidget);
      expect(find.text('See all'), findsNothing);

      await tester.tap(find.text('Hide'));
      await tester.pumpAndSettle();
      expect(find.text('TKT-3'), findsOneWidget);
      expect(find.text('TKT-4'), findsNothing);
      expect(find.text('See all'), findsOneWidget);
    });

    testWidgets('no button when there are no more than 3 credit sales',
        (tester) async {
      await _openDetail(tester, creditSales: 3);
      await tester.scrollUntilVisible(find.text('TKT-3'), 300,
          scrollable: find.byType(Scrollable).last);

      expect(find.text('TKT-3'), findsOneWidget);
      expect(find.text('See all'), findsNothing);
      expect(find.text('Hide'), findsNothing);
    });
  });

  group('Purchase History', () {
    testWidgets(
        'loads 15 sales, then the next page as the list is scrolled, until a '
        'short page ends it', (tester) async {
      final api = await _openDetail(tester, historyCount: 40);

      // First request: page 0, 15 per page.
      expect(api.historyRequests, [
        {'page': 0, 'size': 15}
      ]);

      // Scroll to the bottom repeatedly; each arrival extends the list.
      for (var i = 0; i < 25; i++) {
        await tester.drag(_detailList, const Offset(0, -900));
        await _advance(tester);
      }
      await tester.pumpAndSettle(); // the last page has arrived: no spinner

      // 40 sales = pages of 15, 15, 10 (the short one ends it), and nothing
      // beyond was requested.
      expect(api.historyRequests.map((r) => r['page']), [0, 1, 2]);
      expect(api.historyRequests.every((r) => r['size'] == 15), isTrue);
      // Newest first: the oldest of the 40 (sale #961) is the very last row.
      expect(find.text('Sale #961'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets(
        'a screen tall enough to show a whole page keeps loading pages by '
        'itself', (tester) async {
      final api = await _openDetail(tester,
          historyCount: 40, size: const Size(900, 9000));

      expect(api.historyRequests.map((r) => r['page']), [0, 1, 2]);
      expect(find.text('Sale #961'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('a customer with under a page of sales never asks for more',
        (tester) async {
      final api = await _openDetail(tester,
          historyCount: 5, size: const Size(900, 9000));

      expect(api.historyRequests, hasLength(1));
      expect(find.text('Sale #996'), findsOneWidget);
    });
  });

  group('scroll to top', () {
    testWidgets(
        'appears once the page is scrolled well down, and takes you back to '
        'the top', (tester) async {
      await _openDetail(tester, historyCount: 40);

      double offset() =>
          tester.state<ScrollableState>(find.byType(Scrollable).last)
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
        await tester.drag(_detailList, const Offset(0, -600));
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
