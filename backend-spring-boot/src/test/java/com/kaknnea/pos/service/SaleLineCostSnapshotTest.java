package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.mockito.Mockito.CALLS_REAL_METHODS;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.withSettings;

import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.ProductBundleComponent;
import com.kaknnea.pos.domain.SaleLine;
import com.kaknnea.pos.domain.Unit;
import java.math.BigDecimal;
import java.util.List;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.test.util.ReflectionTestUtils;

/**
 * The cost snapshot taken when stock is deducted for a sale line
 * ({@code SaleService#snapshotLineCost}). The method only needs the line, so the
 * service is built without its dependencies.
 */
class SaleLineCostSnapshotTest {

    SaleService service;

    private static BigDecimal d(String v) {
        return new BigDecimal(v);
    }

    @BeforeEach
    void setUp() {
        service = mock(SaleService.class, withSettings().defaultAnswer(CALLS_REAL_METHODS));
    }

    private static Product product(String cost, boolean tracked) {
        Product product = new Product();
        product.setCost(d(cost));
        product.setTrackInventory(tracked);
        product.setProductType("SALE_ITEM");
        return product;
    }

    private static SaleLine line(Product product, String qty) {
        SaleLine line = new SaleLine();
        line.setProduct(product);
        line.setQuantity(d(qty));
        line.setStockDeductedQuantity(BigDecimal.ZERO);
        return line;
    }

    private void snapshot(SaleLine line, String qty) {
        ReflectionTestUtils.invokeMethod(service, "snapshotLineCost", line, d(qty));
    }

    @Test
    void theSnapshotIsTheProductCostAtTheMomentOfSale_andSurvivesACostChange() {
        Product coffee = product("2000", true);
        SaleLine line = line(coffee, "2");

        snapshot(line, "2");
        coffee.setCost(d("3000")); // cost changes after the sale

        assertEquals(0, d("2000").compareTo(line.getCostPriceAtSale()));
    }

    @Test
    void anUntrackedProductUsesItsConfiguredCost() {
        SaleLine line = line(product("1500", false), "3");
        snapshot(line, "3");
        assertEquals(0, d("1500").compareTo(line.getCostPriceAtSale()));
    }

    @Test
    void costIsPerStockUnitSoASaleUnitIsConverted() {
        // Stock kept in kg (cost 8,000 per kg), sold by the gram: 1 g costs 8
        Unit kg = new Unit();
        kg.setId(1L);
        kg.setBaseUnitGroup("WEIGHT");
        kg.setConversionFactor(d("1000"));
        Unit g = new Unit();
        g.setId(2L);
        g.setBaseUnitGroup("WEIGHT");
        g.setConversionFactor(d("1"));
        Product flour = product("8000", true);
        flour.setStockUnit(kg);
        flour.setSaleUnit(g);

        SaleLine line = line(flour, "250");
        snapshot(line, "250");

        assertEquals(0, d("8").compareTo(line.getCostPriceAtSale()));
    }

    @Test
    void anAssembledBundleCostsTheSumOfItsComponents() {
        Product bundle = product("0", false);
        bundle.setProductType("BUNDLE");
        bundle.setBundleMode("ASSEMBLED_ON_SALE");
        ProductBundleComponent burger = new ProductBundleComponent();
        burger.setComponentProduct(product("3000", true));
        burger.setComponentQuantity(d("1"));
        ProductBundleComponent fries = new ProductBundleComponent();
        fries.setComponentProduct(product("1000", true));
        fries.setComponentQuantity(d("2"));
        bundle.setBundleComponents(List.of(burger, fries));

        SaleLine line = line(bundle, "2");
        snapshot(line, "2");

        assertEquals(0, d("5000").compareTo(line.getCostPriceAtSale())); // 3,000 + 2 x 1,000 per bundle
    }

    @Test
    void aSecondDeductionAtADifferentCostBlends() {
        Product item = product("2000", true);
        SaleLine line = line(item, "4");

        snapshot(line, "1");
        line.setStockDeductedQuantity(d("1"));
        item.setCost(d("3000"));
        snapshot(line, "3");

        assertEquals(0, d("2750").compareTo(line.getCostPriceAtSale()));
    }

    @Test
    void aLineDeductedBeforeSnapshotsExistedStaysUnknown() {
        Product item = product("2000", true);
        SaleLine line = line(item, "4");
        line.setStockDeductedQuantity(d("1")); // earlier step, no cost recorded

        snapshot(line, "3");

        assertNull(line.getCostPriceAtSale());
    }

    @Test
    void nullProductCostStaysNullInsteadOfSilentlyZero() {
        Product uncosted = new Product();
        uncosted.setCost(null);
        uncosted.setTrackInventory(false);
        uncosted.setProductType("SALE_ITEM");
        SaleLine line = line(uncosted, "2");

        snapshot(line, "2");

        assertNull(line.getCostPriceAtSale());
    }
}
