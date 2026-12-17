package com.kaknnea.pos.service;

import java.math.BigDecimal;
import java.math.RoundingMode;

/**
 * The product's weighted-average cost after a receipt. A product has ONE cost for all stores, so the average is weighted
 * by the quantity the product has on hand across ALL stores, never by the receiving store's own quantity: receiving into
 * a store that holds none must not throw away the cost basis of the units held elsewhere.
 *
 * <p>{@code newCost = (oldCost x onHandBefore + unitCost x received) / (onHandBefore + received)}, rounded to 2 decimals
 * (the {@code products.cost} column). A negative on-hand total (legacy data) carries no cost basis and counts as zero, so
 * the new unit cost is then the cost. Forward-only: this changes the cost from this receipt on; sales already made keep the
 * cost frozen on their lines. Stateless and database-free.
 */
public final class WeightedAverageCost {

    private WeightedAverageCost() {}

    /**
     * @param oldCost      the product's current cost (null counts as zero)
     * @param onHandBefore total on hand across all stores BEFORE the receipt (null or negative counts as zero)
     * @param received     the quantity received, in stock units (must be positive)
     * @param unitCost     the cost per stock unit of what was received
     * @return the new cost, or {@code oldCost} unchanged when nothing positive was received
     */
    public static BigDecimal fold(BigDecimal oldCost, BigDecimal onHandBefore, BigDecimal received, BigDecimal unitCost) {
        BigDecimal old = oldCost == null ? BigDecimal.ZERO : oldCost;
        if (received == null || received.signum() <= 0 || unitCost == null) {
            return old;
        }
        BigDecimal before = onHandBefore == null || onHandBefore.signum() < 0 ? BigDecimal.ZERO : onHandBefore;
        BigDecimal total = before.add(received);
        return old.multiply(before).add(unitCost.multiply(received)).divide(total, 2, RoundingMode.HALF_UP);
    }
}
