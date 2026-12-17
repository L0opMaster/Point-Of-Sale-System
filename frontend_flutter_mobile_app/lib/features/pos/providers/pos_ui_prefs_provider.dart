// Device-local POS UI preferences.
//
// These are per-terminal display choices, not business settings, so they live
// in SharedPreferences directly rather than going through SettingsService's
// backend-synced POS settings (see settings_service.dart's posSettingsProvider):
// a cashier who changes one and restarts the app should not have to redo it,
// it needs no server round-trip, and it is never shared across terminals.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _showTableSessionNewOrderKey = 'pos_show_table_session_new_order';

/// Whether the Held Tickets dialog's table-session card offers its "+" /
/// "New order for this table" button (see `DiningSessionTicketCard`).
///
/// Defaults to **false**: most shops bill a table as one combined session
/// and never want a second order started from the dialog, so the button
/// stays hidden until a shop that does want it switches it on in
/// Settings → POS Settings.
final showTableSessionNewOrderProvider =
    StateNotifierProvider<ShowTableSessionNewOrderNotifier, bool>(
      (ref) => ShowTableSessionNewOrderNotifier(),
    );

class ShowTableSessionNewOrderNotifier extends StateNotifier<bool> {
  ShowTableSessionNewOrderNotifier() : super(false) {
    _loadPreference();
  }

  /// Reads the saved value on app startup, leaving the default (false) when
  /// nothing has been saved yet. Guards on [mounted] after the `await` — the
  /// container can be disposed while the `SharedPreferences.getInstance()`
  /// round trip is still in flight, and setting [state] on a disposed
  /// [StateNotifier] throws.
  Future<void> _loadPreference() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final saved = prefs.getBool(_showTableSessionNewOrderKey);
    if (saved != null) state = saved;
  }

  /// Sets and persists the preference.
  ///
  /// Called straight from the Settings → POS Settings toggle, which therefore
  /// saves immediately rather than through that screen's backend "Save" action
  /// (this value never reaches the server — see this file's header).
  Future<void> set(bool value) async {
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_showTableSessionNewOrderKey, value);
  }
}

const _showLanguageSwitcherKey = 'pos_show_language_switcher';

/// Whether the POS screen's app bar shows the language button.
///
/// Defaults to **false**: a shop normally runs in one language, so the button
/// stays hidden until Settings → POS Settings turns it on. The language itself
/// can still be changed from Settings regardless of this switch.
final showLanguageSwitcherProvider =
    StateNotifierProvider<ShowLanguageSwitcherNotifier, bool>(
      (ref) => ShowLanguageSwitcherNotifier(),
    );

class ShowLanguageSwitcherNotifier extends StateNotifier<bool> {
  ShowLanguageSwitcherNotifier() : super(false) {
    _loadPreference();
  }

  Future<void> _loadPreference() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final saved = prefs.getBool(_showLanguageSwitcherKey);
    if (saved != null) state = saved;
  }

  /// Sets and persists the preference immediately (device-local, never sent
  /// to the server — see this file's header).
  Future<void> set(bool value) async {
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_showLanguageSwitcherKey, value);
  }
}
