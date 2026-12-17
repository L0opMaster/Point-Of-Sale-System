// Runs the real app on a real device or emulator with a canned backend (no
// server needed): sign in, add a product, open the cart and payment, open the
// printer settings. Run with:
//   flutter test integration_test/app_flow_test.dart -d <device id>
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/config/app_config.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/payment_page.dart';
import 'package:frontend_flutter_mobile_app/features/pos/widgets/product_card.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:frontend_flutter_mobile_app/main.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/fake_backend.dart';

String _jwt() {
  String b64(Object o) =>
      base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return '${b64({'alg': 'none'})}.${b64({'exp': 4102444800})}.x';
}

/// Lets the app run for [seconds] without waiting for it to go idle (it keeps
/// reconnecting a websocket, so it never fully settles).
Future<void> _wait(WidgetTester tester, [double seconds = 1.5]) async {
  final end = DateTime.now().add(
    Duration(milliseconds: (seconds * 1000).round()),
  );
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('sign in, add to cart, payment, printer settings', (
    tester,
  ) async {
    final l10n = lookupAppLocalizations(const Locale('km'));
    SharedPreferences.setMockInitialValues({});
    await (await SharedPreferences.getInstance()).clear();
    await AppConfig.initialize();

    FakeBackend({
      '/api/auth/login': {
        'token': _jwt(),
        'user': {
          'id': 1,
          'email': 'cashier@example.com',
          'fullName': 'Sok Dara',
          'roles': ['CASHIER'],
        },
      },
      '/api/settings/company-profile': {
        'businessName': 'KAKNNEA Demo',
        'logoUrl': '',
      },
      '/api/settings/business': {'businessName': 'KAKNNEA Demo'},
      '/api/products/pos-catalog': [
        {
          'id': 1,
          'sku': 'S1',
          'nameEn': 'Iced Coffee',
          'nameKm': 'កាហ្វេទឹកកក',
          'price': 2.5,
          'active': true,
          'sellable': true,
        },
        {
          'id': 2,
          'sku': 'S2',
          'nameEn': 'Steamed snails',
          'nameKm': 'ខ្យងចំហុយម្រេច ចានតូច',
          'price': 4.5,
          'active': true,
          'sellable': true,
        },
        {
          'id': 3,
          'sku': 'S3',
          'nameEn': 'Tea',
          'nameKm': 'តែ',
          'price': 1,
          'active': true,
          'sellable': true,
        },
      ],
      '/api/categories': [
        {'id': 1, 'nameEn': 'Drinks', 'nameKm': 'ភេសជ្ជៈ', 'active': true},
      ],
    }, fallback: <String, Object>{}).install();

    await tester.pumpWidget(const ProviderScope(child: MobilePosApp()));
    await _wait(tester, 3);

    // 1. Login screen (Khmer by default).
    expect(find.text(l10n.authLogin), findsWidgets);
    await tester.enterText(
      find.byType(TextFormField).first,
      'cashier@example.com',
    );
    await tester.enterText(find.byType(TextFormField).last, 'secret');
    await _wait(tester, 1);
    await tester.tap(find.byType(FilledButton).first);
    await _wait(tester, 4);

    // 2. Register with the products.
    expect(find.byType(ProductCard), findsWidgets);
    expect(find.text('កាហ្វេទឹកកក'), findsWidgets);
    await _wait(tester, 2);
    await tester.tap(find.byType(ProductCard).first);
    await _wait(tester, 2);

    // 3. Cart bar, cart page, payment.
    await tester.tap(find.byIcon(Icons.shopping_cart_outlined));
    await _wait(tester, 2.5);
    expect(find.text('កាហ្វេទឹកកក'), findsWidgets);
    await tester.tap(find.textContaining(l10n.cartPanelFooterCharge).last);
    await _wait(tester, 2.5);
    expect(find.byType(PaymentPage), findsOneWidget);
    await _wait(tester, 2);
    await tester.tap(find.byIcon(Icons.arrow_back).first);
    await _wait(tester, 1);
    await tester.tap(find.byIcon(Icons.arrow_back).first);
    await _wait(tester, 1);

    // 4. More tab and the printer settings.
    await tester.tap(find.byIcon(Icons.menu));
    await _wait(tester, 2.5);
    // Settings is below the fold of the More list: scroll to it first.
    await tester.ensureVisible(find.byIcon(Icons.settings_outlined));
    await _wait(tester, 1);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await _wait(tester, 1.5);
    await tester.ensureVisible(find.text(l10n.mobilePrinterTitle));
    await _wait(tester, 1);
    await tester.tap(find.text(l10n.mobilePrinterTitle));
    await _wait(tester, 3);
    expect(find.text(l10n.mobilePrinterBluetooth), findsOneWidget);
    expect(find.text(l10n.mobilePrinterWifi), findsOneWidget);
    await _wait(tester, 2);
  });
}
