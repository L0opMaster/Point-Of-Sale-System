package com.kaknnea.pos.service;

import java.math.BigDecimal;
import java.math.RoundingMode;

/**
 * Arithmetic for the per-line cost snapshot ({@code sale_lines.cost_price_at_sale}),
 * kept apart from {@link SaleService} so it can be tested on its own.
 */
public final class SaleCostMath {

    /** Scale of {@code sale_lines.cost_price_at_sale}. */
    public static final int UNIT_COST_SCALE = 4;

    private SaleCostMath() {}

    /**
     * New per-sale-unit cost for a line after a deduction.
     *
     * @param existingUnitCost  snapshot already on the line (null = never recorded)
     * @param previousQty       sale-unit quantity already deducted before this step
     * @param stepTotalCost     total cost of what this step consumes
     * @param stepQty           sale-unit quantity this step consumes
     * @return the first step's unit cost; the quantity-weighted mean for later steps;
     *         null if an earlier step has no recorded cost (never invent history)
     */
    public static BigDecimal mergeUnitCost(
            BigDecimal existingUnitCost, BigDecimal previousQty, BigDecimal stepTotalCost, BigDecimal stepQty) {
        if (stepQty == null || stepQty.signum() <= 0) {
            return existingUnitCost;
        }
        BigDecimal prev = previousQty == null ? BigDecimal.ZERO : previousQty;
        BigDecimal stepUnit = stepTotalCost.divide(stepQty, UNIT_COST_SCALE, RoundingMode.HALF_UP);
        if (prev.signum() <= 0) {
            return stepUnit;
        }
        if (existingUnitCost == null) {
            return null;
        }
        BigDecimal total = existingUnitCost.multiply(prev).add(stepTotalCost);
        return total.divide(prev.add(stepQty), UNIT_COST_SCALE, RoundingMode.HALF_UP);
    }
}
