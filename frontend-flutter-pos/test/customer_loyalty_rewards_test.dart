import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/customer_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/loyalty_models.dart';
import 'package:frontend_flutter_pos/features/pos/screens/customer_loyalty_history_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/customer_management_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/customer_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/loyalty_service.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/customer_loyalty_card.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/loyalty_reward_banner.dart';

import 'test_l10n_helper.dart';

Reward _reward(
  int id,
  String name,
  int cost, {
  String? nameKm,
  String type = 'FIXED',
  double value = 5,
  bool active = true,
}) =>
    Reward(
      id: id,
      nameEn: name,
      nameKm: nameKm,
      pointsCost: cost,
      discountType: type,
      discountValue: value,
      active: active,
    );

PointsTransaction _tx(
  int id,
  String type,
  int points,
  int balanceAfter, {
  String? note,
  DateTime? at,
}) =>
    PointsTransaction(
      id: id,
      type: type,
      points: points,
      balanceAfter: balanceAfter,
      note: note,
      createdAt: at ?? DateTime(2026, 9, 19, 14, 5),
    );

class _FakeLoyaltyService extends LoyaltyService {
  _FakeLoyaltyService({this.rewards = const [], this.history = const []});

  List<Reward> rewards;
  List<PointsTransaction> history;
  bool failRewards = false;

  @override
  Future<List<Reward>> listRewards() async {
    if (failRewards) throw Exception('rewards down');
    return rewards;
  }

  @override
  Future<List<PointsTransaction>> getPointsHistory(int customerId) async =>
      history;

  @override
  Future<Reward> createReward(Map<String, dynamic> request) =>
      throw UnimplementedError();

  @override
  Future<Reward> updateReward(int id, Map<String, dynamic> request) =>
      throw UnimplementedError();
}

class _FakeCustomerService extends CustomerService {
  _FakeCustomerService(this.customer);

  final Customer customer;

  @override
  Future<List<Customer>> listCustomers({String query = ''}) async => [customer];

  @override
  Future<Customer?> getCustomer(int id) async => customer;

  @override
  Future<Customer> createCustomer(CreateCustomerRequest request) =>
      throw UnimplementedError();

  @override
  Future<Customer> updateCustomer(int id, CreateCustomerRequest request) =>
      throw UnimplementedError();

  @override
  Future<void> deleteCustomer(int id) => throw UnimplementedError();

  @override
  Future<CreditLedgerResponse> getCreditLedger(int customerId) =>
      throw Exception('no credit ledger');
}

/// Serves only the two raw endpoints the detail screen reads directly.
class _FakeApiService extends ApiService {
  _FakeApiService(this.customerJson);

  final Map<String, dynamic> customerJson;

  @override
  Future<T> get<T>(String path,
      {Map<String, dynamic>? queryParameters,
      T Function(Object? data)? fromJson}) async {
    if (path.endsWith('/history')) return <dynamic>[] as T;
    return customerJson as T;
  }
}

void _tallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(900, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  required _FakeLoyaltyService loyalty,
  String currency = 'USD',
  Locale locale = const Locale('en'),
  List<Override> extra = const [],
}) async {
  _tallViewport(tester);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        loyaltyServiceProvider.overrideWithValue(loyalty),
        currencyCodeProvider.overrideWith((ref) async => currency),
        ...extra,
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  tearDown(() => PosTheme.applyMainColor(const Color(0xFF009688)));

  group('nextRewardProgress', () {
    test('no rewards → nothing to show', () {
      expect(nextRewardProgress(const [], 100), isNull);
    });

    test('reward A costs 1000 and the customer has 100: 900 to go, 10% full',
        () {
      final p = nextRewardProgress([_reward(1, 'Reward A', 1000)], 100)!;

      expect(p.reward.nameEn, 'Reward A');
      expect(p.remaining, 900);
      expect(p.fraction, closeTo(0.1, 1e-9));
      expect(p.isReady, isFalse);
    });

    test(
        'targets the CHEAPEST reward not yet affordable, regardless of '
        'input order', () {
      final rewards = [
        _reward(3, 'Big', 2000),
        _reward(1, 'Small', 300),
        _reward(2, 'Medium', 1000),
      ];

      final p = nextRewardProgress(rewards, 500)!;

      expect(p.reward.nameEn, 'Medium', reason: 'Small is already affordable');
      expect(p.remaining, 500);
    });

    test(
        'a reward whose cost is EXACTLY the balance is redeemable, so the '
        'next-dearer one becomes the target', () {
      final rewards = [_reward(1, 'A', 100), _reward(2, 'B', 500)];

      final p = nextRewardProgress(rewards, 100)!;

      expect(p.reward.nameEn, 'B');
      expect(p.remaining, 400);
    });

    test('affordable everything → the dearest reward, shown as ready', () {
      final rewards = [_reward(1, 'A', 100), _reward(2, 'B', 500)];

      final p = nextRewardProgress(rewards, 5000)!;

      expect(p.reward.nameEn, 'B');
      expect(p.isReady, isTrue);
      expect(p.remaining, 0);
      expect(p.fraction, 1.0, reason: 'never overflows past a full bar');
    });

    test('inactive rewards are never a target — they cannot be redeemed', () {
      final rewards = [
        _reward(1, 'Retired', 200, active: false),
        _reward(2, 'Live', 800),
      ];

      expect(nextRewardProgress(rewards, 10)!.reward.nameEn, 'Live');
      expect(
        nextRewardProgress([_reward(1, 'Retired', 200, active: false)], 10),
        isNull,
      );
    });

    test('a free (0-point) reward is complete instead of dividing by zero', () {
      final p = nextRewardProgress([_reward(1, 'Freebie', 0)], 0)!;

      expect(p.fraction, 1.0);
      expect(p.fraction.isNaN, isFalse);
      expect(p.isReady, isTrue);
    });
  });

  group('PointsTransaction.fromJson', () {
    test(
        'reads the backend UTC timestamp as LOCAL time, so the history date '
        'is not off around midnight', () {
      final tx = PointsTransaction.fromJson({
        'id': 1,
        'type': 'EARN',
        'points': 50,
        'balanceAfter': 50,
        'createdAt': '2026-09-19T20:30:00Z',
      });

      expect(tx.createdAt!.isUtc, isFalse);
      expect(tx.createdAt, DateTime.utc(2026, 9, 19, 20, 30).toLocal());
    });

    test('a missing/garbled timestamp is simply null', () {
      expect(
        PointsTransaction.fromJson({'id': 1}).createdAt,
        isNull,
      );
      expect(
        PointsTransaction.fromJson({'id': 1, 'createdAt': 'not a date'})
            .createdAt,
        isNull,
      );
    });
  });

  group('LoyaltyRewardBanner', () {
    testWidgets('shows name, balance/cost, and how many points are missing',
        (tester) async {
      await _pump(
        tester,
        LoyaltyRewardBanner(
          progress:
              RewardProgress(reward: _reward(1, 'Reward A', 1000), points: 100),
        ),
        loyalty: _FakeLoyaltyService(),
      );

      expect(find.text('Reward A'), findsOneWidget);
      expect(find.textContaining('/1000 Points', findRichText: true),
          findsOneWidget);
      expect(find.text('900 points more to reach Reward A'), findsOneWidget);
      expect(find.text(r'$5.00 off'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator));
      expect(bar.value, closeTo(0.1, 1e-9));
    });

    testWidgets('a percent reward is labelled as a percentage', (tester) async {
      await _pump(
        tester,
        LoyaltyRewardBanner(
          progress: RewardProgress(
              reward: _reward(1, 'Ten off', 500, type: 'PERCENT', value: 10),
              points: 0),
        ),
        loyalty: _FakeLoyaltyService(),
      );

      expect(find.text('10% off'), findsOneWidget);
    });

    testWidgets('once affordable it says so instead of counting down',
        (tester) async {
      await _pump(
        tester,
        LoyaltyRewardBanner(
          progress: RewardProgress(
              reward: _reward(1, 'Reward A', 1000), points: 1500),
        ),
        loyalty: _FakeLoyaltyService(),
      );

      expect(find.text('Enough points to redeem Reward A'), findsOneWidget);
      expect(find.textContaining('points more to reach'), findsNothing);
      final bar = tester.widget<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator));
      expect(bar.value, 1.0);
    });

    testWidgets('is painted in the POS MAIN color, whichever one is chosen',
        (tester) async {
      for (final color in const [Colors.purple, Color(0xFFE53935)]) {
        PosTheme.applyMainColor(color);
        await _pump(
          tester,
          LoyaltyRewardBanner(
            progress:
                RewardProgress(reward: _reward(1, 'A', 1000), points: 100),
          ),
          loyalty: _FakeLoyaltyService(),
        );

        final box = tester
            .widgetList<Container>(find.descendant(
                of: find.byType(LoyaltyRewardBanner),
                matching: find.byType(Container)))
            .map((c) => c.decoration)
            .whereType<BoxDecoration>()
            .firstWhere((d) => d.gradient != null);
        final colors = (box.gradient! as LinearGradient).colors;

        expect(colors, contains(color));
        expect(colors, contains(PosTheme.primaryGreenDark));
      }
    });

    testWidgets('Khmer: uses the reward\'s Khmer name and Khmer wording',
        (tester) async {
      SharedPreferences.setMockInitialValues({'app_language': 'km'});
      await _pump(
        tester,
        LoyaltyRewardBanner(
          progress: RewardProgress(
              reward: _reward(1, 'Reward A', 1000, nameKm: 'រង្វាន់ ក'),
              points: 100),
        ),
        loyalty: _FakeLoyaltyService(),
        locale: const Locale('km'),
      );

      expect(find.text('រង្វាន់ ក'), findsWidgets);
      expect(find.text('ត្រូវការ 900 ពិន្ទុទៀត ដើម្បីទទួលបាន រង្វាន់ ក'),
          findsOneWidget);
    });
  });

  group('CustomerLoyaltyCard', () {
    Widget card({int points = 100, List<PointsTransaction>? history}) =>
        CustomerLoyaltyCard(
          customerName: 'Sothy Vatanak',
          points: points,
          history: history ?? [_tx(1, 'EARN', 100, 100)],
        );

    testWidgets(
        'shows the balance, a View history button and progress toward '
        'the next reward', (tester) async {
      await _pump(
        tester,
        card(),
        loyalty: _FakeLoyaltyService(rewards: [
          _reward(1, 'Reward A', 1000),
          _reward(2, 'Reward B', 3000),
        ]),
      );

      expect(find.text('Loyalty Points'), findsOneWidget);
      expect(find.text('100'), findsWidgets);
      expect(find.text('View history'), findsOneWidget);
      expect(find.text('900 points more to reach Reward A'), findsOneWidget);
      expect(find.text('Reward B'), findsNothing,
          reason: 'the card shows only the NEXT reward; the rest are on the '
              'history screen');
    });

    testWidgets('no rewards configured → just the balance and the button',
        (tester) async {
      await _pump(tester, card(), loyalty: _FakeLoyaltyService());

      expect(find.byType(LoyaltyRewardBanner), findsNothing);
      expect(find.text('View history'), findsOneWidget);
    });

    testWidgets(
        'a failing reward catalog does not break the card or the '
        'history button', (tester) async {
      await _pump(
        tester,
        card(),
        loyalty: _FakeLoyaltyService()..failRewards = true,
      );

      expect(find.byType(LoyaltyRewardBanner), findsNothing);
      await tester.tap(find.text('View history'));
      await tester.pumpAndSettle();
      expect(find.byType(CustomerLoyaltyHistoryScreen), findsOneWidget);
    });

    testWidgets(
        'View history opens the full ledger — every row, not just '
        'the latest five — plus every reward\'s progress', (tester) async {
      final history = [
        for (var i = 0; i < 8; i++) _tx(i, 'EARN', 10 + i, 100 + i),
        _tx(100, 'REDEEM', -300, 50),
        _tx(101, 'ADJUST', 25, 75, note: 'Birthday bonus'),
        _tx(102, 'EARN_REVERSE', -20, 55),
        _tx(103, 'REDEEM_REVERSE', 300, 355),
      ];
      await _pump(
        tester,
        card(history: history),
        loyalty: _FakeLoyaltyService(rewards: [
          _reward(1, 'Reward A', 1000),
          _reward(2, 'Reward B', 3000),
        ]),
      );

      await tester.tap(find.text('View history'));
      await tester.pumpAndSettle();

      expect(find.byType(CustomerLoyaltyHistoryScreen), findsOneWidget);
      expect(find.textContaining('Points History'), findsOneWidget);
      // Both rewards, each with its own progress line.
      expect(find.text('900 points more to reach Reward A'), findsOneWidget);
      expect(find.text('2900 points more to reach Reward B'), findsOneWidget);
      // All 12 ledger rows (8 earns + redeem + adjust + 2 reversals).
      expect(find.text('Earned'), findsNWidgets(8));
      expect(find.text('Redeemed'), findsOneWidget);
      expect(find.text('Manual adjustment'), findsOneWidget);
      expect(find.text('Refund reversal'), findsOneWidget);
      expect(find.text('Reward restored'), findsOneWidget);
      expect(find.text('Birthday bonus'), findsOneWidget);
      expect(find.text('-300'), findsOneWidget);
      expect(find.text('+25'), findsOneWidget);
      expect(find.text('Balance 50'), findsOneWidget);
      expect(find.text('19/09/2026 · 14:05'), findsNWidgets(12));
    });

    testWidgets('an empty ledger says so instead of showing a blank list',
        (tester) async {
      await _pump(tester, card(points: 0, history: const []),
          loyalty: _FakeLoyaltyService());

      await tester.tap(find.text('View history'));
      await tester.pumpAndSettle();

      expect(find.text('No point activity yet'), findsOneWidget);
    });
  });

  group('customer detail screen', () {
    testWidgets(
        'carries the loyalty card: balance, next reward, and a '
        'working View history button', (tester) async {
      final customer = Customer.fromJson({
        'id': 1,
        'nameEn': 'Sothy Vatanak',
        'displayName': 'Sothy Vatanak',
        'loyaltyPoints': 100,
      });
      final loyalty = _FakeLoyaltyService(
        rewards: [_reward(1, 'Reward A', 1000)],
        history: [
          _tx(1, 'EARN', 60, 100),
          _tx(2, 'EARN', 40, 40),
        ],
      );

      _tallViewport(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            loyaltyServiceProvider.overrideWithValue(loyalty),
            customerServiceProvider
                .overrideWithValue(_FakeCustomerService(customer)),
            apiServiceProvider.overrideWithValue(_FakeApiService({
              'id': 1,
              'nameEn': 'Sothy Vatanak',
              'displayName': 'Sothy Vatanak',
              'loyaltyPoints': 100,
            })),
            currencyCodeProvider.overrideWith((ref) async => 'USD'),
          ],
          child: const MaterialApp(
            localizationsDelegates: testLocalizationsDelegates,
            supportedLocales: testSupportedLocales,
            home: CustomerManagementScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Sothy Vatanak').first);
      await tester.pumpAndSettle();

      expect(find.byType(CustomerLoyaltyCard), findsOneWidget);
      expect(find.text('900 points more to reach Reward A'), findsOneWidget);

      await tester.tap(find.text('View history'));
      await tester.pumpAndSettle();

      expect(find.byType(CustomerLoyaltyHistoryScreen), findsOneWidget);
      expect(find.text('Earned'), findsNWidgets(2));
    });
  });
}
