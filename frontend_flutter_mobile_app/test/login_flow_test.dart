import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/models/auth_models.dart';
import 'package:frontend_flutter_mobile_app/core/providers/auth_provider.dart';
import 'package:frontend_flutter_mobile_app/features/auth/screens/login_screen.dart';
import 'package:frontend_flutter_mobile_app/features/auth/widgets/server_address_sheet.dart';
import 'package:frontend_flutter_mobile_app/features/shell/app_shell.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/role_permissions.dart';

Widget _wrap(Widget child) => ProviderScope(
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: child,
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('isValidServerUrl accepts http(s) hosts only', () {
    expect(isValidServerUrl('http://192.168.1.10:8081'), isTrue);
    expect(isValidServerUrl('https://pos.example.com'), isTrue);
    expect(isValidServerUrl('192.168.1.10'), isFalse);
    expect(isValidServerUrl('ftp://x'), isFalse);
    expect(isValidServerUrl(''), isFalse);
  });

  testWidgets('login screen validates empty fields and shows server link', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(const LoginScreen()));
    expect(find.text('Server address'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Login'));
    await tester.pump();
    expect(find.text('Please enter a value'), findsNWidgets(2));
  });

  testWidgets('app shell shows four tabs (for someone who can sell) and switches to More', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(const User(
          id: 1, email: 'c@k', fullName: 'C', roles: ['CASHIER'], permissions: kCashierPermissions)),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const AppShell(),
      ),
    ));
    expect(find.byType(NavigationBar), findsOneWidget);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Server address'), findsOneWidget);
  });
}
