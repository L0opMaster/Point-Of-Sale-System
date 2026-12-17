import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_service.dart';

const _cachedCurrencyCodeKey = 'cached_currency_code';

/// Ported from `frontend-flutter-pos/lib/core/providers/currency_provider.dart`
/// (this app's own copy — no shared package exists across the fleet, see
/// `WaiterTheme`'s doc comment). Only `currencyCodeProvider` is ported —
/// this app never takes a cash payment itself, so `tenderCurrenciesProvider`/
/// `TenderCurrency` (change-calculation currencies) don't apply here.
///
/// Fetches the store's currency code from the backend settings
/// (e.g., "KHR", "USD") once and caches it for the lifetime of the app.
/// Falls back to the last-known-good SharedPreferences value on a failed
/// request instead of silently hardcoding 'KHR'.
final currencyCodeProvider = FutureProvider<String>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final cached = prefs.getString(_cachedCurrencyCodeKey);
  final api = ref.read(apiServiceProvider);
  try {
    final data = await api.get<Map<String, dynamic>>('/api/settings/general');
    final code = (data['currency'] as String?) ?? cached ?? 'KHR';
    await prefs.setString(_cachedCurrencyCodeKey, code);
    return code;
  } catch (_) {
    return cached ?? 'KHR';
  }
});
