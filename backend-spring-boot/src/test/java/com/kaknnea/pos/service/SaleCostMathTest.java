package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;

import java.math.BigDecimal;
import org.junit.jupiter.api.Test;

class SaleCostMathTest {

    private static BigDecimal d(String v) {
        return new BigDecimal(v);
    }

    @Test
    void firstDeductionFreezesTheUnitCost() {
        // 2 units costing 4,000 in total -> 2,000 each
        assertEquals(0, d("2000").compareTo(SaleCostMath.mergeUnitCost(null, d("0"), d("4000"), d("2"))));
    }

    @Test
    void laterDeductionBlendsByQuantity() {
        // 1 unit already at 2,000, 3 more units at 3,000 each -> (2,000 + 9,000) / 4
        assertEquals(0, d("2750").compareTo(SaleCostMath.mergeUnitCost(d("2000"), d("1"), d("9000"), d("3"))));
    }

    @Test
    void anEarlierStepWithNoCostMeansUnknownNotAGuess() {
        assertNull(SaleCostMath.mergeUnitCost(null, d("1"), d("9000"), d("3")));
    }

    @Test
    void nothingDeductedLeavesTheSnapshotAlone() {
        assertEquals(0, d("2000").compareTo(SaleCostMath.mergeUnitCost(d("2000"), d("1"), d("0"), d("0"))));
    }

    @Test
    void fractionalUnitCostKeepsFourDecimals() {
        // a 12-pack costing 2,000 sold by the piece
        assertEquals(new BigDecimal("166.6667"), SaleCostMath.mergeUnitCost(null, d("0"), d("2000"), d("12")));
    }
}
