package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Purchase;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.Supplier;
import com.kaknnea.pos.domain.User;
import java.math.BigDecimal;
import java.time.LocalDate;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.http.MediaType;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.annotation.Transactional;

/**
 * One product has ONE cost (the weighted average). Receiving goods folds the new unit cost into it, weighted by the
 * product's total on-hand quantity across ALL stores, not by the receiving store's own quantity: a store that holds none of
 * the product must not discard the cost basis of the units held elsewhere. Forward-only: only the cost after a receipt
 * changes; transfers never change cost, and earlier sales keep the cost frozen on their lines.
 *
 * <p>Both receive paths are covered: the legacy purchase ({@code /api/purchases/{id}/receive}) and the goods receipt
 * against a purchase order ({@code /api/goods-receipts}).
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class WeightedAverageCostIntegrationTest {

    private static final String[] BUYER = {"ROLE_CASHIER", "PERM_PURCHASE_MANAGE", "PERM_INV_TRANSFERS_VIEW", "PERM_INV_TRANSFERS_CREATE", "PERM_INV_TRANSFERS_COMPLETE", "PERM_INV_TRANSFERS_CANCEL", "PERM_INVENTORY_MANAGE"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;

    private Phase1Fixtures fx;
    private Store storeA;
    private Store storeB;
    private User buyer;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        storeA = fx.store("Cost A");
        storeB = fx.store("Cost B");
        buyer = fx.member("buyer", storeA, storeB);
    }

    private MvcResult call(MockHttpServletRequestBuilder b, String body) throws Exception {
        if (body != null) {
            b = b.contentType(MediaType.APPLICATION_JSON).content(body);
        }
        return mockMvc.perform(b.with(Phase1Fixtures.as(buyer, BUYER))).andReturn();
    }

    private void receiveLegacyPurchase(Store store, Product product, String qty, String unitCost) throws Exception {
        Purchase purchase = fx.purchase(store, product, qty, unitCost);
        MvcResult r = call(post("/api/purchases/{id}/receive", purchase.getId()), null);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
    }

    private BigDecimal cost(Product p) {
        return new BigDecimal(fx.productCost(p));
    }

    // ── the case from the review ────────────────────────────────────────────────

    @Test
    void receivingIntoAnEmptyStoreKeepsTheCostBasisOfStockHeldElsewhere() throws Exception {
        Product p = fx.product("Beans", "5.00");
        fx.stock(p, storeA, "100");

        receiveLegacyPurchase(storeB, p, "10", "8");

        // (5.00 x 100 + 8.00 x 10) / 110 = 5.27, not 8.00
        assertEquals(new BigDecimal("5.27"), cost(p));
        assertEquals(0, fx.qty(p, storeB).compareTo(new BigDecimal("10")));
    }

    @Test
    void theAverageUsesTheTotalOnHandAcrossStores_notTheReceivingStoresQuantity() throws Exception {
        Product p = fx.product("Rice", "5.00");
        fx.stock(p, storeA, "100");
        fx.stock(p, storeB, "50");

        receiveLegacyPurchase(storeA, p, "10", "8");

        // (5.00 x 150 + 8.00 x 10) / 160 = 5.1875 -> 5.19 (the receiving store alone would give 5.27)
        assertEquals(new BigDecimal("5.19"), cost(p));
    }

    @Test
    void aSingleStoreBehavesAsBefore() throws Exception {
        Product p = fx.product("Salt", "4.00");
        fx.stock(p, storeA, "10");

        receiveLegacyPurchase(storeA, p, "10", "6");

        assertEquals(new BigDecimal("5.00"), cost(p)); // (40 + 60) / 20
    }

    @Test
    void whenNothingIsOnHandAnywhereTheCostBecomesTheNewUnitCost() throws Exception {
        Product p = fx.product("Oil", "4.00");

        receiveLegacyPurchase(storeB, p, "10", "6");

        assertEquals(new BigDecimal("6.00"), cost(p));
    }

    @Test
    void negativeStockElsewhereIsNeverUsedAsAWeight() throws Exception {
        Product p = fx.product("Tea", "4.00");
        fx.stock(p, storeA, "-5"); // a legacy negative row

        receiveLegacyPurchase(storeB, p, "10", "8");

        // a negative quantity carries no cost basis: the cost is the new unit cost, not (4 x -5 + 80) / 5 = 12
        assertEquals(new BigDecimal("8.00"), cost(p));
    }

    // ── transfers never change cost ─────────────────────────────────────────────

    @Test
    void aTransferBetweenStoresDoesNotChangeTheCost() throws Exception {
        Product p = fx.product("Flour", "5.00");
        fx.stock(p, storeA, "100");

        MvcResult created = call(post("/api/inventory/transfers"),
                "{\"fromStoreId\":%d,\"toStoreId\":%d,\"lines\":[{\"productId\":%d,\"quantity\":40}]}"
                        .formatted(storeA.getId(), storeB.getId(), p.getId()));
        assertEquals(200, created.getResponse().getStatus(), created.getResponse().getContentAsString());
        long id = ((Number) JsonPath.read(created.getResponse().getContentAsString(), "$.id")).longValue();
        assertEquals(200, call(post("/api/inventory/transfers/{id}/complete", id), null).getResponse().getStatus());

        assertEquals(new BigDecimal("5.00"), cost(p));
        assertEquals(0, fx.qty(p, storeA).compareTo(new BigDecimal("60")));
        assertEquals(0, fx.qty(p, storeB).compareTo(new BigDecimal("40")));

        // and the average after a later receipt uses all 100 units wherever they are
        receiveLegacyPurchase(storeB, p, "10", "8");
        assertEquals(new BigDecimal("5.27"), cost(p));
    }

    // ── the goods-receipt path ──────────────────────────────────────────────────

    @Test
    void aGoodsReceiptIntoAnEmptyStoreAlsoKeepsTheCostBasisOfStockHeldElsewhere() throws Exception {
        Product p = fx.product("Sugar", "5.00");
        fx.stock(p, storeA, "100");
        Supplier supplier = fx.supplier();

        MvcResult po = call(post("/api/purchase-orders"), """
                { "supplierId": %d, "storeId": %d, "orderDeadline": "%s", "expectedArrival": "%s", "taxRate": 0,
                  "lines": [ { "productId": %d, "quantity": 10, "unitCost": 8 } ] }
                """.formatted(supplier.getId(), storeB.getId(), LocalDate.now().plusDays(1), LocalDate.now().plusDays(2), p.getId()));
        assertEquals(200, po.getResponse().getStatus(), po.getResponse().getContentAsString());
        String poJson = po.getResponse().getContentAsString();
        long poId = ((Number) JsonPath.read(poJson, "$.id")).longValue();
        long lineId = ((Number) JsonPath.read(poJson, "$.lines[0].id")).longValue();
        assertEquals(200, call(post("/api/purchase-orders/{id}/approve", poId), null).getResponse().getStatus());

        MvcResult grn = call(post("/api/goods-receipts"), """
                { "purchaseOrderId": %d, "storeId": %d,
                  "lines": [ { "purchaseOrderLineId": %d, "productId": %d, "quantity": 10, "unitCost": 8 } ] }
                """.formatted(poId, storeB.getId(), lineId, p.getId()));
        assertEquals(200, grn.getResponse().getStatus(), grn.getResponse().getContentAsString());

        assertEquals(new BigDecimal("5.27"), cost(p));
    }
}
