import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';

/// Which of `nameEn`/`nameKm` to show for backend-provided names, and which
/// locale drives the UI chrome (buttons/labels/errors). Follows the same
/// shape as `frontend_flutter_mobile`'s `language_provider.dart`.
enum AppLanguage { en, km }

extension AppLanguageX on AppLanguage {
  bool get isKhmer => this == AppLanguage.km;

  Locale toLocale() => Locale(name);
}

final appLanguageProvider =
    StateNotifierProvider<AppLanguageNotifier, AppLanguage>(
      (final Ref ref) => AppLanguageNotifier(),
    );

class AppLanguageNotifier extends StateNotifier<AppLanguage> {
  AppLanguageNotifier() : super(AppLanguage.en) {
    _loadPreference();
  }

  Future<void> _loadPreference() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(AppConfig.languageKey);
    state = saved == AppLanguage.km.name ? AppLanguage.km : AppLanguage.en;
  }

  Future<void> setLanguage(final AppLanguage language) async {
    state = language;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConfig.languageKey, language.name);
  }

  void toggle() => setLanguage(state.isKhmer ? AppLanguage.en : AppLanguage.km);
}
