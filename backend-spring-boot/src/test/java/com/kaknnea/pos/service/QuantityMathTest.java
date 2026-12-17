package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.service.QuantityMath.Factor;
import java.math.BigDecimal;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.Timeout;

/** Database-free: the exact-or-reject quantity rules, no Spring context, no repositories. */
class QuantityMathTest {

    private static BigDecimal d(String v) {
        return new BigDecimal(v);
    }

    private static BigDecimal entry(String v) {
        return QuantityMath.requireEntryQuantity(d(v), "Quantity", true, null);
    }

    private static void assertRejected(Runnable call, String messagePart) {
        ApiException e = assertThrows(ApiException.class, call::run);
        assertTrue(e.getMessage().contains(messagePart), "message: " + e.getMessage());
    }

    private static void assertValue(String expected, BigDecimal actual) {
        assertEquals(0, d(expected).compareTo(actual), "expected " + expected + " but was " + actual.toPlainString());
    }

    // ── entry quantities ────────────────────────────────────────────────

    @Test
    void entryQuantitiesUpToThreeDecimalsAreAccepted_andReturnedUnchanged() {
        for (String v : new String[] {"1", "1.2", "1.23", "1.234", "0.001", "0.125", "2.500"}) {
            BigDecimal in = d(v);
            assertSame(in, QuantityMath.requireEntryQuantity(in, "Quantity", true, null), v);
        }
    }

    @Test
    void insignificantTrailingZerosAreAccepted_whenTheValueIsStillExact() {
        entry("1.2340");
        entry("1.234000000");
        entry("1234E-3");   // 1.234 written in exponent form: judged on the value, not the text
        entry("0.0010");
    }

    @Test
    void aFourthSignificantDecimalIsRejected_neverRounded() {
        assertRejected(() -> entry("1.2341"), "at most 3 decimal places");
        assertRejected(() -> entry("0.0001"), "at most 3 decimal places");
        assertRejected(() -> entry("0.0005"), "at most 3 decimal places");
        assertRejected(() -> entry("1E-4"), "at most 3 decimal places");
    }

    @Test
    void zeroAndNegativeAreRejected_whenPositivityIsRequired() {
        assertRejected(() -> entry("0"), "greater than zero");
        assertRejected(() -> entry("0.000"), "greater than zero");
        assertRejected(() -> entry("-1"), "greater than zero");
        assertRejected(() -> entry("-0.001"), "greater than zero");
    }

    @Test
    void zeroAndNegativeAreAllowed_whenPositivityIsNotRequired_butPrecisionStillApplies() {
        QuantityMath.requireEntryQuantity(d("0"), "Counted quantity", false, null);
        QuantityMath.requireEntryQuantity(d("-2.5"), "Adjustment", false, null);
        assertRejected(() -> QuantityMath.requireEntryQuantity(d("-0.0001"), "Adjustment", false, null),
                "at most 3 decimal places");
    }

    @Test
    void nullIsRejected_withTheQuantityNamed() {
        assertRejected(() -> QuantityMath.requireEntryQuantity(null, "Sale quantity", true, null), "Sale quantity is required");
        assertRejected(() -> QuantityMath.requireEntryQuantity(null, "Counted quantity", false, null), "is required");
    }

    @Test
    void valuesAboveTheSuppliedMaximumAreRejected_andTheMaximumItselfIsAccepted() {
        BigDecimal max = QuantityMath.MAX_SALE_LINE_QUANTITY;
        assertEquals("1000000.000", max.toPlainString());
        QuantityMath.requireEntryQuantity(d("1000000"), "Quantity", true, max);
        QuantityMath.requireEntryQuantity(d("1000000.000"), "Quantity", true, max);
        assertRejected(() -> QuantityMath.requireEntryQuantity(d("1000000.001"), "Quantity", true, max), "cannot exceed 1000000.000");
        assertRejected(() -> QuantityMath.requireEntryQuantity(d("2000000"), "Quantity", true, max), "cannot exceed");
        // a signed field is bounded by its magnitude
        assertRejected(() -> QuantityMath.requireEntryQuantity(d("-1000000.001"), "Adjustment", false, max), "cannot exceed");
    }

    @Test
    void excessiveIntegerDigitsAreRejected_atTheDecimal22_3StorageBound() {
        BigDecimal largest = d("9999999999999999999.999"); // 19 integer digits + 3 decimals = DECIMAL(22,3) maximum
        QuantityMath.requireEntryQuantity(largest, "Quantity", true, null);
        assertRejected(() -> QuantityMath.requireEntryQuantity(d("10000000000000000000"), "Quantity", true, null), "too large");
        assertRejected(() -> QuantityMath.requireEntryQuantity(d("1E+19"), "Quantity", true, null), "too large");
        // the storage bound applies even when a (too generous) maximum is supplied
        assertRejected(() -> QuantityMath.requireEntryQuantity(d("1E+25"), "Quantity", true, d("1E+30")), "too large");
    }

    // ── exact stock quantities (DECIMAL(22,6)) ──────────────────────────

    @Test
    void theQuantitiesFromTheKgRegression_areExactStockQuantities() {
        for (String v : new String[] {"0.003", "0.005", "0.007", "0.010"}) {
            BigDecimal in = d(v);
            assertSame(in, QuantityMath.requireExactStockQuantity(in, "Stock quantity"), v);
        }
    }

    @Test
    void sixDecimalsAreAccepted_sevenAreRejected() {
        QuantityMath.requireExactStockQuantity(d("0.000001"), "Stock quantity");
        QuantityMath.requireExactStockQuantity(d("0.1234560"), "Stock quantity"); // trailing zero is not a 7th digit
        assertRejected(() -> QuantityMath.requireExactStockQuantity(d("0.0000001"), "Stock quantity"), "at most 6 decimal places");
        assertRejected(() -> QuantityMath.requireExactStockQuantity(d("1E-7"), "Stock quantity"), "at most 6 decimal places");
        assertRejected(() -> QuantityMath.requireExactStockQuantity(d("0.1234567"), "Stock quantity"), "cannot be stored exactly");
    }

    @Test
    void theDecimal22_6Boundary_isAccepted_andOneStepBeyondIsRejected() {
        BigDecimal largest = d("9999999999999999.999999"); // 16 integer digits + 6 decimals
        QuantityMath.requireExactStockQuantity(largest, "Stock quantity");
        QuantityMath.requireExactStockQuantity(largest.negate(), "Stock quantity");
        assertRejected(() -> QuantityMath.requireExactStockQuantity(d("10000000000000000"), "Stock quantity"), "too large");
        assertRejected(() -> QuantityMath.requireExactStockQuantity(d("1E+16"), "Stock quantity"), "too large");
        assertRejected(() -> QuantityMath.requireExactStockQuantity(d("-10000000000000000"), "Stock quantity"), "too large");
    }

    @Test
    void zeroAndNullInExactStockValidation() {
        QuantityMath.requireExactStockQuantity(BigDecimal.ZERO, "Stock quantity");
        QuantityMath.requireExactStockQuantity(d("0.000000"), "Stock quantity");
        assertRejected(() -> QuantityMath.requireExactStockQuantity(null, "Stock quantity"), "is required");
    }

    // ── exact conversion ────────────────────────────────────────────────

    /** Sale unit G (factor 0.001) to stock unit KG (factor 1). */
    private static final Factor G_TO_KG = Factor.of(d("0.001"), d("1"));
    /** Sale unit KG to stock unit G. */
    private static final Factor KG_TO_G = Factor.of(d("1"), d("0.001"));

    @Test
    void seededGramsToKilograms_areExactAtSixDecimals() {
        assertValue("0.003", QuantityMath.convertExact(d("3"), "Stock quantity", G_TO_KG));
        assertValue("0.005", QuantityMath.convertExact(d("5"), "Stock quantity", G_TO_KG));
        assertValue("0.007", QuantityMath.convertExact(d("7"), "Stock quantity", G_TO_KG));
        assertValue("0.010", QuantityMath.convertExact(d("10"), "Stock quantity", G_TO_KG));
        assertValue("0.000001", QuantityMath.convertExact(d("0.001"), "Stock quantity", G_TO_KG)); // smallest increment
        assertValue("0.0025", QuantityMath.convertExact(d("2.5"), "Stock quantity", G_TO_KG));
    }

    @Test
    void exactIntegerMultiplication_isAccepted() {
        assertValue("125", QuantityMath.convertExact(d("0.125"), "Stock quantity", KG_TO_G)); // 0.125 KG = 125 G
        assertValue("12", QuantityMath.convertExact(d("3"), "Stock quantity", Factor.multiplier(d("4"))));
        assertValue("7", QuantityMath.convertExact(d("7"), "Stock quantity")); // empty chain: validated, unchanged
    }

    @Test
    void exactDivision_isAccepted_whenItTerminates() {
        assertValue("2.5", QuantityMath.convertExact(d("5"), "Stock quantity", Factor.of(d("1"), d("2"))));
        assertValue("0.25", QuantityMath.convertExact(d("1"), "Stock quantity", Factor.of(d("1"), d("4"))));
        assertValue("0.125", QuantityMath.convertExact(d("1"), "Stock quantity", Factor.of(d("1"), d("8"))));
    }

    @Test
    void aTerminatingFractionalResult_isAccepted_whenItFitsSixDecimals() {
        assertValue("0.015625", QuantityMath.convertExact(d("1"), "Stock quantity", Factor.of(d("1"), d("64")))); // 6 decimals
        assertValue("0.333", QuantityMath.convertExact(d("0.999"), "Stock quantity", Factor.of(d("1"), d("3"))));
    }

    @Test
    void aNonTerminatingResult_isRejected_notApproximated() {
        ApiException e = assertThrows(ApiException.class,
                () -> QuantityMath.convertExact(d("10"), "Stock quantity", Factor.of(d("1"), d("3")))); // 10 / 3
        assertTrue(e.getMessage().contains("cannot be converted exactly"), e.getMessage());
        assertRejected(() -> QuantityMath.convertExact(d("1"), "Stock quantity", Factor.of(d("1"), d("0.3"))), "cannot be converted exactly");
        assertRejected(() -> QuantityMath.convertExact(d("1"), "Stock quantity", Factor.of(d("1"), d("7"))), "cannot be converted exactly");
    }

    @Test
    void aTerminatingResultWithMoreThanSixDecimals_isRejected() {
        // 1 / 128 = 0.0078125 (7 decimals, terminating) must still be rejected
        assertRejected(() -> QuantityMath.convertExact(d("1"), "Stock quantity", Factor.of(d("1"), d("128"))), "at most 6 decimal places");
        // 0.001 G-style increment times a factor with 4 decimals: 0.001 x 0.0001 = 0.0000001
        assertRejected(() -> QuantityMath.convertExact(d("0.001"), "Stock quantity", Factor.multiplier(d("0.0001"))), "at most 6 decimal places");
        // 0.001 x 0.0833 (a product-conversion ratio with 4 decimals) needs 7
        assertRejected(() -> QuantityMath.convertExact(d("0.001"), "Stock quantity", Factor.multiplier(d("0.0833"))), "at most 6 decimal places");
    }

    @Test
    void overflowAfterMultiplication_isRejected() {
        assertRejected(() -> QuantityMath.convertExact(d("9999999999999999"), "Stock quantity", Factor.multiplier(d("10"))), "too large");
        assertRejected(() -> QuantityMath.convertExact(d("1E+10"), "Stock quantity", Factor.multiplier(d("1E+10"))), "too large");
        // the largest representable result is still accepted
        assertValue("9999999999999999", QuantityMath.convertExact(d("9999999999999999"), "Stock quantity", Factor.multiplier(d("1"))));
    }

    @Test
    void aChain_isJudgedOnItsFinalResult_notOnItsSteps() {
        // x(1/3) then x3: the middle step is non-terminating, the result 1 is exact
        assertValue("1", QuantityMath.convertExact(d("1"), "Stock quantity", Factor.of(d("1"), d("3")), Factor.of(d("3"), d("1"))));
        // x0.001 then x0.001: 3 x 0.000001 = 0.000003
        assertValue("0.000003", QuantityMath.convertExact(d("3"), "Stock quantity", G_TO_KG, G_TO_KG));
        // x0.001 three times needs 9 decimals for 3: rejected on the FINAL result
        assertRejected(() -> QuantityMath.convertExact(d("3"), "Stock quantity", G_TO_KG, G_TO_KG, G_TO_KG), "at most 6 decimal places");
        // a bundle-style chain: 0.125 (line) x 0.5 (component) = 0.0625, then G -> KG = 0.0000625 (7 decimals)
        assertRejected(() -> QuantityMath.convertExact(d("0.125"), "Stock quantity", Factor.multiplier(d("0.5")), G_TO_KG),
                "at most 6 decimal places");
        // the same chain with a whole component quantity stays exact: 0.125 x 2 = 0.25 G = 0.00025 KG
        assertValue("0.00025", QuantityMath.convertExact(d("0.125"), "Stock quantity", Factor.multiplier(d("2")), G_TO_KG));
    }

    @Test
    void invalidFactorsAndNullQuantity_areRejected() {
        assertRejected(() -> QuantityMath.convertExact(d("1"), "Stock quantity", Factor.of(d("0"), d("1"))), "greater than zero");
        assertRejected(() -> QuantityMath.convertExact(d("1"), "Stock quantity", Factor.of(d("1"), d("0"))), "greater than zero");
        assertRejected(() -> QuantityMath.convertExact(d("1"), "Stock quantity", Factor.of(d("-1"), d("1"))), "greater than zero");
        assertRejected(() -> QuantityMath.convertExact(d("1"), "Stock quantity", Factor.of(null, d("1"))), "greater than zero");
        assertRejected(() -> QuantityMath.convertExact(d("1"), "Stock quantity", (Factor) null), "greater than zero");
        assertRejected(() -> QuantityMath.convertExact(null, "Stock quantity", G_TO_KG), "is required");
    }

    @Test
    void validationIsOnTheNumericValue_notOnTheTextualForm() {
        // 3E-3 and 0.003 and 0.00300 are the same quantity
        assertValue("0.000003", QuantityMath.convertExact(d("3E-3"), "Stock quantity", G_TO_KG));
        assertValue("0.000003", QuantityMath.convertExact(d("0.00300"), "Stock quantity", G_TO_KG));
        // an exponent-form value with more than six decimals is rejected, a trailing-zero form of a 4-decimal value is not
        assertRejected(() -> QuantityMath.requireExactStockQuantity(d("12E-8"), "Stock quantity"), "at most 6 decimal places");
        assertRejected(() -> QuantityMath.requireExactStockQuantity(d("120E-8"), "Stock quantity"), "at most 6 decimal places"); // 0.0000012
        QuantityMath.requireExactStockQuantity(d("1200E-6"), "Stock quantity"); // 0.001200 = 0.0012
    }

    // ── input-complexity hardening: pathological values are rejected before any arithmetic ──

    private static void assertSafeRejection(Runnable call) {
        ApiException e = assertThrows(ApiException.class, call::run);
        String m = e.getMessage();
        assertTrue(m.length() < 200, "message must be short, was " + m.length() + " chars");
        assertTrue(m.contains("not a valid quantity"), m);
        // the offending value is never echoed
        assertTrue(!m.contains("E+") && !m.contains("E-") && !m.contains("99999") && !m.contains("11111"), m);
    }

    @Test
    @Timeout(value = 5, unit = TimeUnit.SECONDS)
    void aHugePositiveExponent_isRejectedPromptly_inEveryEntryPoint() {
        BigDecimal huge = d("1E+1000000000");
        assertSafeRejection(() -> QuantityMath.requireEntryQuantity(huge, "Quantity", true, null));
        assertSafeRejection(() -> QuantityMath.requireEntryQuantity(huge, "Adjustment", false, QuantityMath.MAX_SALE_LINE_QUANTITY));
        assertSafeRejection(() -> QuantityMath.requireExactStockQuantity(huge, "Stock quantity"));
        assertSafeRejection(() -> QuantityMath.convertExact(huge, "Stock quantity", G_TO_KG));
        assertSafeRejection(() -> QuantityMath.convertExact(huge, "Stock quantity"));
    }

    @Test
    @Timeout(value = 5, unit = TimeUnit.SECONDS)
    void aHugeNegativeExponent_isRejectedPromptly_inEveryEntryPoint() {
        BigDecimal tiny = d("1E-1000000000");
        assertSafeRejection(() -> QuantityMath.requireEntryQuantity(tiny, "Quantity", true, null));
        assertSafeRejection(() -> QuantityMath.requireEntryQuantity(tiny, "Counted quantity", false, null));
        assertSafeRejection(() -> QuantityMath.requireExactStockQuantity(tiny, "Stock quantity"));
        assertSafeRejection(() -> QuantityMath.convertExact(tiny, "Stock quantity", G_TO_KG));
        // a zero with an extreme exponent is just as malformed
        assertSafeRejection(() -> QuantityMath.requireEntryQuantity(d("0E+1000000000"), "Counted quantity", false, null));
    }

    @Test
    @Timeout(value = 5, unit = TimeUnit.SECONDS)
    void anExtremelyLongNumber_isRejectedBeforeConversion() {
        BigDecimal manyDigits = new BigDecimal("1".repeat(5000));
        BigDecimal manyDecimals = new BigDecimal("0." + "1".repeat(5000));
        assertSafeRejection(() -> QuantityMath.requireEntryQuantity(manyDigits, "Quantity", true, null));
        assertSafeRejection(() -> QuantityMath.requireEntryQuantity(manyDecimals, "Quantity", true, null));
        assertSafeRejection(() -> QuantityMath.requireExactStockQuantity(manyDigits, "Stock quantity"));
        assertSafeRejection(() -> QuantityMath.convertExact(manyDigits, "Stock quantity", G_TO_KG));
        assertSafeRejection(() -> QuantityMath.convertExact(manyDecimals, "Stock quantity", G_TO_KG));
    }

    @Test
    @Timeout(value = 5, unit = TimeUnit.SECONDS)
    void extremeFactorNumeratorsAndDenominators_areRejectedBeforeMultiplicationOrDivision() {
        BigDecimal hugeExponent = d("1E+1000000000");
        BigDecimal tinyExponent = d("1E-1000000000");
        BigDecimal manyDigits = new BigDecimal("7".repeat(3000));
        assertSafeRejection(() -> QuantityMath.convertExact(d("1"), "Stock quantity", Factor.of(hugeExponent, d("1"))));
        assertSafeRejection(() -> QuantityMath.convertExact(d("1"), "Stock quantity", Factor.of(d("1"), hugeExponent)));
        assertSafeRejection(() -> QuantityMath.convertExact(d("1"), "Stock quantity", Factor.of(tinyExponent, d("1"))));
        assertSafeRejection(() -> QuantityMath.convertExact(d("1"), "Stock quantity", Factor.of(d("1"), tinyExponent)));
        assertSafeRejection(() -> QuantityMath.convertExact(d("1"), "Stock quantity", Factor.of(manyDigits, d("1"))));
        assertSafeRejection(() -> QuantityMath.convertExact(d("1"), "Stock quantity", Factor.multiplier(manyDigits)));
        // a bad factor LATER in the chain is found before the earlier ones are combined
        assertSafeRejection(() -> QuantityMath.convertExact(d("1"), "Stock quantity", G_TO_KG, G_TO_KG, Factor.of(hugeExponent, d("1"))));
        // a huge exponent must not be mistaken for a non-positive factor either: complexity is judged first
        assertSafeRejection(() -> QuantityMath.convertExact(d("1"), "Stock quantity", Factor.of(d("-1E+1000000000"), d("1"))));
    }

    @Test
    void aMaximumOutsideTheSupportedRange_isAProgrammingError_notAUserError() {
        assertThrows(IllegalArgumentException.class,
                () -> QuantityMath.requireEntryQuantity(d("1"), "Quantity", true, d("1E+1000000000")));
    }

    @Test
    void aChainLongerThanTheLimit_isRejected() {
        Factor[] tooMany = new Factor[QuantityMath.MAX_FACTORS + 1];
        java.util.Arrays.fill(tooMany, Factor.multiplier(d("1")));
        assertRejected(() -> QuantityMath.convertExact(d("1"), "Stock quantity", tooMany), "at most 8 steps");
    }

    @Test
    void aChainAtTheLimit_remainsUsable_forValidExactConversions() {
        assertEquals(8, QuantityMath.MAX_FACTORS);
        Factor[] eight = new Factor[QuantityMath.MAX_FACTORS];
        java.util.Arrays.fill(eight, Factor.multiplier(d("10")));
        assertValue("100000000", QuantityMath.convertExact(d("1"), "Stock quantity", eight)); // x10 eight times

        // four (1/3, 3) pairs: every intermediate division is non-terminating, the combined result is exactly 1
        Factor[] pairs = new Factor[QuantityMath.MAX_FACTORS];
        for (int i = 0; i < pairs.length; i += 2) {
            pairs[i] = Factor.of(d("1"), d("3"));
            pairs[i + 1] = Factor.of(d("3"), d("1"));
        }
        assertValue("1", QuantityMath.convertExact(d("1"), "Stock quantity", pairs));
    }

    @Test
    void aNullChainArray_isTheSameAsAnEmptyChain() {
        assertValue("7", QuantityMath.convertExact(d("7"), "Stock quantity", (Factor[]) null));
    }

    @Test
    void ordinaryScientificNotationAndPaddedZeros_stillWork() {
        entry("3E-3");
        assertValue("0.000003", QuantityMath.convertExact(d("3E-3"), "Stock quantity", G_TO_KG));
        assertValue("0.003", QuantityMath.convertExact(d("3.000000000000000000000"), "Stock quantity", G_TO_KG)); // padded zeros
        // padding is tolerated up to the documented 40 digits and treated as malformed beyond it
        BigDecimal padded40 = new BigDecimal("0.125" + "0".repeat(37)); // precision 40, scale 40
        assertEquals(40, padded40.precision());
        assertEquals(40, padded40.scale());
        entry(padded40.toPlainString());
        assertSame(padded40, QuantityMath.requireEntryQuantity(padded40, "Quantity", true, null));
        BigDecimal padded41 = new BigDecimal("0.125" + "0".repeat(38)); // scale 41
        assertSafeRejection(() -> QuantityMath.requireEntryQuantity(padded41, "Quantity", true, null));
    }

    @Test
    void theExponentBoundary_isPlusOrMinus40() {
        // 1E+40 is inside the complexity bounds, so it is judged on its value: too large for a quantity
        assertRejected(() -> QuantityMath.requireEntryQuantity(d("1E+40"), "Quantity", true, null), "too large");
        // 1E+41 is outside them: rejected as malformed, without being echoed
        assertSafeRejection(() -> QuantityMath.requireEntryQuantity(d("1E+41"), "Quantity", true, null));
        assertSafeRejection(() -> QuantityMath.requireEntryQuantity(d("1E-41"), "Quantity", true, null));
        // 1E-40 is inside: judged on its value (more than three decimals)
        assertRejected(() -> QuantityMath.requireEntryQuantity(d("1E-40"), "Quantity", true, null), "at most 3 decimal places");
    }

    @Test
    void valuesFromTheDatabaseColumns_areComfortablyInsideTheBounds() {
        // DECIMAL(18,6) unit factor and DECIMAL(18,4) ratio at their widest, DECIMAL(22,3) entry and DECIMAL(22,6) stock maxima
        assertTrue(new BigDecimal("999999999999.999999").precision() <= QuantityMath.MAX_PRECISION);
        assertTrue(new BigDecimal("99999999999999.9999").precision() <= QuantityMath.MAX_PRECISION);
        QuantityMath.requireEntryQuantity(d("9999999999999999999.999"), "Quantity", true, null);
        QuantityMath.requireExactStockQuantity(d("9999999999999999.999999"), "Stock quantity");
        assertValue("0.999999", QuantityMath.convertExact(d("999.999"), "Stock quantity", G_TO_KG)); // 999.999 G = 0.999999 KG
    }

    // ── document quantities: DECIMAL(18,2) lines ────────────────────────────────

    @Test
    void documentQuantity_acceptsUpToTwoDecimalsAndReturnsTheValueUnchanged() {
        BigDecimal v = d("12.50");
        assertSame(v, QuantityMath.requireDocumentQuantity(v, "Transfer quantity"));
        QuantityMath.requireDocumentQuantity(d("0.01"), "Transfer quantity");
        QuantityMath.requireDocumentQuantity(d("1.005"), "Transfer quantity"); // three decimals are allowed (DECIMAL(22,3))
        QuantityMath.requireDocumentQuantity(d("0.001"), "Transfer quantity");
        QuantityMath.requireDocumentQuantity(d("3"), "Transfer quantity");
        QuantityMath.requireDocumentQuantity(d("1.250"), "Transfer quantity"); // trailing zero: still exactly 1.25
        QuantityMath.requireDocumentQuantity(d("125E-2"), "Transfer quantity"); // exponent form of 1.25
        QuantityMath.requireDocumentQuantity(d("9999999999999999999.999"), "Transfer quantity"); // widest DECIMAL(22,3)
    }

    @Test
    void documentQuantity_rejectsMoreThanThreeDecimalsInsteadOfRoundingThem() {
        assertRejected(() -> QuantityMath.requireDocumentQuantity(d("1.0005"), "Transfer quantity"), "at most 3 decimal places");
        assertRejected(() -> QuantityMath.requireDocumentQuantity(d("0.0001"), "Transfer quantity"), "Transfer quantity");
        assertRejected(() -> QuantityMath.requireDocumentQuantity(d("1.2300001"), "Transfer quantity"), "at most 3 decimal places");
    }

    @Test
    void documentQuantity_rejectsNullTooLargeAndOverComplexValues() {
        assertRejected(() -> QuantityMath.requireDocumentQuantity(null, "Transfer quantity"), "is required");
        assertRejected(() -> QuantityMath.requireDocumentQuantity(d("10000000000000000000"), "Transfer quantity"), "too large");
        assertRejected(() -> QuantityMath.requireDocumentQuantity(d("1E+1000000000"), "Transfer quantity"), "not a valid quantity");
    }

    // ── per-unit rule: a unit that does not allow fractions only takes whole numbers ──

    @Test
    void unitRule_aWholeOnlyUnitAcceptsWholeValuesInAnyForm() {
        QuantityMath.requireUnitQuantity(d("3"), "Quantity", false);
        QuantityMath.requireUnitQuantity(d("3.000"), "Quantity", false);
        QuantityMath.requireUnitQuantity(d("30E-1"), "Quantity", false);
        QuantityMath.requireUnitQuantity(d("1E+3"), "Quantity", false);
        QuantityMath.requireUnitQuantity(d("-4"), "Quantity", false);
        QuantityMath.requireUnitQuantity(d("0"), "Quantity", false);
    }

    @Test
    void unitRule_aWholeOnlyUnitRejectsAnyFraction() {
        assertRejected(() -> QuantityMath.requireUnitQuantity(d("2.5"), "Quantity", false), "whole number");
        assertRejected(() -> QuantityMath.requireUnitQuantity(d("0.001"), "Quantity", false), "whole number");
        assertRejected(() -> QuantityMath.requireUnitQuantity(d("-0.5"), "Quantity", false), "whole number");
    }

    @Test
    void unitRule_aUnitThatAllowsFractionsAcceptsThem_andNullMeansNoRestriction() {
        QuantityMath.requireUnitQuantity(d("2.5"), "Quantity", true);
        QuantityMath.requireUnitQuantity(d("0.001"), "Quantity", true);
        assertRejected(() -> QuantityMath.requireUnitQuantity(d("1E+1000000000"), "Quantity", true), "not a valid quantity");
        assertRejected(() -> QuantityMath.requireUnitQuantity(null, "Quantity", false), "is required");
    }

    @Test
    void stockMovementQuantity_isADocumentQuantityThatAlsoFitsAStockRow() {
        QuantityMath.requireStockMovementQuantity(d("1.375"), "Transfer quantity", true);
        assertRejected(() -> QuantityMath.requireStockMovementQuantity(d("1.0005"), "Transfer quantity", true), "at most 3 decimal places");
        // 19 integer digits fit a document line but not a DECIMAL(22,6) stock row (16 integer digits)
        assertRejected(() -> QuantityMath.requireStockMovementQuantity(d("1000000000000000000"), "Transfer quantity", true), "too large");
        assertRejected(() -> QuantityMath.requireStockMovementQuantity(d("2.5"), "Transfer quantity", false), "whole number");
    }
}
