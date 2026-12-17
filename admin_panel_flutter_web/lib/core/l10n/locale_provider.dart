import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _adminLocalePrefKey = 'admin_locale_code';

/// Active locale for `admin_panel_flutter_web` (`en` or `km`), persisted in localStorage.
class AdminLocaleNotifier extends StateNotifier<Locale> {
  AdminLocaleNotifier() : super(const Locale('en')) {
    _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final code = prefs.getString(_adminLocalePrefKey);
      if (code == 'km' || code == 'en') {
        state = Locale(code!);
      }
    } catch (_) {}
  }

  Future<void> setLocale(final Locale next) async {
    state = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_adminLocalePrefKey, next.languageCode);
    } catch (_) {}
  }
}

final StateNotifierProvider<AdminLocaleNotifier, Locale> adminLocaleProvider =
    StateNotifierProvider<AdminLocaleNotifier, Locale>((ref) => AdminLocaleNotifier());
