// The company printer fields that nothing reads (receipt paper width, kitchen printer name, invoice printer name / type / address) are
// hidden from the settings screens; their columns stay and are never overwritten by a save.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/screens/pos_settings_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/settings_modules_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/settings_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/role_permissions.dart';
import 'test_l10n_helper.dart';

final _l10n = AppLocalizationsEn();

class _Dead implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(options, requestStream, cancelFuture) async => ResponseBody.fromString('{}', 500);
  @override
  void close({bool force = false}) {}
}

class _FakeSettings extends SettingsService {
  _FakeSettings() : super(ApiService());
  final List<Map<String, dynamic>> updates = [];

  @override
  Future<Map<String, dynamic>> getPosSettings() async =>
      {'enableKitchenDisplay': true, 'receiptPaperWidth': 80, 'kitchenPrinterName': 'Pass', 'currency': 'USD'};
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

class _FakeApi extends ApiService {
  final List<String> calls = [];
  final Map<String, dynamic> responses = {
    '/api/settings/general': {'defaultLanguage': 'en', 'currency': 'USD', 'receiptFooter': 'General footer'},
    '/api/settings/company-profile': {'businessName': 'Kaknnea Cafe', 'address': 'Phnom Penh', 'phone': '012345678'},
    '/api/settings/tax': {'taxRate': 0.1, 'taxEnabled': true, 'showTax': true},
    '/api/settings/printers': {
      'printerName': 'Front desk',
      'printerType': 'thermal',
      'printerAddress': '192.168.1.50',
      'invoiceFooter': 'Printer-only footer',
    },
    '/api/settings/payment-methods': {'content': []},
    '/api/settings/currencies': {'content': []},
  };

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async =>
      (responses[path] ?? <String, dynamic>{}) as T;

  @override
  Future<T> put<T>(String path, {Object? data, Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async {
    calls.add('PUT $path $data');
    return (data as Map).cast<String, dynamic>() as T;
  }
}

User _admin() => User(id: 1, email: 'a@k', fullName: 'a', roles: const ['SYSTEM_ADMIN'], permissions: kRolePermissions['SYSTEM_ADMIN']);

void main() {
  testWidgets('POS Settings has no paper-width or kitchen-printer field, and a save does not send them', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1000, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = _FakeSettings();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        settingsServiceProvider.overrideWithValue(fake),
        currentUserProvider.overrideWithValue(_admin()),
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
    expect(find.text(_l10n.posSettingsScreenPaperWidth), findsNothing);
    expect(find.text(_l10n.posSettingsScreenKitchenPrinterLabel), findsNothing, reason: 'even with the kitchen display on');
    expect(find.widgetWithText(TextField, 'Pass'), findsNothing);
    await tester.tap(find.byIcon(Icons.save).first);
    await tester.pumpAndSettle();
    expect(fake.updates, hasLength(1));
    expect(fake.updates.single.containsKey('receiptPaperWidth'), isFalse);
    expect(fake.updates.single.containsKey('kitchenPrinterName'), isFalse);
  });

  testWidgets('the Printers card of the company settings shows only the invoice footer, and saves only that', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(800, 5000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _FakeApi();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        settingsServiceProvider.overrideWithValue(SettingsService(api)),
        currentUserProvider.overrideWithValue(_admin()),
        // the system administrator is top management here by permission (SETTINGS_MANAGE) + the all-stores flag of /api/auth/me
        storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
      ],
      child: const MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: SettingsModulesScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    // Settings is a category hub: open Printers & Hardware first.
    await tester.tap(find.byKey(const ValueKey('settings-category-hardware')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Front desk'), findsNothing);
    expect(find.widgetWithText(TextField, '192.168.1.50'), findsNothing);
    expect(find.widgetWithText(TextField, 'thermal'), findsNothing);
    expect(find.widgetWithText(TextField, 'Printer-only footer'), findsOneWidget);
    final save = find.text(_l10n.settingsSavePrinters);
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    final put = api.calls.lastWhere((c) => c.startsWith('PUT /api/settings/printers'));
    expect(put.contains('printerName'), isFalse);
    expect(put.contains('printerType'), isFalse);
    expect(put.contains('printerAddress'), isFalse);
    expect(put.contains('invoiceFooter'), isTrue);
  });
}
