package com.kaknnea.pos.service;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.List;

/**
 * The arithmetic behind the cost and profit reports, kept apart from the
 * database code so it can be checked on its own.
 *
 * <pre>
 *   supplier cost   = billed OR received (see {@link CostBasis}) — never both
 *   direct cost     = supplier cost + daily purchases (bought with no supplier)
 *   gross profit    = income - direct cost
 *   net profit      = gross profit - operating expenses (expenses + payroll)
 *   margin %        = profit / income x 100
 * </pre>
 *
 * Daily purchases never add to stock, so there is no later "cost of goods sold"
 * step that would count them — they are costed on the day they are bought.
 */
public final class PurchaseCostMath {

    private PurchaseCostMath() {}

    /** The supplier figure that counts as cost under [basis]. */
    public static BigDecimal supplierCost(CostBasis basis, BigDecimal billed, BigDecimal received) {
        return basis == CostBasis.RECEIVED ? nz(received) : nz(billed);
    }

    /** Supplier cost plus everything bought day to day. */
    public static BigDecimal directCost(BigDecimal supplierCost, BigDecimal dailyPurchases) {
        return nz(supplierCost).add(nz(dailyPurchases));
    }

    public static BigDecimal grossProfit(BigDecimal income, BigDecimal directCost) {
        return nz(income).subtract(nz(directCost));
    }

    public static BigDecimal netProfit(BigDecimal grossProfit, BigDecimal operatingExpenses) {
        return nz(grossProfit).subtract(nz(operatingExpenses));
    }

    /** [part] as a percentage of [whole], 2 decimals; zero when there is no [whole] to compare with. */
    public static BigDecimal percent(BigDecimal part, BigDecimal whole) {
        if (whole == null || whole.signum() == 0) {
            return BigDecimal.ZERO.setScale(2);
        }
        return nz(part).multiply(BigDecimal.valueOf(100)).divide(whole, 2, RoundingMode.HALF_UP);
    }

    public static BigDecimal sum(List<BigDecimal> values) {
        return values.stream().map(PurchaseCostMath::nz).reduce(BigDecimal.ZERO, BigDecimal::add);
    }

    private static BigDecimal nz(BigDecimal v) {
        return v == null ? BigDecimal.ZERO : v;
    }
}
