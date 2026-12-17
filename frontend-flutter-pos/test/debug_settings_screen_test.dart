import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend_flutter_pos/core/config/app_config.dart';
import 'package:frontend_flutter_pos/features/pos/screens/debug_settings_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/pos_screen.dart';

import 'test_l10n_helper.dart';

void main() {
  setUp(() {
    // ensure flags have known defaults
    AppConfig.useApiCartService = false;
    AppConfig.enableHeldTicketSync = false;
  });

  testWidgets('DebugSettingsScreen shows switches and updates flags',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: DebugSettingsScreen(),
    ));

    expect(find.text('Use API cart service'), findsOneWidget);
    expect(find.text('Enable held-ticket sync'), findsOneWidget);

    // toggle both switches
    await tester.tap(find.byType(SwitchListTile).at(0));
    await tester.tap(find.byType(SwitchListTile).at(1));
    await tester.pumpAndSettle();
    // press apply
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(AppConfig.useApiCartService, isTrue);
    expect(AppConfig.enableHeldTicketSync, isTrue);
    expect(find.text('Settings updated'), findsOneWidget);
  });

  // The app bar's settings IconButton is currently commented out in
  // pos_screen.dart (see the `// IconButton(...)` block there) — this
  // screen has no `kDebugMode`-gated entry point left anywhere in the app
  // (no app bar icon, no drawer item), so it's presently unreachable from
  // the running app. That's a product decision to confirm (deliberately
  // hidden vs. an accidental loose end when that button was disabled),
  // not something to silently re-wire here — flagging it instead of
  // asserting against a UI entry point that no longer exists.
  testWidgets('DebugSettingsScreen has no reachable entry point in PosScreen',
      (tester) async {
    await tester.pumpWidget(const ProviderScope(
      child: MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: PosScreen(),
      ),
    ));
    // Not pumpAndSettle(): PosScreen wires up several real,
    // never-mocked-here API-backed providers (products, categories,
    // settings) whose requests hang/retry in this sandbox rather than
    // ever truly resolving, so pumpAndSettle's bounded retry budget times
    // out before things go idle. A few bounded pumps are enough to let the
    // widget tree finish building without waiting on that network traffic.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byIcon(Icons.settings), findsNothing);
  });
}
