/// Ported from `frontend-flutter-pos/lib/core/utils/tax_calculator.dart` —
/// COPY EXACTLY (byte-identical logic, no platform dependency).
///
/// Preview of the backend's tax rules (`TaxCalculator.java`) — the one place
/// the POS turns "lines + a discount" into tax, so the cart, held tickets,
/// bills and the customer display can't drift apart from each other or from
/// what the backend later charges. The backend still prices the sale; this
/// only has to show the same number beforehand.
///
/// Which rate a product is taxed at is NOT decided here: that depends on the
/// Global Tax switch and the product's own switch, which the backend folds
/// into `Product.effectiveTaxRate` before it reaches the app. The caller
/// passes that as [TaxLine.rate].
///
/// The steps, per line (all in integer minor units so no float drift):
/// ```
/// taxable_i = net_i - share_i(discount)         discount = cart discount + reward
/// tax_i     = round(taxable_i * rate_i)         half-up
/// saleTax   = sum(tax_i)
/// ```
/// `net_i` is the line total after its own per-item discount. The discount
/// (cart-level discount and any redeemed loyalty reward together) is spread
/// across ALL lines — untaxed ones too — by each line's share of the
/// subtotal, with the shares rounded cumulatively so they add up to exactly
/// the discount.
library;

/// One line to be taxed.
class TaxLine {
  const TaxLine({required this.netMinor, required this.rate});

  /// The line's total in minor units, already net of its own per-item discount.
  final int netMinor;

  /// Effective tax rate as a fraction (0.08 = 8%); 0 for an untaxed line.
  final double rate;
}

/// What one line was taxed on, and the tax on it — in minor units.
class TaxLineResult {
  const TaxLineResult({required this.taxableMinor, required this.taxMinor});

  final int taxableMinor;
  final int taxMinor;
}

class TaxResult {
  const TaxResult(this.lines);

  final List<TaxLineResult> lines;

  /// The sale's tax: the sum of the (already rounded) line taxes.
  int get taxMinor => lines.fold(0, (sum, l) => sum + l.taxMinor);
}

class TaxCalculator {
  const TaxCalculator._();

  /// Taxes [lines] after taking [discountMinor] off them. The discount is
  /// clamped to `[0, subtotal]`, so it can never produce negative tax.
  /// When [inclusive] is true, line prices already include VAT:
  /// `tax = round(base * rate / (1 + rate))` (matching backend `TaxCalculator.java`).
  static TaxResult compute(
    List<TaxLine> lines, {
    int discountMinor = 0,
    bool inclusive = false,
  }) {
    final subtotal = lines.fold<int>(0, (sum, l) => sum + l.netMinor);
    final spread = discountMinor.clamp(0, subtotal);

    var running = 0;
    var allocated = 0;
    final results = <TaxLineResult>[];
    for (final line in lines) {
      var share = 0;
      if (subtotal > 0 && spread > 0) {
        running += line.netMinor;
        final through = _roundedRatio(spread, running, subtotal);
        share = through - allocated;
        allocated = through;
      }
      final base = (line.netMinor - share).clamp(0, line.netMinor);
      if (inclusive && line.rate > 0) {
        final tax = ((base * line.rate) / (1.0 + line.rate) + 1e-9).round();
        final taxable = (base - tax).clamp(0, base);
        results.add(TaxLineResult(taxableMinor: taxable, taxMinor: tax));
      } else {
        // The epsilon makes an exact half (0.5 shown as 0.4999999999999999 by the
        // double product) round up like the backend's HALF_UP does.
        final tax = (base * line.rate + 1e-9).round();
        results.add(TaxLineResult(taxableMinor: base, taxMinor: tax));
      }
    }
    return TaxResult(results);
  }

  /// `round(a * b / c)` half-up, exact (BigInt: a*b overflows int64 for large
  /// riel amounts).
  static int _roundedRatio(int a, int b, int c) {
    final numerator = BigInt.from(a) * BigInt.from(b) * BigInt.two + BigInt.from(c);
    return (numerator ~/ (BigInt.two * BigInt.from(c))).toInt();
  }
}
