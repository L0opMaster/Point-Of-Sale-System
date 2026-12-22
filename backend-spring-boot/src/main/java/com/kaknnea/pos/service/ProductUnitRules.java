package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Unit;
import java.math.BigDecimal;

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

    static QuantityMath.Factor saleToStockFactor(Product product) {
        if (product == null || !product.isTrackInventory()) {
            return null;
        }
        Unit saleUnit = product.getSaleUnit();
        Unit stockUnit = product.getStockUnit();
        if (saleUnit == null || stockUnit == null) {
            return null;
        }
        if (saleUnit.getId() != null && saleUnit.getId().equals(stockUnit.getId())) {
            return null;
        }
        if (saleUnit.getBaseUnitGroup() == null || stockUnit.getBaseUnitGroup() == null
                || !saleUnit.getBaseUnitGroup().equalsIgnoreCase(stockUnit.getBaseUnitGroup())) {
            return null;
        }
        BigDecimal saleFactor = normalizedUnitFactor(saleUnit);
        BigDecimal stockFactor = normalizedUnitFactor(stockUnit);
        if (saleFactor.compareTo(BigDecimal.ZERO) <= 0 || stockFactor.compareTo(BigDecimal.ZERO) <= 0) {
            return null;
        }
        return QuantityMath.Factor.of(saleFactor, stockFactor);
    }

    static BigDecimal toExactStockUnitQuantity(Product product, BigDecimal saleQuantity, String label) {
        BigDecimal safeSaleQuantity = saleQuantity == null ? BigDecimal.ZERO : saleQuantity;
        QuantityMath.Factor factor = saleToStockFactor(product);
        return factor == null
                ? QuantityMath.convertExact(safeSaleQuantity, label)
                : QuantityMath.convertExact(safeSaleQuantity, label, factor);
    }

    static BigDecimal normalizedUnitFactor(Unit unit) {
        if (unit == null || unit.getConversionFactor() == null || unit.getConversionFactor().compareTo(BigDecimal.ZERO) <= 0) {
            return BigDecimal.ONE;
        }
        return unit.getConversionFactor();
    }
}
