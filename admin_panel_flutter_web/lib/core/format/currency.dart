import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../auth/session_provider.dart';

// Ported from the POS (core/config/currency_utils.dart): the same symbols and decimals, so an amount reads the same in every app.

const Map<String, String> _currencySymbols = {
  'USD': r'$',
  'KHR': '៛',
  'THB': '฿',
  'EUR': '€',
  'GBP': '£',
  'JPY': '¥',
  'CNY': '¥',
  'KRW': '₩',
  'VND': '₫',
  'LAK': '₭',
  'MMK': 'K',
  'MYR': 'RM',
  'SGD': r'S$',
  'AUD': r'A$',
  'CAD': r'C$',
};

/// Currencies with no minor unit worth displaying (the smallest riel note is 100 KHR): whole numbers.
const Set<String> _zeroDecimalCurrencies = {'KHR', 'VND', 'JPY', 'KRW'};

/// `formatAmount(12.5, 'USD')` -> `$12.50`, `formatAmount(1000, 'KHR')` -> `៛1,000`. Unknown or missing codes read as KHR, the store default.
String formatAmount(final double amount, final String? currencyCode) {
  final String? upper = currencyCode?.toUpperCase();
  final String code = (upper != null && _currencySymbols.containsKey(upper)) ? upper : 'KHR';
  return NumberFormat.currency(
    locale: 'en_US',
    symbol: _currencySymbols[code],
    decimalDigits: _zeroDecimalCurrencies.contains(code) ? 0 : 2,
  ).format(amount);
}

/// The store's currency (`GET /api/settings/general`), KHR until known or when it cannot be read.
final FutureProvider<String> currencyCodeProvider = FutureProvider<String>((ref) async {
  if (ref.watch(currentUserProvider.select((u) => u?.id)) == null) return 'KHR';
  try {
    final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>('/api/settings/general');
    return (response.data?['currency'] as String?) ?? 'KHR';
  } catch (_) {
    return 'KHR';
  }
});
