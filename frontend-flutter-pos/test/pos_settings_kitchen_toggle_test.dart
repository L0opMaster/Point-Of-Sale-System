import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/screens/pos_settings_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/role_permissions.dart';
import 'test_l10n_helper.dart';

// The "Send order to kitchen" switch lives in Settings -> POS Settings (Kitchen Display card), default OFF, saved with that screen's Save.

class _Dead implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(options, requestStream, cancelFuture) async => ResponseBody.fromString('{}', 500);
  @override
  void close({bool force = false}) {}
}

class _FakeSettings extends SettingsService {
  _FakeSettings(this.general) : super(ApiService());
  final Map<String, dynamic> general;
  final List<Map<String, dynamic>> generalUpdates = [];

  @override
  Future<Map<String, dynamic>> getPosSettings() async => {'currency': 'KHR'};
  @override
  Future<Map<String, dynamic>> getDiscountPresets() async => {'presets': []};
  @override
  Future<Map<String, dynamic>> getGeneral() async => general;
  @override
  Future<Map<String, dynamic>> updateGeneral(Map<String, dynamic> request) async {
    generalUpdates.add(request);
    return request;
  }

  @override
  Future<Map<String, dynamic>> updatePosSettings(Map<String, dynamic> request) async => request;
}

Future<void> _pump(WidgetTester tester, _FakeSettings fake) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1000, 6000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      settingsServiceProvider.overrideWithValue(fake),
      currentUserProvider.overrideWithValue(
          User(id: 1, email: 'a@k', fullName: 'A', roles: const ['SYSTEM_ADMIN'], permissions: kRolePermissions['SYSTEM_ADMIN'])),
      apiServiceProvider.overrideWithValue(ApiService.forTesting(Dio(BaseOptions(baseUrl: 'http://pos.test'))..httpClientAdapter = _Dead())),
    ],
    child: const MaterialApp(
      locale: Locale('en'),
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: PosSettingsScreen(),
    ),
  ));
  await tester.pumpAndSettle();
}

Finder get _tile => find.widgetWithText(SwitchListTile, 'Send order to kitchen');

void main() {
  testWidgets('it is in POS Settings and is OFF when the setting is missing', (tester) async {
    await _pump(tester, _FakeSettings(<String, dynamic>{}));
    expect(_tile, findsOneWidget);
    expect(tester.widget<SwitchListTile>(_tile).value, isFalse);
  });

  testWidgets('it shows the saved value', (tester) async {
    await _pump(tester, _FakeSettings({'kitchenSendEnabled': true}));
    expect(tester.widget<SwitchListTile>(_tile).value, isTrue);
  });

  testWidgets('turning it on and saving sends kitchenSendEnabled true to /api/settings/general', (tester) async {
    final fake = _FakeSettings({'kitchenSendEnabled': false});
    await _pump(tester, fake);
    await tester.tap(_tile);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.save).first);
    await tester.pumpAndSettle();
    expect(fake.generalUpdates, [
      {'kitchenSendEnabled': true}
    ]);
  });
}
