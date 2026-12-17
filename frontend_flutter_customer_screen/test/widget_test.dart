import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_customer_screen/main.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('App boots to the connect screen (default Khmer and English)', (WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: CustomerDisplayApp()));
    await tester.pumpAndSettle();

    // Default language is Khmer.
    expect(find.text('ភ្ជាប់ទៅកាន់ម៉ាស៊ីនគិតលុយ'), findsWidgets);
  });

  testWidgets('App boots to the connect screen in English when saved', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'app_language': 'en'});
    await tester.pumpWidget(const ProviderScope(child: CustomerDisplayApp()));
    await tester.pumpAndSettle();

    expect(find.text('Connect to Register'), findsWidgets);
  });
}
