import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppLanguage { en, km }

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

// ══ OFFLINE (this whole file) ═════════════════════════════════════════
// Not part of the app's online/offline data switching (there is no backend
// "language" endpoint) — this is simply a device-local UI preference stored
// in SharedPreferences under `_languagePreferenceKey`, unrelated to
// AppConfig's ONLINE/OFFLINE service switches.
class AppLanguageNotifier extends StateNotifier<AppLanguage> {
  /// The language used until one has been chosen — Khmer. Only tests change
  /// it (test/flutter_test_config.dart keeps the suite in English, which most
  /// widget tests assert on).
  @visibleForTesting
  static AppLanguage defaultLanguage = AppLanguage.km;

  AppLanguageNotifier() : super(defaultLanguage) {
    _loadPreference();
  }

  /// Reads the saved language on app startup.
  Future<void> _loadPreference() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? saved = prefs.getString(_languagePreferenceKey);
    // A fresh install (nothing saved yet) keeps [defaultLanguage], Khmer.
    state = switch (saved) {
      'en' => AppLanguage.en,
      'km' => AppLanguage.km,
      _ => defaultLanguage,
    };
  }

  /// Persists the chosen language so it survives restarts.
  Future<void> setLanguage(final AppLanguage language) async {
    state = language;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_languagePreferenceKey, language.name);
  }
}
