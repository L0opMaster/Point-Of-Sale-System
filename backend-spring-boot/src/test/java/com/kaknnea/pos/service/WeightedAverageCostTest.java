package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;

import java.math.BigDecimal;
import org.junit.jupiter.api.Test;

/** Database-free: the weighted-average fold used by every receive path. */
class WeightedAverageCostTest {

    private static BigDecimal d(String v) {
        return new BigDecimal(v);
    }

    private static BigDecimal fold(String oldCost, String onHand, String received, String unitCost) {
        return WeightedAverageCost.fold(oldCost == null ? null : d(oldCost), onHand == null ? null : d(onHand), d(received), d(unitCost));
    }

    @Test
    void theReviewExample_100AtFive_plus10AtEightIntoAnEmptyStore_isAboutFiveTwentySeven() {
        // the caller passes the total on hand across all stores (100), not the empty receiving store's 0
        assertEquals(d("5.27"), fold("5.00", "100", "10", "8"));
    }

    @Test
    void roundsHalfUpToTwoDecimals() {
        assertEquals(d("5.19"), fold("5.00", "150", "10", "8")); // 5.1875
        assertEquals(d("1.01"), fold("1.00", "199", "1", "2.00")); // 1.005 -> 1.01
    }

    @Test
    void nothingOnHandMeansTheNewUnitCostBecomesTheCost() {
        assertEquals(d("6.00"), fold("4.00", "0", "10", "6"));
        assertEquals(d("6.00"), fold("4.00", null, "10", "6"));
    }

    @Test
    void aNegativeOnHandTotalCarriesNoCostBasis() {
        assertEquals(d("8.00"), fold("4.00", "-5", "10", "8"));
    }

    @Test
    void aMissingCurrentCostCountsAsZero() {
        assertEquals(d("4.00"), fold(null, "10", "10", "8")); // (0 x 10 + 8 x 10) / 20
    }

    @Test
    void nothingPositiveReceivedLeavesTheCostAlone() {
        assertEquals(d("5.00"), WeightedAverageCost.fold(d("5.00"), d("10"), BigDecimal.ZERO, d("9")));
        assertEquals(d("5.00"), WeightedAverageCost.fold(d("5.00"), d("10"), d("-1"), d("9")));
        assertEquals(BigDecimal.ZERO, WeightedAverageCost.fold(null, d("10"), null, d("9")));
    }

    @Test
    void fractionalQuantitiesAreWeightedExactly() {
        assertEquals(d("3.00"), fold("2.00", "0.5", "0.5", "4")); // (1 + 2) / 1
    }
}
