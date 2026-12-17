import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_displayscreen_kitchen/main.dart';

void main() {
  testWidgets('Shows the login screen when signed out', (tester) async {
    // Without this, SharedPreferences.getInstance() (called by
    // authProvider's session-restore check and by mainColorProvider) never
    // resolves in the test environment, and the app stays on its loading
    // spinner forever.
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(
      const ProviderScope(child: KitchenDisplayApp()),
    );
    // authProvider starts in AsyncValue.loading(), so the app shows a
    // spinner (an indeterminate CircularProgressIndicator, which animates
    // forever and would make pumpAndSettle time out) until the async
    // "restore session from disk" check resolves — pump past that instead.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Kitchen Display'), findsOneWidget);
    expect(find.text('Username or Email'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
  });
}
