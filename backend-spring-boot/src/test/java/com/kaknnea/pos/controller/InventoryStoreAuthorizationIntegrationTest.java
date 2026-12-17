package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StoreRepository;
import jakarta.persistence.EntityManager;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.test.context.support.WithMockUser;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.annotation.Transactional;

/**
 * Inventory P2C-3A: a client-supplied storeId is a request, not proof. The caller's trusted store is the store of the
 * register its device is bound to; naming any other store - or having no trusted store - is a 403 before anything is
 * read or written. A missing store is a 400, never "store 1".
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
@WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_INVENTORY_MANAGE", "PERM_COST_VIEW"})
class InventoryStoreAuthorizationIntegrationTest {

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager em;
    @Autowired private StoreRepository storeRepository;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private StockItemRepository stockItemRepository;
    @Autowired private DeviceRepository deviceRepository;
    @Autowired private RegisterRepository registerRepository;

    private StoreTerminals terminals;
    private Store storeA;
    private Store storeB;
    private Product product;
    private String terminalA;
    private String terminalB;

    @BeforeEach
    void setUp() {
        terminals = new StoreTerminals(deviceRepository, registerRepository, storeRepository);
        storeA = newStore("Auth A");
        storeB = newStore("Auth B");
        Category c = new Category();
        c.setNameEn("Auth");
        c.setNameKm("Auth");
        c.setActive(true);
        c = categoryRepository.save(c);
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("AUTH-" + sfx);
        p.setBarcode("AUTHBC-" + sfx);
        p.setNameEn("Item " + sfx);
        p.setNameKm("Item");
        p.setPrice(new BigDecimal("50"));
        p.setCost(new BigDecimal("20"));
        p.setTaxEnabled(false);
        p.setTaxRate(0);
        p.setActive(true);
        p.setSellable(true);
        p.setTrackInventory(true);
        p.setCategory(c);
        product = productRepository.saveAndFlush(p);
        stockRow(storeA, "10");
        stockRow(storeB, "20");
        terminalA = terminals.forStore(storeA.getId());
        terminalB = terminals.forStore(storeB.getId());
    }

    // ── fixtures ────────────────────────────────────────────────────────

    private Store newStore(String name) {
        Store s = new Store();
        s.setName(name + " " + UUID.randomUUID().toString().substring(0, 6));
        return storeRepository.saveAndFlush(s);
    }

    private void stockRow(Store s, String qty) {
        StockItem item = new StockItem();
        item.setProduct(product);
        item.setStore(s);
        item.setQuantity(new BigDecimal(qty));
        item.setLowStockThreshold(BigDecimal.ZERO);
        stockItemRepository.saveAndFlush(item);
    }

    private double stock(Store s) {
        em.flush();
        em.clear();
        return ((Number) em.createNativeQuery("select quantity from stock_items where product_id = ?1 and store_id = ?2")
                .setParameter(1, product.getId()).setParameter(2, s.getId()).getSingleResult()).doubleValue();
    }

    private int count(String sql, Object... params) {
        em.flush();
        var q = em.createNativeQuery(sql);
        for (int i = 0; i < params.length; i++) {
            q.setParameter(i + 1, params[i]);
        }
        return ((Number) q.getSingleResult()).intValue();
    }

    private int movements(Store s) {
        return count("select count(*) from stock_movements where product_id = ?1 and store_id = ?2", product.getId(), s.getId());
    }

    private int snapshotLines(Store s) {
        return count("select count(*) from inventory_snapshots where product_id = ?1 and store_id = ?2", product.getId(), s.getId());
    }

    private static MockHttpServletRequestBuilder withTerminal(MockHttpServletRequestBuilder b, String terminal) {
        return terminal == null ? b : b.header(StoreTerminals.HEADER, terminal);
    }

    private int send(MockHttpServletRequestBuilder builder, String terminal) throws Exception {
        return mockMvc.perform(withTerminal(builder, terminal)).andReturn().getResponse().getStatus();
    }

    private static MockHttpServletRequestBuilder json(MockHttpServletRequestBuilder b, String body) {
        return b.contentType(MediaType.APPLICATION_JSON).content(body);
    }

    // ── one lambda-free description of every protected endpoint ─────────

    private record Call(String name, MockHttpServletRequestBuilder builder) {}

    private List<Call> reads(Long storeId, LocalDate date) {
        String s = storeId == null ? null : storeId.toString();
        return List.of(
                new Call("GET stocks", storeId == null ? get("/api/inventory/stocks") : get("/api/inventory/stocks").param("storeId", s)),
                new Call("GET valuation", storeId == null ? get("/api/inventory/valuation") : get("/api/inventory/valuation").param("storeId", s)),
                new Call("GET movements", storeId == null ? get("/api/inventory/movements") : get("/api/inventory/movements").param("storeId", s)),
                new Call("GET counts", storeId == null ? get("/api/inventory/counts").param("date", date.toString())
                        : get("/api/inventory/counts").param("date", date.toString()).param("storeId", s)));
    }

    private List<Call> writes(Store store, LocalDate date, long snapshotLineId) {
        long id = store.getId();
        return List.of(
                new Call("POST snapshot", post("/api/inventory/snapshots").param("date", date.toString()).param("storeId", "" + id)),
                new Call("POST count entry", json(post("/api/inventory/counts/entry"),
                        "{ \"snapshotDate\": \"%s\", \"storeId\": %d, \"snapshotId\": %d, \"countedQuantity\": 4 }".formatted(date, id, snapshotLineId))),
                new Call("POST count post", json(post("/api/inventory/counts/post"),
                        "{ \"snapshotDate\": \"%s\", \"storeId\": %d }".formatted(date, id))),
                new Call("POST stocks/in", json(post("/api/inventory/stocks/in"),
                        "{ \"productId\": %d, \"storeId\": %d, \"quantity\": 5 }".formatted(product.getId(), id))),
                new Call("POST stock-in alias", json(post("/api/inventory/stock-in"),
                        "{ \"productId\": %d, \"storeId\": %d, \"quantity\": 5 }".formatted(product.getId(), id))),
                new Call("POST stocks/adjust", json(post("/api/inventory/stocks/adjust"),
                        "{ \"productId\": %d, \"storeId\": %d, \"quantity\": 1 }".formatted(product.getId(), id))),
                new Call("POST adjust alias", json(post("/api/inventory/adjust"),
                        "{ \"productId\": %d, \"storeId\": %d, \"quantity\": 1 }".formatted(product.getId(), id))));
    }

    /** A real count line in store B (made legitimately with B's own terminal) for the count-entry / post attempts. */
    private long lineInStoreB(LocalDate date) throws Exception {
        assertEquals(200, send(post("/api/inventory/snapshots").param("date", date.toString()).param("storeId", "" + storeB.getId()), terminalB));
        em.flush();
        return ((Number) em.createNativeQuery("select id from inventory_snapshots where product_id = ?1 and store_id = ?2 and snapshot_date = ?3")
                .setParameter(1, product.getId()).setParameter(2, storeB.getId()).setParameter(3, date).getSingleResult()).longValue();
    }

    // ── A / B: a device may use its own store ───────────────────────────

    @Test
    void aDeviceBoundToStoreAUsesStoreAEverywhere() throws Exception {
        LocalDate date = LocalDate.of(2050, 1, 1);
        for (Call c : reads(storeA.getId(), date)) {
            assertEquals(200, send(c.builder(), terminalA), c.name());
        }
        assertEquals(200, send(post("/api/inventory/snapshots").param("date", date.toString()).param("storeId", "" + storeA.getId()), terminalA));
        em.flush();
        long lineId = ((Number) em.createNativeQuery("select id from inventory_snapshots where product_id = ?1 and store_id = ?2 and snapshot_date = ?3")
                .setParameter(1, product.getId()).setParameter(2, storeA.getId()).setParameter(3, date).getSingleResult()).longValue();
        for (Call c : writes(storeA, date, lineId)) {
            if (c.name().equals("POST snapshot")) continue; // already made above (a second one is a business 400)
            if (c.name().equals("POST count post")) continue; // posted last, below
            assertEquals(200, send(c.builder(), terminalA), c.name());
        }
        assertEquals(200, send(json(post("/api/inventory/counts/post"), "{ \"snapshotDate\": \"%s\", \"storeId\": %d }".formatted(date, storeA.getId())), terminalA));
        assertTrue(stock(storeA) != 10, "store A's own stock was changed by its own terminal");
        assertEquals(20, stock(storeB), 0.001, "store B untouched");
    }

    @Test
    void aDeviceBoundToStoreBUsesStoreB() throws Exception {
        LocalDate date = LocalDate.of(2050, 1, 2);
        for (Call c : reads(storeB.getId(), date)) {
            assertEquals(200, send(c.builder(), terminalB), c.name());
        }
        lineInStoreB(date);
        assertEquals(200, send(json(post("/api/inventory/stocks/in"),
                "{ \"productId\": %d, \"storeId\": %d, \"quantity\": 5 }".formatted(product.getId(), storeB.getId())), terminalB));
        assertEquals(25, stock(storeB), 0.001);
        assertEquals(10, stock(storeA), 0.001);
    }

    // ── C / E / F / G: nothing crosses into another store ───────────────

    @Test
    void aDeviceBoundToStoreANeverReadsOrWritesStoreB() throws Exception {
        LocalDate date = LocalDate.of(2050, 1, 3);
        long lineInB = lineInStoreB(date);
        int movementsB = movements(storeB);
        int linesB = snapshotLines(storeB);

        List<Call> attempts = new java.util.ArrayList<>(reads(storeB.getId(), date));
        attempts.addAll(writes(storeB, date, lineInB));
        for (Call c : attempts) {
            assertEquals(403, send(c.builder(), terminalA), c.name() + " with a store-A terminal naming store B");
        }

        assertEquals(20, stock(storeB), 0.001, "no stock change");
        assertEquals(movementsB, movements(storeB), "no movement created");
        assertEquals(linesB, snapshotLines(storeB), "no snapshot created");
        assertEquals("SNAPSHOT", em.createNativeQuery("select count_status from inventory_snapshots where id = ?1")
                .setParameter(1, lineInB).getSingleResult(), "count line untouched (not counted, not posted)");
        assertEquals(10, stock(storeA), 0.001);
    }

    // ── D: a missing store is a 400 without a trusted store, never store 1 ─
    // (with a bound device the single-store fallback applies: see StoreFallbackAllEndpointsIntegrationTest)

    @Test
    void aMissingStoreWithNoTrustedStoreIsRejectedOnEveryRead_neverReplacedByStoreOne() throws Exception {
        for (Call c : reads(null, LocalDate.of(2050, 1, 4))) {
            assertEquals(400, send(c.builder(), null), c.name() + " without a store");
        }
        assertEquals(400, send(post("/api/inventory/snapshots").param("date", "2050-01-04"), null));
        assertEquals(0, snapshotLines(storeA));
    }

    @Test
    void aMissingStoreWithNoTrustedStoreOnAWriteIsRejectedToo() throws Exception {
        assertEquals(400, send(json(post("/api/inventory/counts/post"), "{ \"snapshotDate\": \"2050-01-05\" }"), null));
        assertEquals(400, send(json(post("/api/inventory/stocks/in"), "{ \"productId\": %d, \"quantity\": 5 }".formatted(product.getId())), null));
        assertEquals(10, stock(storeA), 0.001);
    }

    // ── G: an unknown store is never a success ──────────────────────────

    @Test
    void anUnknownStoreIsRefusedAndNothingChanges() throws Exception {
        long nowhere = 999_999_999L;
        for (Call c : reads(nowhere, LocalDate.of(2050, 1, 6))) {
            int status = send(c.builder(), terminalA);
            assertTrue(status >= 400 && status < 500, c.name() + " -> " + status);
        }
        int status = send(json(post("/api/inventory/stocks/in"),
                "{ \"productId\": %d, \"storeId\": %d, \"quantity\": 5 }".formatted(product.getId(), nowhere)), terminalA);
        assertTrue(status >= 400 && status < 500);
        assertEquals(10, stock(storeA), 0.001);
        assertEquals(20, stock(storeB), 0.001);
    }

    // ── callers with no trusted store ───────────────────────────────────

    @Test
    void aCallerWithoutADeviceHasNoTrustedStore() throws Exception {
        LocalDate date = LocalDate.of(2050, 1, 7);
        List<Call> all = new java.util.ArrayList<>(reads(storeA.getId(), date));
        all.addAll(writes(storeA, date, 1L));
        for (Call c : all) {
            assertEquals(403, send(c.builder(), null), c.name() + " with no terminal");
        }
        assertEquals(10, stock(storeA), 0.001);
        assertEquals(0, movements(storeA));
    }

    @Test
    void anUnboundDeviceHasNoTrustedStore_andNeitherDoesARegisterHeader() throws Exception {
        String unbound = terminals.unbound();
        assertEquals(403, send(get("/api/inventory/stocks").param("storeId", "" + storeA.getId()), unbound));
        // a register named in a header by a caller that is not bound to it proves nothing
        long registerOfA = registerRepository.findAll().stream()
                .filter(r -> r.getStore().getId().equals(storeA.getId())).findFirst().orElseThrow().getId();
        assertEquals(403, send(get("/api/inventory/stocks").param("storeId", "" + storeA.getId())
                .header("X-Register-Id", registerOfA), null));
        assertEquals(403, send(get("/api/inventory/stocks").param("storeId", "" + storeA.getId())
                .header("X-Register-Id", registerOfA), unbound));
    }

    @Test
    void aDeviceBoundToAnInactiveRegisterHasNoTrustedStore() throws Exception {
        String t = terminals.boundToInactiveRegister(storeA.getId());
        assertEquals(403, send(get("/api/inventory/stocks").param("storeId", "" + storeA.getId()), t));
    }
}
