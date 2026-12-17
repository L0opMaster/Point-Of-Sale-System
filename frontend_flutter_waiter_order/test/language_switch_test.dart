import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_waiter_order/core/providers/language_provider.dart';
import 'package:frontend_flutter_waiter_order/main.dart';

void main() {
  testWidgets('Switching to Khmer updates the UI, and it persists across restarts',
      (tester) async {
    SharedPreferences.setMockInitialValues({});

    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const WaiterOrderApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // Default locale is English.
    expect(find.text('Waiter Login'), findsOneWidget);
    expect(find.text('ចូលប្រើគណនីអ្នកបម្រើ'), findsNothing);

    // Flip the language, same as tapping the AppBar's language switch.
    await container.read(appLanguageProvider.notifier).setLanguage(AppLanguage.km);
    await tester.pump();

    expect(find.text('ចូលប្រើគណនីអ្នកបម្រើ'), findsOneWidget);
    expect(find.text('Waiter Login'), findsNothing);

    // Persisted — a fresh provider container (simulating an app restart)
    // picks the saved preference back up without re-selecting it.
    final restarted = ProviderContainer();
    addTearDown(restarted.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: restarted,
        child: const WaiterOrderApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('ចូលប្រើគណនីអ្នកបម្រើ'), findsOneWidget);
  });
}
