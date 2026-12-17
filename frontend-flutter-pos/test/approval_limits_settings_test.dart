import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/screens/pos_settings_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/store_settings_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/settings_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/role_permissions.dart';
import 'test_l10n_helper.dart';

class _Dead implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(options, requestStream, cancelFuture) async => ResponseBody.fromString('{}', 500);
  @override
  void close({bool force = false}) {}
}

class _FakeSettings extends SettingsService {
  _FakeSettings({this.currency = 'KHR', this.cashOut = 400000, this.discount = 10, this.refund = 400000}) : super(ApiService());
  final String currency;
  final num cashOut;
  final num discount;
  final num refund;
  final List<Map<String, dynamic>> updates = [];

  @override
  Future<Map<String, dynamic>> getPosSettings() async =>
      {'discountLimitPercent': discount, 'cashOutLimit': cashOut, 'refundApprovalLimit': refund, 'currency': currency};
  @override
  Future<Map<String, dynamic>> getDiscountPresets() async => {'presets': []};
  @override
  Future<Map<String, dynamic>> getGeneral() async => {'kitchenSendEnabled': false};
  @override
  Future<Map<String, dynamic>> updateGeneral(Map<String, dynamic> request) async => request;
  @override
  Future<Map<String, dynamic>> updatePosSettings(Map<String, dynamic> request) async {
    updates.add(request);
    return request;
  }
}

// A cashier is given SETTINGS_POS_MANAGE so the Save button is theirs to press: the point is that no limit is ever in the payload.
User _user(String role) => User(
    id: 1,
    email: '$role@k',
    fullName: role,
    roles: [role],
    permissions: role == 'CASHIER' ? [...?kRolePermissions[role], 'SETTINGS_POS_MANAGE'] : kRolePermissions[role]);

final _l10n = AppLocalizationsEn();

Future<void> _pump(WidgetTester tester, _FakeSettings fake, User user) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1000, 6000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      settingsServiceProvider.overrideWithValue(fake),
      currentUserProvider.overrideWithValue(user),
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

Finder _field(String label) => find.widgetWithText(TextField, label);

/// The approval limits are COMPANY values: they are edited only in "Company & store settings" (by a user with access to every store),
/// never on POS Settings, which links there instead.
void main() {
  testWidgets('POS Settings no longer has the approval-limit boxes', (tester) async {
    await _pump(tester, _FakeSettings(), _user('SYSTEM_ADMIN'));
    expect(find.text(_l10n.approvalLimitsTitle), findsNothing);
    expect(_field(_l10n.approvalLimitDiscountLabel), findsNothing);
    expect(_field(_l10n.approvalLimitCashOutLabel('KHR')), findsNothing);
    expect(_field(_l10n.approvalLimitRefundLabel('KHR')), findsNothing);
  });

  testWidgets('it shows a link to Company & store settings that opens that screen', (tester) async {
    await _pump(tester, _FakeSettings(), _user('SYSTEM_ADMIN'));
    final link = find.byKey(const ValueKey('settings-limits-link'));
    expect(link, findsOneWidget);
    expect(find.descendant(of: link, matching: find.text(_l10n.storeSettingsTitle)), findsOneWidget);
    await tester.ensureVisible(link);
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(find.byType(StoreSettingsScreen), findsOneWidget);
  });

  testWidgets('saving POS Settings never sends a limit, for an administrator or a cashier', (tester) async {
    for (final role in ['SYSTEM_ADMIN', 'CASHIER']) {
      final fake = _FakeSettings();
      await _pump(tester, fake, _user(role));
      await tester.tap(find.byIcon(Icons.save).first);
      await tester.pumpAndSettle();
      expect(fake.updates, hasLength(1), reason: role);
      expect(fake.updates.single.containsKey('discountLimitPercent'), isFalse, reason: role);
      expect(fake.updates.single.containsKey('cashOutLimit'), isFalse, reason: role);
      expect(fake.updates.single.containsKey('refundApprovalLimit'), isFalse, reason: role);
    }
  });
}
