import 'dart:async';

import 'package:frontend_flutter_pos/core/providers/language_provider.dart';

/// Runs before every test file. The app starts in Khmer, but most widget tests
/// look for English text, so the suite starts in English; the tests of the
/// default itself (app_language_default_test.dart) switch it back to Khmer.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  AppLanguageNotifier.defaultLanguage = AppLanguage.en;
  await testMain();
}
