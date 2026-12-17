/// The one way a quantity is shown to people: up to [maxDecimals] decimals (3 by default, the most a user may enter),
/// trailing zeros dropped, so 1 -> "1", 1.25 -> "1.25", 0.375 -> "0.375".
///
/// DISPLAY ONLY. It returns text; it never changes, rounds or re-serializes the number it is given, so stored and sent
/// values are untouched. Floating-point noise is hidden (0.1 + 0.2 shows "0.3"); a value that rounds to zero shows "0"
/// (never "-0"); very large values are written in full (no exponent); NaN and infinity show "-".
String formatQuantity(num value, {int maxDecimals = 3}) {
  final v = value.toDouble();
  if (v.isNaN || v.isInfinite) return '-';
  var text = v.abs() >= 1e21 ? v.toStringAsFixed(0) : v.toStringAsFixed(maxDecimals);
  if (text.contains('.')) {
    text = text.replaceFirst(RegExp(r'0+$'), '');
    if (text.endsWith('.')) text = text.substring(0, text.length - 1);
  }
  if (text == '-0') return '0';
  return text;
}
