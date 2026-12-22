import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/pos_settings_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/printing/cash_drawer_commands.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/settings_service.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
        apiServiceProvider.overrideWithValue(
          ApiService.forTesting(
            Dio(BaseOptions(baseUrl: 'http://pos.test'))
              ..httpClientAdapter = _DeadAdapter(),
          ),
        ),
      ],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PosSettingsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('Mobile CashDrawerSettings', () {
    test('defaults OFF + ON_PAYMENT and enforces cash-only gating', () {
      final defaults = CashDrawerSettings.fromMap(<String, dynamic>{});
      expect(defaults.enabled, isFalse);
      expect(defaults.openMode, CashDrawerOpenMode.onPayment);
      expect(defaults.shouldTriggerOnPayment(usedCash: true), isFalse);

      final onPrint = CashDrawerSettings.fromMap({
        'cashDrawerEnabled': true,
        'cashDrawerOpenMode': 'ON_PRINT',
      });
      expect(onPrint.shouldTriggerOnPrint(usedCash: true), isTrue);
      expect(onPrint.shouldTriggerOnPrint(usedCash: false), isFalse);
      expect(onPrint.shouldTriggerOnPayment(usedCash: true), isFalse);
    });
  });

  group('Mobile PosSettingsScreen cash drawer UI', () {
    testWidgets('defaults OFF and toggles ON to save ON_PRINT', (tester) async {
      final fake = _FakeSettingsService(<String, dynamic>{});
      await _pumpSettings(tester, fake);

      final switchFinder = find.byKey(const ValueKey('mobile-pos-cash-drawer-switch'));
      expect(switchFinder, findsOneWidget);
      expect(tester.widget<SwitchListTile>(switchFinder).value, isFalse);

      await tester.tap(switchFinder);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('mobile-pos-cash-drawer-on-print')));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.save).first);
      await tester.pumpAndSettle();

      expect(fake.posUpdates, hasLength(1));
      expect(fake.posUpdates.single['cashDrawerEnabled'], isTrue);
      expect(fake.posUpdates.single['cashDrawerOpenMode'], equals('ON_PRINT'));
    });
  });
}
