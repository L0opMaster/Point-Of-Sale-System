package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.ProductUnitConversion;
import com.kaknnea.pos.domain.Purchase;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.ProductConversionDtos;
import com.kaknnea.pos.service.ProductConversionService;
import com.kaknnea.pos.service.PurchaseService;
import java.math.BigDecimal;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.context.annotation.Import;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.TestPropertySource;

/**
 * Phase 1: conversions and legacy purchase receiving write stock too. With real threads and committed data: two
 * conversions can not both spend the same source stock (no negative stock), and a purchase is received once, with the
 * shared product cost updated under the product lock.
 */
@SpringBootTest
@Import(PauseOnStockLockConfig.class)
@TestPropertySource(locations = "classpath:application-test.properties")
class ConversionAndPurchaseConcurrencyIntegrationTest {

    private static final String[] INVENTORY = {"ROLE_CASHIER", "PERM_INVENTORY_MANAGE", "PERM_PURCHASE_MANAGE"};

    @Autowired private ApplicationContext ctx;
    @Autowired private ProductConversionService conversionService;
    @Autowired private PurchaseService purchaseService;

    private Phase1Fixtures fx;
    private Store store;
    private User member;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        store = fx.store("Conc2");
        member = fx.member("worker", store);
    }

    @AfterEach
    void tearDown() {
        PauseOnStockLockConfig.reset();
        SecurityContextHolder.clearContext();
        fx.cleanUp();
    }

    private Phase1Ops.Op convert(ProductUnitConversion rule, String qty) {
        ProductConversionDtos.ConversionExecuteRequest r = new ProductConversionDtos.ConversionExecuteRequest();
        r.setConversionId(rule.getId());
        r.setSourceQuantity(new BigDecimal(qty));
        r.setStoreId(store.getId());
        r.setReason("race");
        return Phase1Ops.prepare(member, INVENTORY, () -> {
            conversionService.execute(r);
            return "done";
        });
    }

    private Phase1Ops.Op receive(Purchase p) {
        return Phase1Ops.prepare(member, INVENTORY, () -> purchaseService.receive(p.getId()));
    }

    // ── conversions ─────────────────────────────────────────────────────

    @Test
    void twoConversionsCanNotBothSpendTheSameSourceStock() throws Exception {
        Product pack = fx.product("Pack", "6");
        Product single = fx.product("Single", "1");
        fx.stock(pack, store, "10");
        ProductUnitConversion rule = fx.conversion(pack, single, "6");

        Phase1Ops.Op a = convert(rule, "6");
        Phase1Ops.Op b = convert(rule, "6");
        Phase1Ops.raceBehindAPausedOp(a, b);

        assertEquals(1, (a.failed() ? 0 : 1) + (b.failed() ? 0 : 1), "only one of the two fits in 10");
        assertEquals("Insufficient source stock", (a.failed() ? a : b).message());
        assertEquals(0, new BigDecimal("4").compareTo(fx.qty(pack, store)), "10 - 6, never negative");
        assertEquals(0, new BigDecimal("36").compareTo(fx.qty(single, store)), "6 packs -> 36 singles, once");
        assertEquals(1, fx.movements(store, "CONVERSION_OUT"));
        assertEquals(1, fx.movements(store, "CONVERSION_IN"));
    }

    @Test
    void conversionsInOppositeDirectionsDoNotDeadlock() throws Exception {
        Product x = fx.product("X", "1");
        Product y = fx.product("Y", "1");
        fx.stock(x, store, "100");
        fx.stock(y, store, "100");
        ProductUnitConversion xToY = fx.conversion(x, y, "1");
        ProductUnitConversion yToX = fx.conversion(y, x, "1");
        for (int round = 0; round < 12; round++) {
            java.util.concurrent.CyclicBarrier gate = new java.util.concurrent.CyclicBarrier(2);
            Phase1Ops.Op a = Phase1Ops.prepare(member, INVENTORY, () -> {
                gate.await();
                return run(xToY);
            });
            Phase1Ops.Op b = Phase1Ops.prepare(member, INVENTORY, () -> {
                gate.await();
                return run(yToX);
            });
            a.start();
            b.start();
            assertFalse(a.failed(), "round " + round + ": " + a.message());
            assertFalse(b.failed(), "round " + round + ": " + b.message());
        }
        assertEquals(0, new BigDecimal(200).compareTo(fx.qty(x, store).add(fx.qty(y, store))), "nothing lost");
    }

    private Object run(ProductUnitConversion rule) {
        ProductConversionDtos.ConversionExecuteRequest r = new ProductConversionDtos.ConversionExecuteRequest();
        r.setConversionId(rule.getId());
        r.setSourceQuantity(BigDecimal.ONE);
        r.setStoreId(store.getId());
        conversionService.execute(r);
        return "done";
    }

    // ── legacy purchase receiving ───────────────────────────────────────

    @Test
    void aPurchaseReceivedByTwoRequestsAtOnceAddsItsStockOnce() throws Exception {
        Product beans = fx.product("Beans", "2");
        fx.stock(beans, store, "10");
        Purchase purchase = fx.purchase(store, beans, "10", "4");

        Phase1Ops.Op a = receive(purchase);
        Phase1Ops.Op b = receive(purchase);
        Phase1Ops.raceBehindAPausedOp(a, b);

        assertEquals(1, (a.failed() ? 0 : 1) + (b.failed() ? 0 : 1), "exactly one receive wins");
        assertEquals("Purchase already received", (a.failed() ? a : b).message());
        assertEquals(0, new BigDecimal("20").compareTo(fx.qty(beans, store)), "10 on hand + 10 received, once");
        assertEquals(1, fx.movements(store, "STOCK_IN"));
        assertEquals("RECEIVED", fx.purchaseStatus(purchase.getId()));
        assertEquals("3.00", fx.productCost(beans), "weighted average applied once: (2x10 + 4x10) / 20");
    }

    @Test
    void twoDifferentPurchasesOfTheSameProductSerializeOnTheProductLock() throws Exception {
        Product beans = fx.product("Beans", "2");
        fx.stock(beans, store, "10");
        Purchase first = fx.purchase(store, beans, "10", "4");
        Purchase second = fx.purchase(store, beans, "20", "6");

        // The first holds its purchase row and the product row (which guards the shared cost); the second belongs to
        // a DIFFERENT purchase, so only the product lock can make it wait.
        Phase1Ops.Op a = receive(first);
        Phase1Ops.Op b = receive(second);
        Phase1Ops.raceBehindAPausedOp(a, b);

        assertFalse(a.failed(), String.valueOf(a.message()));
        assertFalse(b.failed(), String.valueOf(b.message()));
        assertEquals(0, new BigDecimal("40").compareTo(fx.qty(beans, store)), "10 + 10 + 20");
        BigDecimal cost = new BigDecimal(fx.productCost(beans));
        // (2x10 + 4x10 + 6x20) / 40 = 4.50, give or take the two roundings to cents
        assertTrue(cost.subtract(new BigDecimal("4.50")).abs().compareTo(new BigDecimal("0.02")) <= 0, cost.toPlainString());
    }
}
