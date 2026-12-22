import 'package:intl/intl.dart';

/// Formats amounts using the currency info returned by the backend's table
/// endpoint — never a hardcoded `$`. KHR (and any zero-decimal currency)
/// formats with no decimal places; everything else uses 2 decimals.
class MoneyFormatter {
  const MoneyFormatter({
    required this.currencyCode,
    required this.currencySymbol,
  });

  final String currencyCode;
  final String currencySymbol;

  static const Set<String> _zeroDecimalCurrencies = {
    'KHR',
    'JPY',
    'VND',
    'KRW',
  };

  bool get _isZeroDecimal =>
      _zeroDecimalCurrencies.contains(currencyCode.toUpperCase());

  String format(num amount) {
    final decimals = _isZeroDecimal ? 0 : 2;
    final formatter = NumberFormat.currency(
      locale: 'en_US',
      symbol: currencySymbol,
      decimalDigits: decimals,
    );
    return formatter.format(amount);
  }
}
