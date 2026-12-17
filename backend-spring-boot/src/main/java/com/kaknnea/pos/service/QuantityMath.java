package com.kaknnea.pos.service;

import com.kaknnea.pos.exception.ApiException;
import java.math.BigDecimal;

/**
 * Exact-or-reject arithmetic for inventory quantities, kept apart from {@link SaleService} so it can be tested on its
 * own. Stateless; not yet used by any service.
 *
 * <p>Contract (nothing here ever rounds):
 * <ul>
 *   <li><b>Entry quantities</b> (what a user types) have at most {@value #ENTRY_SCALE} fractional digits and fit the
 *       {@code DECIMAL(22,3)} sale-unit storage ({@value #SALE_UNIT_INTEGER_DIGITS} integer digits).</li>
 *   <li><b>Stock quantities</b> (what is stored or moved in stock units) have at most {@value #STOCK_SCALE} fractional
 *       digits and fit {@code DECIMAL(22,6)} ({@value #STOCK_UNIT_INTEGER_DIGITS} integer digits).</li>
 *   <li><b>Conversion</b> multiplies and divides exactly, combining the whole chain before dividing once, and validates
 *       the FINAL stock quantity. A non-terminating or over-scale result is rejected, never approximated.</li>
 * </ul>
 * Representability is judged on the numeric value ({@code stripTrailingZeros}), never on the textual form, so {@code 1.2340}
 * and {@code 1234E-3} are accepted while {@code 1.2341} is not. Every method returns its argument unchanged when it is
 * valid; every failure is an {@link ApiException} (HTTP 400) with a message naming the quantity.
 *
 * <h3>Input-complexity bounds (checked FIRST, before any arithmetic)</h3>
 * A {@link BigDecimal} can be tiny to construct yet enormous to process: {@code 1E+1000000000} is one digit with a scale of
 * -1,000,000,000, and {@code toPlainString()}, {@code multiply} against it or a power-of-ten comparison would allocate
 * gigabytes. So every operand (quantity, factor numerator, factor denominator) is first reduced to two O(1)/cheap numbers,
 * {@link BigDecimal#precision()} and {@link BigDecimal#scale()}, and rejected unless
 * <ul>
 *   <li>{@code precision() <=} {@value #MAX_PRECISION}: the widest approved value is 22 digits ({@code DECIMAL(22,x)});
 *       factors are {@code DECIMAL(18,6)} and ratios {@code DECIMAL(18,4)} (18 digits). 40 leaves room for insignificant
 *       trailing-zero padding while keeping every later product small;</li>
 *   <li>{@code -}{@value #MAX_SCALE_MAGNITUDE}{@code <= scale() <=} {@value #MAX_SCALE_MAGNITUDE}: approved scales are 0 to 6
 *       and a 19-digit value written as {@code 1E+19} has scale -19. 40 admits padded and exponent-form values but not
 *       {@code 1E+1000000000};</li>
 *   <li>a conversion chain has at most {@value #MAX_FACTORS} factors: real chains are 1 to 3 (sale to stock, bundle
 *       component, product conversion). Together with the two bounds above, the combined numerator and denominator stay
 *       under about {@code 40 * 9} digits, so the exact division stays trivially small.</li>
 * </ul>
 * Only after an operand passes is it normalised with {@code stripTrailingZeros()} (at most 40 digit-steps) and used in
 * arithmetic. Complexity failures are reported without echoing the value, so an attacker-controlled string never reaches a
 * message or a log; messages that do show a value only do so for operands already inside these bounds.
 *
 * <p>Maximums are caller-supplied and keep their own meaning per call. {@link #MAX_SALE_LINE_QUANTITY} is the planned
 * sale-line limit, not a limit on stock adjustments, counts or conversions. The existing cart limit (10,000 per add/update
 * request of one item, {@code CartService#validateQuantity}; 100,000 merged per item, {@code CartItem#updateQuantity}) is
 * deliberately NOT defined here.
 */
public final class QuantityMath {

    /** Most fractional digits a user may enter. */
    public static final int ENTRY_SCALE = 3;
    /** Most fractional digits of a stock-unit quantity ({@code DECIMAL(22,6)}). */
    public static final int STOCK_SCALE = 6;
    /** Integer digits of {@code DECIMAL(22,3)}. */
    public static final int SALE_UNIT_INTEGER_DIGITS = 19;
    /** Integer digits of {@code DECIMAL(22,6)}. */
    public static final int STOCK_UNIT_INTEGER_DIGITS = 16;
    /** Planned maximum quantity of one sale line, in its sale unit. */
    public static final BigDecimal MAX_SALE_LINE_QUANTITY = new BigDecimal("1000000.000");

    /** Most fractional digits of a quantity stored on a document line ({@code DECIMAL(22,3)} since V161). */
    public static final int DOCUMENT_SCALE = 3;
    /** Integer digits of {@code DECIMAL(22,3)}. */
    public static final int DOCUMENT_INTEGER_DIGITS = 19;
    /** Most unscaled digits of any operand (see the class comment). */
    public static final int MAX_PRECISION = 40;
    /** Largest magnitude of any operand's scale, positive or negative (see the class comment). */
    public static final int MAX_SCALE_MAGNITUDE = 40;
    /** Most factors in one conversion chain. */
    public static final int MAX_FACTORS = 8;

    /**
     * Longest exact quotient looked at. Operands are bounded (see above), so a chain's combined numerator and denominator
     * are under about 400 digits and an exact quotient under about 1,500; anything longer cannot be a valid stock quantity.
     */
    private static final int MAX_RESULT_PRECISION = 2_000;

    private QuantityMath() {}

    /**
     * One step of a unit conversion: {@code quantity × numerator ÷ denominator}. Both must be positive.
     * For sale unit to stock unit: numerator = sale-unit factor, denominator = stock-unit factor.
     */
    public record Factor(BigDecimal numerator, BigDecimal denominator) {
        public static Factor of(BigDecimal numerator, BigDecimal denominator) {
            return new Factor(numerator, denominator);
        }

        /** A pure multiplier (for example a product-conversion ratio). */
        public static Factor multiplier(BigDecimal numerator) {
            return new Factor(numerator, BigDecimal.ONE);
        }
    }

    /**
     * Validates a user-entered quantity. Order: null, input complexity, sign, scale, storage bound, maximum.
     *
     * @param value           the entered value; null is rejected
     * @param label           how the quantity is named in the error message
     * @param requirePositive true to reject zero and negative values (sale and stock quantities); false when the field
     *                        may legitimately be zero or signed (a count of 0, an adjustment delta)
     * @param maxAbsolute     largest allowed magnitude, or null for only the {@code DECIMAL(22,3)} storage bound; it is
     *                        trusted caller configuration and must itself be within the complexity bounds
     * @return {@code value}, unchanged
     * @throws IllegalArgumentException if {@code maxAbsolute} is outside the complexity bounds (a programming error)
     */
    public static BigDecimal requireEntryQuantity(BigDecimal value, String label, boolean requirePositive,
            BigDecimal maxAbsolute) {
        if (maxAbsolute != null && !isSimple(maxAbsolute)) {
            throw new IllegalArgumentException("maxAbsolute is outside the supported numeric range");
        }
        if (value == null) {
            throw new ApiException(label + " is required");
        }
        requireSimple(value, label);
        if (requirePositive && value.signum() <= 0) {
            throw new ApiException(label + " must be greater than zero");
        }
        BigDecimal exact = value.stripTrailingZeros();
        if (exact.scale() > ENTRY_SCALE) {
            throw new ApiException(label + " can have at most " + ENTRY_SCALE + " decimal places (got "
                    + value.toPlainString() + ")");
        }
        if (integerDigits(exact) > SALE_UNIT_INTEGER_DIGITS) {
            throw new ApiException(label + " is too large (" + value.toPlainString() + ")");
        }
        if (maxAbsolute != null && value.abs().compareTo(maxAbsolute) > 0) {
            throw new ApiException(label + " cannot exceed " + maxAbsolute.toPlainString());
        }
        return value;
    }

    /**
     * Confirms {@code value} is exactly representable as a stock-unit quantity ({@code DECIMAL(22,6)}): at most
     * {@value #STOCK_SCALE} fractional digits and at most {@value #STOCK_UNIT_INTEGER_DIGITS} integer digits. Sign is
     * not judged here. Order: null, input complexity, scale, storage bound.
     *
     * @return {@code value}, unchanged
     */
    public static BigDecimal requireExactStockQuantity(BigDecimal value, String label) {
        if (value == null) {
            throw new ApiException(label + " is required");
        }
        requireSimple(value, label);
        return requireExactStock(value, label);
    }

    /**
     * Confirms {@code value} is exactly representable on a document line ({@code DECIMAL(22,3)} since V161: transfer, purchase
     * order, goods receipt, purchase return, supplier bill, purchase and production lines): at most {@value #DOCUMENT_SCALE}
     * fractional digits and {@value #DOCUMENT_INTEGER_DIGITS} integer digits. Such a column rounds silently, so a stock movement made from a
     * wider quantity would disagree with the document that caused it; the value is rejected instead, never rounded. Sign is
     * not judged here (callers already require a positive quantity). Order: null, input complexity, scale, storage bound.
     *
     * @return {@code value}, unchanged
     */
    public static BigDecimal requireDocumentQuantity(BigDecimal value, String label) {
        if (value == null) {
            throw new ApiException(label + " is required");
        }
        requireSimple(value, label);
        BigDecimal exact = value.stripTrailingZeros();
        if (exact.scale() > DOCUMENT_SCALE) {
            throw new ApiException(label + " can have at most " + DOCUMENT_SCALE + " decimal places (got "
                    + value.toPlainString() + ")");
        }
        if (integerDigits(exact) > DOCUMENT_INTEGER_DIGITS) {
            throw new ApiException(label + " is too large (" + value.toPlainString() + ")");
        }
        return value;
    }

    /**
     * The per-unit rule: a unit that does not allow fractions only takes whole numbers (3, 3.000 and 30E-1 are whole; 2.5 and
     * 0.001 are not). A unit that allows fractions is not restricted here (the 3-decimal entry limit is a separate check).
     * Complexity-bounded like its siblings; the sign is not judged.
     *
     * @return {@code value}, unchanged
     */
    public static BigDecimal requireUnitQuantity(BigDecimal value, String label, boolean allowsFraction) {
        if (value == null) {
            throw new ApiException(label + " is required");
        }
        requireSimple(value, label);
        if (!allowsFraction && value.signum() != 0 && value.stripTrailingZeros().scale() > 0) {
            throw new ApiException(label + " must be a whole number for this unit (got " + value.toPlainString() + ")");
        }
        return value;
    }

    /**
     * A user-entered quantity that will move stock: a document quantity (at most {@value #DOCUMENT_SCALE} decimals) that also
     * fits a {@code DECIMAL(22,6)} stock row (at most {@value #STOCK_UNIT_INTEGER_DIGITS} integer digits), and that respects
     * the unit's whole-number rule. Sign is not judged here.
     */
    public static BigDecimal requireStockMovementQuantity(BigDecimal value, String label, boolean allowsFraction) {
        requireDocumentQuantity(value, label);
        requireExactStock(value, label);
        return requireUnitQuantity(value, label, allowsFraction);
    }

    /**
     * Converts {@code quantity} through a chain of unit factors exactly and validates the final stock quantity.
     * The numerators and denominators of the whole chain are combined first and divided ONCE, so a chain such as ×(1/3)
     * then ×3 is judged on its true result rather than failing on an intermediate step.
     *
     * <p>Order: null quantity; chain length; complexity and positivity of EVERY operand; only then {@code stripTrailingZeros},
     * multiplication, one exact division, and validation of the final result.
     *
     * @param quantity a validated quantity (for example from {@link #requireEntryQuantity}); may be zero or negative
     * @param label    how the converted quantity is named in the error message
     * @param chain    up to {@value #MAX_FACTORS} steps; an empty chain returns the quantity after stock validation
     * @throws ApiException if the chain is too long, an operand is too complex, a factor is not positive, the division is
     *                      non-terminating, or the final result needs more than {@value #STOCK_SCALE} decimal places or
     *                      {@value #STOCK_UNIT_INTEGER_DIGITS} integer digits
     */
    public static BigDecimal convertExact(BigDecimal quantity, String label, Factor... chain) {
        if (quantity == null) {
            throw new ApiException(label + " is required");
        }
        int steps = chain == null ? 0 : chain.length;
        if (steps > MAX_FACTORS) {
            throw new ApiException(label + ": a unit conversion can have at most " + MAX_FACTORS + " steps");
        }
        // pass 1: nothing is multiplied or divided until every operand is known to be small and every factor positive
        requireSimple(quantity, label);
        for (int i = 0; i < steps; i++) {
            Factor step = chain[i];
            if (step == null || step.numerator() == null || step.denominator() == null) {
                throw new ApiException(label + ": unit conversion factors must be greater than zero");
            }
            requireSimple(step.numerator(), label + " conversion factor");
            requireSimple(step.denominator(), label + " conversion factor");
            if (step.numerator().signum() <= 0 || step.denominator().signum() <= 0) {
                throw new ApiException(label + ": unit conversion factors must be greater than zero");
            }
        }
        // pass 2: safe to normalise (at most MAX_PRECISION digit-steps each) and combine
        BigDecimal numerator = BigDecimal.ONE;
        BigDecimal denominator = BigDecimal.ONE;
        for (int i = 0; i < steps; i++) {
            numerator = numerator.multiply(chain[i].numerator().stripTrailingZeros());
            denominator = denominator.multiply(chain[i].denominator().stripTrailingZeros());
        }
        BigDecimal product = quantity.stripTrailingZeros().multiply(numerator);
        BigDecimal result;
        try {
            result = product.divide(denominator); // exact; throws when the decimal expansion does not terminate
        } catch (ArithmeticException nonTerminating) {
            throw new ApiException(label + " cannot be converted exactly (" + quantity.toPlainString()
                    + " does not divide evenly between these units)");
        }
        if (result.precision() > MAX_RESULT_PRECISION) { // cannot be a valid stock quantity; do not normalise it
            throw new ApiException(label + " cannot be stored exactly: the converted quantity has too many digits");
        }
        return requireExactStock(result, label);
    }

    /** Scale and integer-digit checks on a value whose size is already bounded. */
    private static BigDecimal requireExactStock(BigDecimal value, String label) {
        BigDecimal exact = value.stripTrailingZeros();
        if (exact.scale() > STOCK_SCALE) {
            throw new ApiException(label + " " + describe(value) + " cannot be stored exactly: stock quantities allow at most "
                    + STOCK_SCALE + " decimal places");
        }
        if (integerDigits(exact) > STOCK_UNIT_INTEGER_DIGITS) {
            throw new ApiException(label + " " + describe(value) + " is too large for a stock quantity");
        }
        return value;
    }

    /** True when {@code precision} and {@code scale} are inside the complexity bounds. Reads two cheap properties only. */
    private static boolean isSimple(BigDecimal value) {
        int scale = value.scale();
        return scale <= MAX_SCALE_MAGNITUDE && scale >= -MAX_SCALE_MAGNITUDE && value.precision() <= MAX_PRECISION;
    }

    /** Rejects an over-complex operand without echoing it. */
    private static void requireSimple(BigDecimal value, String label) {
        if (!isSimple(value)) {
            throw new ApiException(label + " is not a valid quantity (more than " + MAX_PRECISION
                    + " digits or an exponent outside +/-" + MAX_SCALE_MAGNITUDE + ")");
        }
    }

    /** The plain text of a value for a message, or a fixed phrase when it is too complex to print safely. */
    private static String describe(BigDecimal value) {
        return isSimple(value) ? value.toPlainString() : "(value out of range)";
    }

    /** Count of digits left of the decimal point of an already stripped value (negative scale counts its zeros). */
    private static int integerDigits(BigDecimal stripped) {
        return stripped.signum() == 0 ? 1 : stripped.precision() - stripped.scale();
    }
}
