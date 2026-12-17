package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.kaknnea.pos.exception.ApiException;
import java.math.BigDecimal;
import java.util.Arrays;
import org.junit.jupiter.api.Test;

/** The cost and profit arithmetic, on its own. */
class PurchaseCostMathTest {

    private static BigDecimal d(String v) {
        return new BigDecimal(v);
    }

    private static void assertMoney(String expected, BigDecimal actual) {
        assertEquals(0, d(expected).compareTo(actual), "expected " + expected + " but was " + actual);
    }

    @Test
    void supplierCostCountsBilledOrReceivedNeverBoth() {
        assertMoney("300", PurchaseCostMath.supplierCost(CostBasis.BILLED, d("300"), d("250")));
        assertMoney("250", PurchaseCostMath.supplierCost(CostBasis.RECEIVED, d("300"), d("250")));
    }

    @Test
    void missingFiguresCountAsZero() {
        assertMoney("0", PurchaseCostMath.supplierCost(CostBasis.BILLED, null, d("250")));
        assertMoney("0", PurchaseCostMath.supplierCost(CostBasis.RECEIVED, d("300"), null));
        assertMoney("100", PurchaseCostMath.directCost(null, d("100")));
    }

    @Test
    void directCostIsSupplierCostPlusDailyPurchases() {
        assertMoney("400", PurchaseCostMath.directCost(d("300"), d("100")));
    }

    @Test
    void grossAndNetProfit() {
        BigDecimal gross = PurchaseCostMath.grossProfit(d("1000"), d("400"));
        assertMoney("600", gross);
        assertMoney("550", PurchaseCostMath.netProfit(gross, d("50")));
    }

    @Test
    void aLossIsNegative() {
        assertMoney("-200", PurchaseCostMath.grossProfit(d("100"), d("300")));
    }

    @Test
    void percentIsRoundedToTwoDecimalsAndSafeWithNoIncome() {
        assertMoney("60.00", PurchaseCostMath.percent(d("600"), d("1000")));
        assertMoney("33.33", PurchaseCostMath.percent(d("1"), d("3")));
        assertMoney("-20.00", PurchaseCostMath.percent(d("-200"), d("1000")));
        assertMoney("0", PurchaseCostMath.percent(d("50"), BigDecimal.ZERO)); // no income: no division
        assertMoney("0", PurchaseCostMath.percent(d("50"), null));
    }

    @Test
    void sumIgnoresNulls() {
        assertMoney("30", PurchaseCostMath.sum(Arrays.asList(d("10"), null, d("20"))));
    }

    @Test
    void costBasisDefaultsToBilledAndRejectsNonsense() {
        assertEquals(CostBasis.BILLED, CostBasis.parse(null));
        assertEquals(CostBasis.BILLED, CostBasis.parse("  "));
        assertEquals(CostBasis.RECEIVED, CostBasis.parse("received"));
        assertThrows(ApiException.class, () -> CostBasis.parse("ordered"));
    }
}
