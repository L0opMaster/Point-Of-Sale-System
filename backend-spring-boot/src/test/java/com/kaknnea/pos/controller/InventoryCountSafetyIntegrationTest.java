package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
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
import org.springframework.transaction.annotation.Transactional;

/** Inventory P2A: a posted count line is final, and a count is always started for an explicit store. */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
@WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_INVENTORY_MANAGE"})
class InventoryCountSafetyIntegrationTest {

    // Store-scoped inventory trusts only a device bound to a register of that store (P2C-3A): these tests act as
    // the terminal of the store they use.
    @Autowired private com.kaknnea.pos.repository.DeviceRepository terminalDevices;
    @Autowired private com.kaknnea.pos.repository.RegisterRepository terminalRegisters;
    @Autowired private com.kaknnea.pos.repository.StoreRepository terminalStores;
    private StoreTerminals terminalSupport;

    private String terminal(long storeId) {
        if (terminalSupport == null) {
            terminalSupport = new StoreTerminals(terminalDevices, terminalRegisters, terminalStores);
        }
        return terminalSupport.forStore(storeId);
    }

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager em;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private StoreRepository storeRepository;
    @Autowired private StockItemRepository stockItemRepository;

    private Store store;
    private Product product;

    @BeforeEach
    void setUp() {
        Category c = new Category();
        c.setNameEn("P2A");
        c.setNameKm("P2A");
        c.setActive(true);
        c = categoryRepository.save(c);
        Store s = new Store();
        s.setName("P2A store " + UUID.randomUUID().toString().substring(0, 6));
        store = storeRepository.saveAndFlush(s);
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("P2A-" + sfx);
        p.setBarcode("P2ABC-" + sfx);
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
        StockItem item = new StockItem();
        item.setProduct(product);
        item.setStore(store);
        item.setQuantity(new BigDecimal("10"));
        item.setLowStockThreshold(BigDecimal.ZERO);
        stockItemRepository.saveAndFlush(item);
    }

    private int snapshot(LocalDate date, Store s) throws Exception {
        var req = post("/api/inventory/snapshots").param("date", date.toString());
        if (s != null) {
            req = req.param("storeId", s.getId().toString()).header(StoreTerminals.HEADER, terminal(s.getId()));
        }
        return mockMvc.perform(req).andReturn().getResponse().getStatus();
    }

    private long snapshotId(LocalDate date) throws Exception {
        String json = mockMvc.perform(get("/api/inventory/counts").header(StoreTerminals.HEADER, terminal(store.getId())).param("date", date.toString())
                        .param("storeId", store.getId().toString()))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        List<Number> ids = JsonPath.read(json, "$[?(@.productId == " + product.getId() + ")].snapshotId");
        return ids.get(0).longValue();
    }

    private int entry(long snapshotId, LocalDate date, String counted) throws Exception {
        return mockMvc.perform(post("/api/inventory/counts/entry").header(StoreTerminals.HEADER, terminal(store.getId())).contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"snapshotDate\": \"%s\", \"storeId\": %d, \"snapshotId\": %d, \"countedQuantity\": %s }"
                                .formatted(date, store.getId(), snapshotId, counted)))
                .andReturn().getResponse().getStatus();
    }

    private int postCount(LocalDate date) throws Exception {
        return mockMvc.perform(post("/api/inventory/counts/post").header(StoreTerminals.HEADER, terminal(store.getId())).contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"snapshotDate\": \"%s\", \"storeId\": %d }".formatted(date, store.getId())))
                .andReturn().getResponse().getStatus();
    }

    private Object[] line(long snapshotId) {
        em.flush();
        em.clear();
        return (Object[]) em.createNativeQuery(
                "select count_status, counted_quantity, variance_quantity, posted_at from inventory_snapshots where id = ?1")
                .setParameter(1, snapshotId).getSingleResult();
    }

    private double stock() {
        em.flush();
        em.clear();
        return ((Number) em.createNativeQuery("select quantity from stock_items where product_id = ?1 and store_id = ?2")
                .setParameter(1, product.getId()).setParameter(2, store.getId()).getSingleResult()).doubleValue();
    }

    // ── Bug 1 ───────────────────────────────────────────────────────────

    @Test
    void aPostedCountLineCannotBeEditedAgain() throws Exception {
        LocalDate date = LocalDate.of(2041, 3, 5);
        assertEquals(200, snapshot(date, store));
        long id = snapshotId(date);
        assertEquals("SNAPSHOT", line(id)[0]);

        assertEquals(200, entry(id, date, "8"));
        assertEquals("COUNTED", line(id)[0]);
        assertEquals(200, postCount(date));
        Object[] posted = line(id);
        assertEquals("POSTED", posted[0]);
        assertNotNull(posted[3]);
        assertEquals(8, stock(), 0.001);

        assertEquals(400, entry(id, date, "3"), "a posted line is final");

        Object[] after = line(id);
        assertEquals("POSTED", after[0]);
        assertEquals(((Number) posted[1]).doubleValue(), ((Number) after[1]).doubleValue(), 0.001, "counted quantity unchanged");
        assertEquals(((Number) posted[2]).doubleValue(), ((Number) after[2]).doubleValue(), 0.001, "variance unchanged");
        assertEquals(posted[3], after[3], "posted_at unchanged");
        assertEquals(8, stock(), 0.001, "stock unchanged");
    }

    @Test
    void theNormalWorkflowStillWorks_andACountedLineCanBeCorrectedBeforePosting() throws Exception {
        LocalDate date = LocalDate.of(2041, 3, 6);
        assertEquals(200, snapshot(date, store));
        long id = snapshotId(date);
        assertEquals(200, entry(id, date, "6"));
        assertEquals(200, entry(id, date, "9"), "COUNTED lines can still be re-entered");
        assertEquals(200, postCount(date));
        Object[] posted = line(id);
        assertEquals("POSTED", posted[0]);
        assertEquals(9, ((Number) posted[1]).doubleValue(), 0.001);
        assertEquals(-1, ((Number) posted[2]).doubleValue(), 0.001);
        assertEquals(9, stock(), 0.001);
        assertEquals(200, postCount(date), "posting again is harmless");
        assertEquals(9, stock(), 0.001);
        em.flush();
        assertEquals(1, ((Number) em.createNativeQuery(
                "select count(*) from stock_movements where product_id = ?1 and movement_type = 'COUNT'")
                .setParameter(1, product.getId()).getSingleResult()).intValue());
    }

    // ── Bug 3 ───────────────────────────────────────────────────────────

    @Test
    void startingACountWithoutAStoreIsRejected_andCreatesNothing() throws Exception {
        LocalDate date = LocalDate.of(2041, 3, 7);
        int result = snapshot(date, null);
        assertTrue(result >= 400 && result < 500, "got " + result);
        em.flush();
        assertEquals(0, ((Number) em.createNativeQuery("select count(*) from inventory_snapshots where snapshot_date = ?1")
                .setParameter(1, date).getSingleResult()).intValue());
        assertEquals(10, stock(), 0.001);

        assertEquals(200, snapshot(date, store), "an explicit store still works");
        em.flush();
        assertEquals(1, ((Number) em.createNativeQuery(
                "select count(*) from inventory_snapshots where snapshot_date = ?1 and store_id = ?2")
                .setParameter(1, date).setParameter(2, store.getId()).getSingleResult()).intValue());
    }
}
