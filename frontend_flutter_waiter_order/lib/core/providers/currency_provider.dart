import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_service.dart';
import 'auth_provider.dart';

const _cachedCurrencyCodeKey = 'cached_currency_code';
const _cachedTaxInclusiveKey = 'cached_tax_inclusive';

/// Whether menu prices already include tax (`BusinessSettings.taxInclusive`).
/// Populated whenever [currencyCodeProvider] loads `/api/settings/general` so
/// no duplicate settings request is triggered.
final taxInclusiveProvider = StateProvider<bool>((ref) => false);

/// Fetches the store's currency code from the backend settings
/// (e.g., "KHR", "USD") when authenticated and refreshes on catalog/settings
/// updates. Falls back to the last-known-good SharedPreferences value on a
/// failed request instead of silently hardcoding 'KHR'.
final currencyCodeProvider = FutureProvider<String>((ref) async {
  final isAuth = ref.watch(isAuthenticatedProvider);
  final prefs = await SharedPreferences.getInstance();
  final cached = prefs.getString(_cachedCurrencyCodeKey);
  final cachedInclusive = prefs.getBool(_cachedTaxInclusiveKey);
  if (cachedInclusive != null) {
    ref.read(taxInclusiveProvider.notifier).state = cachedInclusive;
  }
  if (!isAuth) {
    return cached ?? 'KHR';
  }
  final api = ref.read(apiServiceProvider);
  try {
    final data = await api.get<Map<String, dynamic>>('/api/settings/general');
    final code = (data['currency'] as String?) ?? cached ?? 'KHR';
    await prefs.setString(_cachedCurrencyCodeKey, code);
    if (data['taxInclusive'] is bool) {
      final inclusive = data['taxInclusive'] as bool;
      await prefs.setBool(_cachedTaxInclusiveKey, inclusive);
      ref.read(taxInclusiveProvider.notifier).state = inclusive;
    }
    return code;
  } catch (_) {
    return cached ?? 'KHR';
  }
});
