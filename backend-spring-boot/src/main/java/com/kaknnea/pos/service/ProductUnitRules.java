package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Unit;

/**
 * Which unit's whole-number rule applies to a quantity of a product. A product with no unit has no rule (fractions are
 * allowed, up to the usual 3 decimals). Stock-moving quantities (stock-in, adjustments, counts, transfers, purchasing and
 * production lines, conversions) follow the product's STOCK unit; sale lines follow its SALE unit.
 */
final class ProductUnitRules {

    private ProductUnitRules() {}

    static boolean stockAllowsFraction(Product product) {
        return product == null || allowsFraction(product.getStockUnit());
    }

    static boolean saleAllowsFraction(Product product) {
        return product == null || allowsFraction(product.getSaleUnit());
    }

    private static boolean allowsFraction(Unit unit) {
        return unit == null || unit.isAllowsFraction();
    }
}
