import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';

import 'l10n_extensions.dart';

/// Most decimals a user may type for a quantity. Mirrors the backend's `QuantityMath.ENTRY_SCALE`.
const int kQuantityEntryDecimals = 3;

/// Most integer digits accepted for a typed quantity. Mirrors `QuantityMath.DOCUMENT_INTEGER_DIGITS`.
const int kQuantityEntryIntegerDigits = 19;

/// Why a typed quantity is not acceptable. The rules are the backend's (`QuantityMath.requireEntryQuantity`,
/// `requireUnitQuantity`, `requireStockMovementQuantity`), so a value this accepts is not rejected by the server for its
/// shape. (The server still owns the business limits: stock on hand, a maximum per document, and so on.)
enum QuantityIssue { empty, invalid, tooManyDecimals, wholeOnly, notPositive, tooLarge }

/// Judges the text a user typed for a quantity. Returns null when it is acceptable.
///
/// * [allowsFraction] false: only whole numbers (`2`, `2.0` and `2.000` are fine, `2.5` is not), as the server's
///   `requireUnitQuantity` does for a unit with `allowsFraction = false`.
/// * [signed] true: a leading `-` is allowed (stock adjustments and counts). Otherwise a minus sign is invalid.
/// * [requirePositive]: zero (and, when [signed], any negative) is rejected.
/// * [required] false: an empty field is acceptable (optional quantity).
///
/// Trailing zeros beyond the third decimal are ignored, exactly like the server (`1.2500` is `1.25`).
QuantityIssue? checkQuantityText(
  String? text, {
  bool allowsFraction = true,
  bool signed = false,
  bool requirePositive = false,
  bool required = true,
}) {
  final raw = (text ?? '').trim();
  if (raw.isEmpty) return required ? QuantityIssue.empty : null;
  final match = RegExp(signed ? r'^-?(\d*)(?:\.(\d*))?$' : r'^(\d*)(?:\.(\d*))?$').firstMatch(raw);
  if (match == null) return QuantityIssue.invalid;
  final integerPart = match.group(1)!;
  final rawFraction = match.group(2) ?? '';
  if (integerPart.isEmpty && rawFraction.isEmpty) return QuantityIssue.invalid; // "", "-", "." carry no digits
  final fraction = rawFraction.replaceFirst(RegExp(r'0+$'), '');
  if (integerPart.replaceFirst(RegExp(r'^0+(?=\d)'), '').length > kQuantityEntryIntegerDigits) {
    return QuantityIssue.tooLarge;
  }
  if (fraction.length > kQuantityEntryDecimals) return QuantityIssue.tooManyDecimals;
  if (!allowsFraction && fraction.isNotEmpty) return QuantityIssue.wholeOnly;
  if (requirePositive) {
    final isZero = RegExp(r'^-?0*$').hasMatch(integerPart) && fraction.isEmpty;
    if (isZero || raw.startsWith('-')) return QuantityIssue.notPositive;
  }
  return null;
}

/// Stops the user typing more than [kQuantityEntryDecimals] decimals, or any decimals at all when [allowsFraction] is
/// false. An edit that would break the rule is refused (the field keeps its previous text), so nothing wrong can be typed
/// or pasted. It does not judge emptiness, zero or size: that is [checkQuantityText]'s job on submit.
List<TextInputFormatter> quantityInputFormatters({
  bool allowsFraction = true,
  bool signed = false,
}) {
  final pattern = allowsFraction
      ? RegExp('^${signed ? '-?' : ''}\\d*(\\.\\d{0,$kQuantityEntryDecimals})?\$')
      : RegExp('^${signed ? '-?' : ''}\\d*\$');
  return [_PatternFormatter(pattern)];
}

class _PatternFormatter extends TextInputFormatter {
  _PatternFormatter(this.pattern);

  final RegExp pattern;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      pattern.hasMatch(newValue.text) ? newValue : oldValue;
}

/// The localized message for [issue].
String quantityIssueMessage(BuildContext context, QuantityIssue issue) {
  final l10n = context.l10n;
  switch (issue) {
    case QuantityIssue.empty:
      return l10n.commonRequired;
    case QuantityIssue.invalid:
      return l10n.quantityErrorInvalid;
    case QuantityIssue.tooManyDecimals:
      return l10n.quantityErrorTooManyDecimals;
    case QuantityIssue.wholeOnly:
      return l10n.quantityErrorWholeOnly;
    case QuantityIssue.notPositive:
      return l10n.quantityErrorNotPositive;
    case QuantityIssue.tooLarge:
      return l10n.quantityErrorTooLarge;
  }
}

/// A `FormField` validator for a typed quantity, with a localized message. Same arguments as [checkQuantityText].
String? validateQuantityField(
  BuildContext context,
  String? text, {
  bool allowsFraction = true,
  bool signed = false,
  bool requirePositive = false,
  bool required = true,
}) {
  final issue = checkQuantityText(
    text,
    allowsFraction: allowsFraction,
    signed: signed,
    requirePositive: requirePositive,
    required: required,
  );
  return issue == null ? null : quantityIssueMessage(context, issue);
}
