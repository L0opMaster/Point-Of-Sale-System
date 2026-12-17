package com.kaknnea.pos.util;

import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.SaleLine;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * The one place tax is decided and computed. Every path that prices a sale
 * (POS create/update, held tickets, QR and waiter orders, estimates, a
 * table-bill reward) goes through here, and the Flutter apps only mirror it
 * for an on-screen preview — the backend's result is what gets charged.
 *
 * <p><b>Which mode is active</b> ({@link #resolveMode}): the shop has two
 * switches, {@code itemTaxModeEnabled} and {@code globalTaxModeEnabled} —
 * mutually exclusive (enforced when they're saved, not here), but both can
 * be off. Whichever is on decides {@link #effectiveRate} for every line:
 * <pre>
 *   NONE      -> 0, whatever the item says
 *   PER_ITEM  -> the item's own rate if its own Taxable switch is on, else 0
 *   GLOBAL    -> one flat rate (BusinessSettings.taxRate) for every line,
 *                ignoring the item's own switch/rate entirely
 * </pre>
 * That decision is made once, when a line is created ({@link
 * #stampFromProduct}), and stored on the line. Everything after that reads
 * the stored values, never the product or the shop's switches, which is what
 * keeps a completed sale's bill, receipt, reprint, report and refund frozen
 * when settings change later.
 *
 * <p><b>How tax is computed</b> ({@link #applyLineTaxes}): the invoice-level
 * discount (plus any loyalty reward) is spread across all lines by their
 * share of the subtotal, each line is taxed on what is left at its own rate,
 * and the sale's tax is the sum of the rounded line taxes:
 * <pre>
 *   taxable_i = lineTotal_i - share_i(discount)
 *   tax_i     = round2(taxable_i * rate_i)          (half-up)
 *   saleTax   = sum(tax_i)
 * </pre>
 * {@code lineTotal} is already net of the line's own discount. The Dart
 * {@code TaxCalculator} in the POS and mobile apps uses the same steps and
 * rounding.
 */
public final class TaxCalculator {
    private static final int MONEY_SCALE = 2;

    private TaxCalculator() {
    }

    /** The shop's two Tax Mode switches, resolved to exactly one of these — see the class doc. */
    public enum TaxMode {
        NONE, PER_ITEM, GLOBAL
    }

    /**
     * The mode the shop is in right now, and the flat rate to use for it —
     * read once per sale/order (not per line): {@link #resolveMode}
     * determines the mode, {@link #globalRate} the rate {@code GLOBAL} uses.
     * Everything after this point (stamping lines, pricing) works from this
     * snapshot, never re-reading settings mid-request.
     */
    public record TaxContext(TaxMode mode, double globalRate, boolean inclusive) {
        public TaxContext(TaxMode mode, double globalRate) {
            this(mode, globalRate, false);
        }

        public static TaxContext resolve(BusinessSettingsRepository repository) {
            BusinessSettings settings = repository.findFirstByOrderByIdAsc().orElse(null);
            // A missing settings row prices exactly like a fresh install's
            // column defaults: PER_ITEM, matching every sale already made
            // before this shop ever touched the setting.
            if (settings == null) {
                return new TaxContext(TaxMode.PER_ITEM, 0, false);
            }
            TaxMode mode = settings.isGlobalTaxModeEnabled() ? TaxMode.GLOBAL
                    : settings.isItemTaxModeEnabled() ? TaxMode.PER_ITEM
                    : TaxMode.NONE;
            return new TaxContext(mode, settings.getTaxRate(), settings.isTaxInclusive());
        }
    }

    /** The rate actually charged for an item under {@code context} — see the class doc for the rule per mode. */
    public static double effectiveRate(TaxContext context, boolean itemTaxEnabled, double itemRate) {
        return switch (context.mode()) {
            case NONE -> 0;
            case GLOBAL -> Math.max(context.globalRate(), 0);
            case PER_ITEM -> itemTaxEnabled ? Math.max(itemRate, 0) : 0;
        };
    }

    /**
     * Freezes the tax inputs on a NEW line: the product's own switch (kept
     * for the record even in a mode that ignores it) and the rate that
     * applies under {@code context}. Called once, when the line is created
     * from a product.
     */
    public static void stampFromProduct(SaleLine line, Product product, TaxContext context) {
        line.setTaxEnabled(product.isTaxEnabled());
        line.setTaxRate(effectiveRate(context, product.isTaxEnabled(), product.getTaxRate()));
    }

    /** What one line was taxed on, and the tax on it. */
    public record LineTax(BigDecimal taxable, BigDecimal tax) {
    }

    /**
     * Computes each line's {@code taxable}/{@code tax} from the line's
     * already-frozen {@code taxRate}, without touching the lines — used to
     * preview a price (e.g. a table bill with a reward not yet redeemed).
     * {@link #applyLineTaxes} is this plus storing the result.
     *
     * @param discount invoice-level discount plus any redeemed reward,
     *                 across the whole sale; clamped to [0, subtotal].
     */
    public static List<LineTax> computeLineTaxes(List<SaleLine> lines, BigDecimal discount) {
        return computeLineTaxes(lines, discount, false);
    }

    /**
     * Computes each line's {@code taxable}/{@code tax} in either tax-exclusive ({@code inclusive=false})
     * or VAT-inclusive ({@code inclusive=true}: {@code tax = gross * rate / (1 + rate)}, {@code taxable = gross - tax}) mode (M-08).
     */
    public static List<LineTax> computeLineTaxes(List<SaleLine> lines, BigDecimal discount, boolean inclusive) {
        BigDecimal subtotal = BigDecimal.ZERO;
        for (SaleLine line : lines) {
            subtotal = subtotal.add(money(line.getLineTotal()));
        }
        BigDecimal spread = discount == null ? BigDecimal.ZERO : discount.max(BigDecimal.ZERO).min(subtotal);
        spread = money(spread);

        // Cumulative rounding: each line's share is the difference between the
        // rounded running totals, so the shares add up to exactly `spread`
        // (no cent lost or invented) whatever the line count.
        BigDecimal runningSubtotal = BigDecimal.ZERO;
        BigDecimal allocatedSoFar = BigDecimal.ZERO;
        List<LineTax> results = new ArrayList<>(lines.size());
        for (SaleLine line : lines) {
            BigDecimal lineTotal = money(line.getLineTotal());
            BigDecimal share = BigDecimal.ZERO;
            if (subtotal.signum() > 0 && spread.signum() > 0) {
                runningSubtotal = runningSubtotal.add(lineTotal);
                BigDecimal allocatedThrough = spread.multiply(runningSubtotal)
                        .divide(subtotal, MONEY_SCALE, RoundingMode.HALF_UP);
                share = allocatedThrough.subtract(allocatedSoFar);
                allocatedSoFar = allocatedThrough;
            }
            BigDecimal base = lineTotal.subtract(share).max(BigDecimal.ZERO);
            BigDecimal rate = BigDecimal.valueOf(Math.max(line.getTaxRate(), 0));
            if (inclusive && rate.signum() > 0) {
                BigDecimal divisor = BigDecimal.ONE.add(rate);
                BigDecimal tax = base.multiply(rate).divide(divisor, MONEY_SCALE, RoundingMode.HALF_UP);
                BigDecimal taxable = base.subtract(tax).max(BigDecimal.ZERO);
                results.add(new LineTax(taxable, tax));
            } else {
                BigDecimal tax = base.multiply(rate).setScale(MONEY_SCALE, RoundingMode.HALF_UP);
                results.add(new LineTax(base, tax));
            }
        }
        return results;
    }

    /**
     * {@link #computeLineTaxes}, stored: sets every line's {@code
     * taxableAmount}/{@code taxAmount} and returns the sale's total tax (their
     * sum).
     */
    public static BigDecimal applyLineTaxes(List<SaleLine> lines, BigDecimal discount) {
        return applyLineTaxes(lines, discount, false);
    }

    public static BigDecimal applyLineTaxes(List<SaleLine> lines, BigDecimal discount, boolean inclusive) {
        List<LineTax> results = computeLineTaxes(lines, discount, inclusive);
        BigDecimal totalTax = BigDecimal.ZERO;
        for (int i = 0; i < lines.size(); i++) {
            lines.get(i).setTaxableAmount(results.get(i).taxable());
            lines.get(i).setTaxAmount(results.get(i).tax());
            totalTax = totalTax.add(results.get(i).tax());
        }
        return totalTax;
    }

    /** Sum of the lines' stored tax amounts — what a sale's {@code taxAmount} is. */
    public static BigDecimal totalTax(List<SaleLine> lines) {
        BigDecimal total = BigDecimal.ZERO;
        for (SaleLine line : lines) {
            total = total.add(nullToZero(line.getTaxAmount()));
        }
        return total;
    }

    /**
     * What a line cost the customer in total — its frozen taxable amount plus
     * its frozen tax. A refund of that line, in whole or in part, is paid
     * back from this and nothing else, so it can never depend on today's
     * product or global tax settings.
     */
    public static BigDecimal lineGross(SaleLine line) {
        return nullToZero(line.getTaxableAmount()).add(nullToZero(line.getTaxAmount()));
    }

    /**
     * Blended effective rate for display only — {@code Sale.taxRate} can't
     * mean "the one rate applied" once lines carry their own; this derives
     * the equivalent single rate from the computed tax.
     */
    public static double blendedTaxRate(BigDecimal taxable, BigDecimal taxAmount) {
        if (taxable.compareTo(BigDecimal.ZERO) <= 0) {
            return 0;
        }
        return taxAmount.divide(taxable, 10, RoundingMode.HALF_UP).doubleValue();
    }

    /** One row of a receipt's tax summary: everything taxed at a single rate. */
    public record RateBucket(double rate, BigDecimal taxable, BigDecimal tax) {
    }

    /**
     * The taxed lines grouped by their frozen rate, lowest rate first —
     * untaxed lines (rate 0) are left out. Empty when nothing was taxed.
     */
    public static List<RateBucket> breakdownByRate(List<SaleLine> lines) {
        Map<Double, BigDecimal[]> byRate = new LinkedHashMap<>();
        for (SaleLine line : lines) {
            if (line.getTaxRate() <= 0) {
                continue;
            }
            BigDecimal[] sums = byRate.computeIfAbsent(line.getTaxRate(),
                    rate -> new BigDecimal[] {BigDecimal.ZERO, BigDecimal.ZERO});
            sums[0] = sums[0].add(nullToZero(line.getTaxableAmount()));
            sums[1] = sums[1].add(nullToZero(line.getTaxAmount()));
        }
        List<RateBucket> buckets = new ArrayList<>();
        byRate.entrySet().stream()
                .sorted(Map.Entry.comparingByKey())
                .forEach(entry -> buckets.add(new RateBucket(entry.getKey(), entry.getValue()[0], entry.getValue()[1])));
        return buckets;
    }

    private static BigDecimal money(BigDecimal value) {
        return nullToZero(value).setScale(MONEY_SCALE, RoundingMode.HALF_UP);
    }

    private static BigDecimal nullToZero(BigDecimal value) {
        return value == null ? BigDecimal.ZERO : value;
    }
}
