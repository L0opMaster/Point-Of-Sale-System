package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.ProductionRecipe;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.Supplier;
import com.kaknnea.pos.domain.User;
import java.time.LocalDate;
import java.util.function.Function;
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
 * One rule, many endpoints (StoreAccessService#requireStoreAccessOrDefault): when a request leaves the store out, the
 * caller's single permitted store is used; none or several is a 400 that says so; a store that IS sent is authorized as
 * before (403 when the caller may not use it) and is never replaced by the caller's own store.
 *
 * Covered: stock-in, GET stocks / valuation / movements / counts, snapshots, count entry, count post, transfers,
 * legacy purchases and production (create order, check availability). Stock adjust has its own class.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class StoreFallbackAllEndpointsIntegrationTest {

    private static final String[] ALL = {"ROLE_CASHIER", "PERM_INVENTORY_MANAGE", "PERM_INV_TRANSFERS_VIEW", "PERM_INV_TRANSFERS_CREATE", "PERM_INV_TRANSFERS_COMPLETE", "PERM_INV_TRANSFERS_CANCEL", "PERM_PURCHASE_MANAGE", "PERM_COST_VIEW"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;

    private Phase1Fixtures fx;
    private Store storeA;
    private Store storeB;
    private Product product;
    private Product component;
    private Product output;
    private ProductionRecipe recipe;
    private Supplier supplier;
    private User one;   // member of A only
    private User two;   // member of A and B
    private User none;  // no membership

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        storeA = fx.store("Fb A");
        storeB = fx.store("Fb B");
        product = fx.product("Fallback item", "2");
        fx.stock(product, storeA, "10");
        fx.stock(product, storeB, "20");
        component = fx.product("Fallback flour", "2");
        output = fx.product("Fallback bread", "0");
        fx.stock(component, storeA, "20");
        fx.stock(component, storeB, "20");
        recipe = fx.recipe(output, "10", component, "5");
        supplier = fx.supplier();
        one = fx.member("one", storeA);
        two = fx.member("two", storeA, storeB);
        none = fx.user("none");
    }

    // ── helpers ─────────────────────────────────────────────────────────

    private MvcResult call(MockHttpServletRequestBuilder b, User who) throws Exception {
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, ALL))).andReturn();
    }

    private static MockHttpServletRequestBuilder json(MockHttpServletRequestBuilder b, String body) {
        return b.contentType(MediaType.APPLICATION_JSON).content(body);
    }

    private static String store(Long id) {
        return id == null ? "" : "\"storeId\": " + id + ", ";
    }

    private String message(MvcResult r) throws Exception {
        return JsonPath.read(r.getResponse().getContentAsString(), "$.message");
    }

    private void assertSeveral(MvcResult r) throws Exception {
        assertEquals(400, r.getResponse().getStatus());
        assertTrue(message(r).contains("several stores") && message(r).contains("storeId"), message(r));
    }

    private void assertNoStore(MvcResult r) throws Exception {
        assertEquals(400, r.getResponse().getStatus());
        assertTrue(message(r).contains("no assigned store"), message(r));
    }

    /**
     * The four scenarios plus "sent but not granted" for one endpoint. {@code build} makes the request for a store id (null =
     * leave it out); {@code effect} reads what the request must have changed in a store (movements for writes, rows for reads
     * are checked by the status alone).
     */
    private void scenarios(Function<Long, MockHttpServletRequestBuilder> build, Runnable assertNothingChanged) throws Exception {
        // missing + several, missing + none: 400 with a clear message, nothing changed
        assertSeveral(call(build.apply(null), two));
        assertNoStore(call(build.apply(null), none));
        assertNothingChanged.run();
        // sent but not granted: still 403, never replaced by the caller's own store
        assertEquals(403, call(build.apply(storeB.getId()), one).getResponse().getStatus());
        assertNothingChanged.run();
    }

    // ── stock in ────────────────────────────────────────────────────────

    private MockHttpServletRequestBuilder stockIn(Long storeId) {
        return json(post("/api/inventory/stocks/in"), "{ \"productId\": %d, %s\"quantity\": 1 }".formatted(product.getId(), store(storeId)));
    }

    @Test
    void stockIn_givenMissingWithOneSeveralNone() throws Exception {
        scenarios(this::stockIn, () -> assertEquals(0, fx.movements(storeA) + fx.movements(storeB)));
        assertEquals(200, call(stockIn(storeB.getId()), two).getResponse().getStatus());
        assertEquals(0, fx.qty(product, storeB).compareTo(new java.math.BigDecimal("21")));
        assertEquals(200, call(stockIn(null), one).getResponse().getStatus());
        assertEquals(0, fx.qty(product, storeA).compareTo(new java.math.BigDecimal("11")));
        assertEquals(0, fx.qty(product, storeB).compareTo(new java.math.BigDecimal("21")), "B untouched by A's fallback");
    }

    // ── reads ───────────────────────────────────────────────────────────

    private MockHttpServletRequestBuilder read(String path, Long storeId) {
        MockHttpServletRequestBuilder b = get(path);
        if (path.endsWith("/counts")) {
            b = b.param("date", LocalDate.of(2052, 1, 1).toString());
        }
        return storeId == null ? b : b.param("storeId", "" + storeId);
    }

    @Test
    void reads_givenMissingWithOneSeveralNone() throws Exception {
        for (String path : new String[] {"/api/inventory/stocks", "/api/inventory/valuation", "/api/inventory/movements", "/api/inventory/counts"}) {
            scenarios(id -> read(path, id), () -> { });
            assertEquals(200, call(read(path, storeB.getId()), two).getResponse().getStatus(), path + " given");
            assertEquals(200, call(read(path, null), one).getResponse().getStatus(), path + " missing, one store");
        }
        // the fallback reads the caller's store, not all stores: store A holds only the product's A row
        MvcResult r = call(read("/api/inventory/stocks", null), one);
        java.util.List<Integer> storeIds = JsonPath.read(r.getResponse().getContentAsString(), "$[*].storeId");
        assertTrue(storeIds.stream().allMatch(i -> i.longValue() == storeA.getId()), storeIds.toString());
    }

    // ── snapshots and counts ────────────────────────────────────────────

    @Test
    void snapshot_givenMissingWithOneSeveralNone() throws Exception {
        LocalDate d = LocalDate.of(2052, 2, 1);
        scenarios(id -> id == null ? post("/api/inventory/snapshots").param("date", d.toString())
                : post("/api/inventory/snapshots").param("date", d.toString()).param("storeId", "" + id),
                () -> assertEquals(0, fx.count("select count(*) from inventory_snapshots where snapshot_date = ?", d)));
        assertEquals(200, call(post("/api/inventory/snapshots").param("date", d.toString()), one).getResponse().getStatus());
        assertEquals(1, fx.count("select count(*) from inventory_snapshots where snapshot_date = ? and store_id = ? and product_id = " + product.getId(), d, storeA.getId()));
        assertEquals(0, fx.count("select count(*) from inventory_snapshots where snapshot_date = ? and store_id = ? and product_id = " + product.getId(), d, storeB.getId()));
        assertEquals(200, call(post("/api/inventory/snapshots").param("date", d.toString()).param("storeId", "" + storeB.getId()), two).getResponse().getStatus());
        assertEquals(1, fx.count("select count(*) from inventory_snapshots where snapshot_date = ? and store_id = ? and product_id = " + product.getId(), d, storeB.getId()));
    }

    @Test
    void countEntryAndPost_givenMissingWithOneSeveralNone() throws Exception {
        LocalDate d = LocalDate.of(2052, 3, 1);
        assertEquals(200, call(post("/api/inventory/snapshots").param("date", d.toString()).param("storeId", "" + storeA.getId()), one).getResponse().getStatus());
        long line = fx.count("select id from inventory_snapshots where snapshot_date = ? and store_id = ? and product_id = ?", d, storeA.getId(), product.getId());

        java.util.function.Function<Long, MockHttpServletRequestBuilder> entry = id -> json(post("/api/inventory/counts/entry"),
                "{ \"snapshotDate\": \"%s\", %s\"snapshotId\": %d, \"countedQuantity\": 7 }".formatted(d, store(id), line));
        java.util.function.Function<Long, MockHttpServletRequestBuilder> postCount = id -> json(post("/api/inventory/counts/post"),
                "{ \"snapshotDate\": \"%s\"%s }".formatted(d, id == null ? "" : ", \"storeId\": " + id));

        for (java.util.function.Function<Long, MockHttpServletRequestBuilder> f : java.util.List.of(entry, postCount)) {
            assertSeveral(call(f.apply(null), two));
            assertNoStore(call(f.apply(null), none));
            assertEquals(403, call(f.apply(storeB.getId()), one).getResponse().getStatus());
        }
        assertEquals(200, call(entry.apply(null), one).getResponse().getStatus());
        assertEquals(200, call(postCount.apply(null), one).getResponse().getStatus());
        assertEquals(0, fx.qty(product, storeA).compareTo(new java.math.BigDecimal("7")), "the count posted to the caller's store");
        assertEquals(0, fx.qty(product, storeB).compareTo(new java.math.BigDecimal("20")));
    }

    // ── transfers ───────────────────────────────────────────────────────

    private MockHttpServletRequestBuilder transfer(Long fromStoreId, Long toStoreId) {
        return json(post("/api/inventory/transfers"), "{ %s\"toStoreId\": %d, \"lines\": [ { \"productId\": %d, \"quantity\": 1 } ] }"
                .formatted(fromStoreId == null ? "" : "\"fromStoreId\": " + fromStoreId + ", ", toStoreId, product.getId()));
    }

    @Test
    void transferSource_givenMissingWithOneSeveralNone() throws Exception {
        scenarios(id -> transfer(id, id != null && id.equals(storeB.getId()) ? storeA.getId() : storeB.getId()),
                () -> assertEquals(0, fx.count("select count(*) from stock_transfers where from_store_id in (?, ?)", storeA.getId(), storeB.getId())));
        // given: the source that was named is used
        assertEquals(200, call(transfer(storeB.getId(), storeA.getId()), two).getResponse().getStatus());
        assertEquals(1, fx.count("select count(*) from stock_transfers where from_store_id = ? and to_store_id = ?", storeB.getId(), storeA.getId()));
        // missing + one store: that store is the source
        assertEquals(200, call(transfer(null, storeB.getId()), one).getResponse().getStatus());
        assertEquals(1, fx.count("select count(*) from stock_transfers where from_store_id = ? and to_store_id = ?", storeA.getId(), storeB.getId()));
    }

    // ── purchases ───────────────────────────────────────────────────────

    private MockHttpServletRequestBuilder purchase(Long storeId) {
        return json(post("/api/purchases"), "{ \"supplierId\": %d, %s\"lines\": [ { \"productId\": %d, \"quantity\": 2, \"unitCost\": 3 } ] }"
                .formatted(supplier.getId(), store(storeId), product.getId()));
    }

    @Test
    void purchase_givenMissingWithOneSeveralNone() throws Exception {
        scenarios(this::purchase, () -> assertEquals(0, fx.count("select count(*) from purchases where supplier_id = ?", supplier.getId())));
        assertEquals(200, call(purchase(storeB.getId()), two).getResponse().getStatus());
        assertEquals(1, fx.count("select count(*) from purchases where supplier_id = ? and store_id = ?", supplier.getId(), storeB.getId()));
        assertEquals(200, call(purchase(null), one).getResponse().getStatus());
        assertEquals(1, fx.count("select count(*) from purchases where supplier_id = ? and store_id = ?", supplier.getId(), storeA.getId()));
    }

    // ── production ──────────────────────────────────────────────────────

    private MockHttpServletRequestBuilder order(Long storeId) {
        return json(post("/api/production/orders"), "{ \"recipeId\": %d, %s\"plannedQuantity\": 10 }".formatted(recipe.getId(), store(storeId)));
    }

    private MockHttpServletRequestBuilder availability(Long storeId) {
        return json(post("/api/production/orders/check-availability"),
                "{ \"recipeId\": %d, %s\"producedQuantity\": 10 }".formatted(recipe.getId(), store(storeId)));
    }

    @Test
    void productionOrderAndAvailability_givenMissingWithOneSeveralNone() throws Exception {
        scenarios(this::order, () -> assertEquals(0, fx.count("select count(*) from production_orders where store_id in (?, ?)", storeA.getId(), storeB.getId())));
        scenarios(this::availability, () -> { });
        assertEquals(200, call(order(storeB.getId()), two).getResponse().getStatus());
        assertEquals(200, call(order(null), one).getResponse().getStatus());
        assertEquals(1, fx.count("select count(*) from production_orders where store_id = ?", storeA.getId()));
        assertEquals(1, fx.count("select count(*) from production_orders where store_id = ?", storeB.getId()));
        assertEquals(200, call(availability(storeB.getId()), two).getResponse().getStatus());
        assertEquals(200, call(availability(null), one).getResponse().getStatus());
    }

    // ── a bound device keeps its register's store ───────────────────────

    @Test
    void aBoundDeviceWithAMissingStoreUsesItsRegistersStore() throws Exception {
        StoreTerminals terminals = new StoreTerminals(ctx.getBean(com.kaknnea.pos.repository.DeviceRepository.class),
                ctx.getBean(com.kaknnea.pos.repository.RegisterRepository.class), ctx.getBean(com.kaknnea.pos.repository.StoreRepository.class));
        String terminalB = terminals.forStore(storeB.getId());
        // 'two' is a member of both stores, but a bound device is limited to its register's store
        assertEquals(200, mockMvc.perform(stockIn(null).header(StoreTerminals.HEADER, terminalB).with(Phase1Fixtures.as(two, ALL)))
                .andReturn().getResponse().getStatus());
        assertEquals(0, fx.qty(product, storeB).compareTo(new java.math.BigDecimal("21")));
        assertEquals(0, fx.qty(product, storeA).compareTo(new java.math.BigDecimal("10")));
    }
}
