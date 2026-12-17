import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Same shape as frontend-flutter-pos's language_provider.dart — kept
/// close to byte-identical (see that app's doc comment for why there's no
/// shared package: each app copies this pattern rather than importing one).
enum AppLanguage {
  en,
  km,
}

const _languagePreferenceKey = 'app_language';

final appLanguageProvider =
    StateNotifierProvider<AppLanguageNotifier, AppLanguage>(
  (final Ref ref) => AppLanguageNotifier(),
);

extension AppLanguageX on AppLanguage {
  bool get isKhmer => this == AppLanguage.km;

  /// The `Locale` this language maps to, for `MaterialApp.locale`.
  Locale toLocale() => Locale(name);
}

class AppLanguageNotifier extends StateNotifier<AppLanguage> {
  AppLanguageNotifier() : super(AppLanguage.en) {
    _loadPreference();
  }

  Future<void> _loadPreference() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? saved = prefs.getString(_languagePreferenceKey);
    if (saved == AppLanguage.km.name) {
      state = AppLanguage.km;
      return;
    }
    state = AppLanguage.en;
  }

  Future<void> setLanguage(final AppLanguage language) async {
    state = language;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_languagePreferenceKey, language.name);
  }
}
