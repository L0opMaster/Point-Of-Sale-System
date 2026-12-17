import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_barcode_scanner/main.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('shows the connect-to-POS form on launch', (
    WidgetTester tester,
  ) async {
    // MyApp is a ConsumerWidget (reads mainColorProvider), so it must be
    // wrapped in a ProviderScope like real main() does.
    await tester.pumpWidget(const ProviderScope(child: MyApp()));
    // pumpAndSettle lets the async language/saved-value loads finish so
    // the connection form (not a loading spinner) is on screen.
    await tester.pumpAndSettle();

    expect(find.text('Connect this phone to the active POS'), findsOneWidget);
    expect(find.text('Connect to POS'), findsOneWidget);
  });
}
