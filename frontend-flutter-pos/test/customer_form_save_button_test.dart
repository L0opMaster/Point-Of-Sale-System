// The customer form's AppBar "Save" (New Customer and Edit Customer share the
// screen) is white and bold on the main-color bar — it used to be black — and
// the spinner shown while saving is white too (its default color is the main
// color, which would be invisible on the bar).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/features/pos/models/customer_models.dart';
import 'package:frontend_flutter_pos/features/pos/screens/customer_management_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/customer_service.dart';

import 'test_l10n_helper.dart';

/// Save never finishes, so the "saving" state stays on screen.
class _HangingCustomerService extends CustomerService {
  @override
  Future<List<Customer>> listCustomers({String query = ''}) async => const [];

  @override
  Future<Customer?> getCustomer(int id) async => null;

  @override
  Future<Customer> createCustomer(CreateCustomerRequest request) =>
      Completer<Customer>().future;

  @override
  Future<Customer> updateCustomer(int id, CreateCustomerRequest request) =>
      Completer<Customer>().future;

  @override
  Future<void> deleteCustomer(int id) => throw UnimplementedError();

  @override
  Future<CreditLedgerResponse> getCreditLedger(int customerId) =>
      throw UnimplementedError();
}

Future<void> _open(WidgetTester tester, {Customer? customer}) async {
  tester.view.physicalSize = const Size(1200, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(ProviderScope(
    overrides: [
      customerServiceProvider.overrideWithValue(_HangingCustomerService()),
    ],
    child: MaterialApp(
      theme: PosTheme.lightTheme,
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: CustomerFormScreen(customer: customer),
    ),
  ));
  await tester.pumpAndSettle();
}

/// The AppBar's Save label (the form's big bottom button says "Create
/// Customer"/"Save Changes", so "Save" is unique to the bar).
Text _saveLabel(WidgetTester tester) => tester.widget<Text>(find.descendant(
      of: find.byType(AppBar),
      matching: find.text('Save'),
    ));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => PosTheme.applyMainColor(const Color(0xFF009688)));

  testWidgets('New Customer: the AppBar Save is white and bold',
      (tester) async {
    await _open(tester);

    final style = _saveLabel(tester).style!;
    expect(style.color, Colors.white);
    expect(style.fontWeight, FontWeight.bold);
  });

  testWidgets('Edit Customer: the AppBar Save is white and bold too',
      (tester) async {
    await _open(
      tester,
      customer: Customer.fromJson({
        'id': 1,
        'nameEn': 'Sothy',
        'displayName': 'Sothy',
      }),
    );

    final style = _saveLabel(tester).style!;
    expect(style.color, Colors.white);
    expect(style.fontWeight, FontWeight.bold);
  });

  testWidgets('it stays white on a different main color', (tester) async {
    PosTheme.applyMainColor(const Color(0xFF007BFF));
    await _open(tester);

    expect(_saveLabel(tester).style!.color, Colors.white);
  });

  testWidgets(
      'while saving, the bar shows a white spinner (not one in the main color '
      'that would vanish on the bar)', (tester) async {
    await _open(tester);

    await tester.enterText(find.byType(TextFormField).first, 'New person');
    await tester.tap(find.descendant(
      of: find.byType(AppBar),
      matching: find.byType(TextButton),
    ));
    await tester.pump();

    final spinner = tester.widget<CircularProgressIndicator>(find.descendant(
      of: find.byType(AppBar),
      matching: find.byType(CircularProgressIndicator),
    ));
    expect(spinner.color, Colors.white);
    expect(find.descendant(of: find.byType(AppBar), matching: find.text('Save')),
        findsNothing);
  });
}
