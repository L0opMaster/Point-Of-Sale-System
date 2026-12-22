import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/screens/payment_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/pos_settings_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/cash_drawer_commands.dart';
import 'package:frontend_flutter_pos/features/pos/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/role_permissions.dart';
import 'test_l10n_helper.dart';

class _DeadAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(options, requestStream, cancelFuture) async =>
      ResponseBody.fromString('{}', 500);

  @override
  void close({bool force = false}) {}
}

class _FakeSettingsService extends SettingsService {
  _FakeSettingsService(this.initialPos) : super(ApiService());

  final Map<String, dynamic> initialPos;
  final List<Map<String, dynamic>> posUpdates = [];

  @override
  Future<Map<String, dynamic>> getPosSettings() async => initialPos;

  @override
  Future<Map<String, dynamic>> getDiscountPresets() async => {'presets': []};

  @override
  Future<Map<String, dynamic>> getGeneral() async => {'kitchenSendEnabled': false};

  @override
  Future<Map<String, dynamic>> updateGeneral(Map<String, dynamic> request) async =>
      request;

  @override
  Future<Map<String, dynamic>> updatePosSettings(
      Map<String, dynamic> request) async {
    posUpdates.add(request);
    return request;
  }
}

Future<void> _pumpSettings(WidgetTester tester, _FakeSettingsService fake) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1200, 7000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsServiceProvider.overrideWithValue(fake),
        currentUserProvider.overrideWithValue(
          User(
            id: 1,
            email: 'owner@kaknnea.local',
            fullName: 'Owner',
            roles: const ['SYSTEM_ADMIN'],
            permissions: kRolePermissions['SYSTEM_ADMIN'],
          ),
        ),
        apiServiceProvider.overrideWithValue(
          ApiService.forTesting(
            Dio(BaseOptions(baseUrl: 'http://pos.test'))
              ..httpClientAdapter = _DeadAdapter(),
          ),
        ),
      ],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: PosSettingsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('CashDrawerSettings model & cash-only gating', () {
    test('defaults are OFF and ON_PAYMENT', () {
      final settings = CashDrawerSettings.fromMap(<String, dynamic>{});
      expect(settings.enabled, isFalse);
      expect(settings.openMode, CashDrawerOpenMode.onPayment);
      expect(settings.shouldTriggerOnPayment(usedCash: true), isFalse);
      expect(settings.shouldTriggerOnPrint(usedCash: true), isFalse);
    });

    test('ON_PAYMENT triggers only on payment stage and only when Cash is used', () {
      final settings = CashDrawerSettings.fromMap({
        'cashDrawerEnabled': true,
        'cashDrawerOpenMode': 'ON_PAYMENT',
      });
      // Cash used (Charge Cash, Pay Full Amount = Cash, or Split containing Cash)
      expect(settings.shouldTriggerOnPayment(usedCash: true), isTrue);
      expect(settings.shouldTriggerOnPrint(usedCash: true), isFalse);
      // Non-cash (Card / KHQR / Bank Transfer) never opens drawer
      expect(settings.shouldTriggerOnPayment(usedCash: false), isFalse);
      expect(settings.shouldTriggerOnPrint(usedCash: false), isFalse);
    });

    test('ON_PRINT triggers only on print stage and only when Cash is used', () {
      final settings = CashDrawerSettings.fromMap({
        'cashDrawerEnabled': true,
        'cashDrawerOpenMode': 'ON_PRINT',
      });
      expect(settings.shouldTriggerOnPayment(usedCash: true), isFalse);
      expect(settings.shouldTriggerOnPrint(usedCash: true), isTrue);
      expect(settings.shouldTriggerOnPrint(usedCash: false), isFalse);
    });

    test('split payment detection identifies cash vs non-cash splits', () {
      final cashSplitOnly = [
        SplitRow(id: 0, method: PaymentMethod.cash, amount: 10)
          ..status = SplitStatus.authorized,
      ];
      final mixedCashAndCard = [
        SplitRow(id: 0, method: PaymentMethod.card, amount: 5)
          ..status = SplitStatus.authorized,
        SplitRow(id: 1, method: PaymentMethod.cash, amount: 5)
          ..status = SplitStatus.authorized,
      ];
      final nonCashOnly = [
        SplitRow(id: 0, method: PaymentMethod.khqr, amount: 5)
          ..status = SplitStatus.authorized,
        SplitRow(id: 1, method: PaymentMethod.card, amount: 5)
          ..status = SplitStatus.authorized,
      ];
      final voidedCash = [
        SplitRow(id: 0, method: PaymentMethod.cash, amount: 5)
          ..status = SplitStatus.pending,
        SplitRow(id: 1, method: PaymentMethod.card, amount: 5)
          ..status = SplitStatus.authorized,
      ];

      bool usesCash(List<SplitRow> splits) => splits.any(
            (s) => s.status == SplitStatus.authorized && s.method == PaymentMethod.cash,
          );

      expect(usesCash(cashSplitOnly), isTrue);
      expect(usesCash(mixedCashAndCard), isTrue);
      expect(usesCash(nonCashOnly), isFalse);
      expect(usesCash(voidedCash), isFalse);
    });

    test('kCashDrawerKickBytes uses standard ESC p 0 25 250 pulse', () {
      expect(kCashDrawerKickBytes, equals(<int>[0x1B, 0x70, 0x00, 0x19, 0xFA]));
    });
  });

  group('PosSettingsScreen cash drawer UI', () {
    testWidgets('defaults to OFF and hides timing options until enabled', (tester) async {
      final fake = _FakeSettingsService(<String, dynamic>{});
      await _pumpSettings(tester, fake);

      final switchFinder = find.byKey(const ValueKey('pos-settings-cash-drawer-switch'));
      expect(switchFinder, findsOneWidget);
      expect(tester.widget<SwitchListTile>(switchFinder).value, isFalse);
      expect(find.byKey(const ValueKey('pos-settings-cash-drawer-on-payment')), findsNothing);
      expect(find.byKey(const ValueKey('pos-settings-cash-drawer-on-print')), findsNothing);
    });

    testWidgets('enabling switch reveals ON_PAYMENT default, switching to ON_PRINT persists cleanly',
        (tester) async {
      final fake = _FakeSettingsService(<String, dynamic>{});
      await _pumpSettings(tester, fake);

      final switchFinder = find.byKey(const ValueKey('pos-settings-cash-drawer-switch'));
      await tester.tap(switchFinder);
      await tester.pumpAndSettle();

      expect(tester.widget<SwitchListTile>(switchFinder).value, isTrue);
      expect(find.byKey(const ValueKey('pos-settings-cash-drawer-on-payment')), findsOneWidget);
      expect(find.byKey(const ValueKey('pos-settings-cash-drawer-on-print')), findsOneWidget);
      expect(find.byKey(const ValueKey('pos-settings-cash-drawer-test-button')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('pos-settings-cash-drawer-on-print')));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.save).first);
      await tester.pumpAndSettle();

      expect(fake.posUpdates, hasLength(1));
      expect(fake.posUpdates.single['cashDrawerEnabled'], isTrue);
      expect(fake.posUpdates.single['cashDrawerOpenMode'], equals('ON_PRINT'));
    });
  });
}
