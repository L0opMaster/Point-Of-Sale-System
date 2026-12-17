package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UserRepository;
import jakarta.persistence.EntityManager;
import java.math.BigDecimal;
import java.time.LocalDate;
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

/**
 * Inventory P1: stock-in validation, adjustment/count safety and explicit store resolution (stock-in, adjust, count,
 * sale deduction, refund restoration). Every test creates two or more stores of its own, so the "first store" is
 * never the right answer by accident.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
@WithMockUser(
        username = InventoryP1SafetyIntegrationTest.CASHIER,
        authorities = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_POS_REFUND", "PERM_INVENTORY_MANAGE", "PERM_REPORTS_VIEW"})
class InventoryP1SafetyIntegrationTest {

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

    static final String CASHIER = "cashier@kaknnea.local";
    private static final String APPROVAL = ", \"managerEmail\": \"manager@kaknnea.local\", \"managerPassword\": \"Password123!\"";

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager em;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private StoreRepository storeRepository;
    @Autowired private StockItemRepository stockItemRepository;
    @Autowired private UserRepository userRepository;
    @Autowired private ShiftRepository shiftRepository;
    @Autowired private BusinessSettingsRepository businessSettingsRepository;

    private Category category;
    private Store storeA;
    private Store storeB;

    @BeforeEach
    void setUp() {
        BusinessSettings settings = businessSettingsRepository.findFirstByOrderByIdAsc().orElseGet(BusinessSettings::new);
        if (settings.getId() == null) {
            settings.setBusinessName("P1 Shop");
            settings.setCurrency("USD");
            settings.setTaxRate(0);
        }
        settings.setTaxEnabled(true);
        settings.setRequireShiftForSales(true);
        settings.setLoyaltyEnabled(false);
        businessSettingsRepository.saveAndFlush(settings);
        category = new Category();
        category.setNameEn("P1");
        category.setNameKm("P1");
        category.setActive(true);
        category = categoryRepository.save(category);
        storeA = newStore("P1 Store A");
        storeB = newStore("P1 Store B");
    }

    // ── fixtures ────────────────────────────────────────────────────────

    private Store newStore(String name) {
        Store s = new Store();
        s.setName(name + " " + UUID.randomUUID().toString().substring(0, 6));
        return storeRepository.saveAndFlush(s);
    }

    private Product product(boolean tracked) {
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("P1-" + sfx);
        p.setBarcode("P1BC-" + sfx);
        p.setNameEn("Item " + sfx);
        p.setNameKm("Item");
        p.setPrice(new BigDecimal("100"));
        p.setCost(new BigDecimal("40"));
        p.setTaxEnabled(false);
        p.setTaxRate(0);
        p.setActive(true);
        p.setSellable(true);
        p.setTrackInventory(tracked);
        p.setCategory(category);
        return productRepository.saveAndFlush(p);
    }

    private void seedStock(Product p, Store s, String qty) {
        StockItem item = new StockItem();
        item.setProduct(p);
        item.setStore(s);
        item.setQuantity(new BigDecimal(qty));
        item.setLowStockThreshold(BigDecimal.ZERO);
        stockItemRepository.saveAndFlush(item);
    }

    private double stock(Product p, Store s) {
        em.flush();
        em.clear();
        Object r = em.createNativeQuery("select quantity from stock_items where product_id = ?1 and store_id = ?2")
                .setParameter(1, p.getId()).setParameter(2, s.getId()).getResultList().stream().findFirst().orElse(null);
        return r == null ? Double.NaN : ((Number) r).doubleValue();
    }

    private int movements(Product p) {
        em.flush();
        return ((Number) em.createNativeQuery("select count(*) from stock_movements where product_id = ?1")
                .setParameter(1, p.getId()).getSingleResult()).intValue();
    }

    private int movements(Product p, String type, Store s) {
        em.flush();
        return ((Number) em.createNativeQuery(
                "select count(*) from stock_movements where product_id = ?1 and movement_type = ?2 and store_id = ?3")
                .setParameter(1, p.getId()).setParameter(2, type).setParameter(3, s.getId()).getSingleResult()).intValue();
    }

    private int postJson(String url, String body) throws Exception {
        var request = post(url).contentType(MediaType.APPLICATION_JSON).content(body);
        // act as the terminal of the store the body names (none for a missing or unknown store)
        var named = java.util.regex.Pattern.compile("\"storeId\": (\\d+)").matcher(body);
        if (named.find() && terminalStores.existsById(Long.parseLong(named.group(1)))) {
            request = request.header(StoreTerminals.HEADER, terminal(Long.parseLong(named.group(1))));
        }
        return mockMvc.perform(request).andReturn().getResponse().getStatus();
    }

    private int stockIn(Product p, Store s, String qty) throws Exception {
        return postJson("/api/inventory/stocks/in", "{ \"productId\": %d, \"storeId\": %d, \"quantity\": %s }"
                .formatted(p.getId(), s.getId(), qty));
    }

    private int adjust(Product p, Store s, String qty) throws Exception {
        return postJson("/api/inventory/stocks/adjust", "{ \"productId\": %d, \"storeId\": %d, \"quantity\": %s }"
                .formatted(p.getId(), s.getId(), qty));
    }

    // ── P1-A stock-in ───────────────────────────────────────────────────

    @Test
    void aValidStockInAddsStockAndOneMovement() throws Exception {
        Product p = product(true);
        assertEquals(200, stockIn(p, storeA, "5"));
        assertEquals(5, stock(p, storeA), 0.001);
        assertEquals(1, movements(p, "STOCK_IN", storeA));
        assertEquals(1, movements(p));
    }

    @Test
    void aZeroStockInIsRejectedAndChangesNothing() throws Exception {
        Product p = product(true);
        seedStock(p, storeA, "10");
        assertEquals(400, stockIn(p, storeA, "0"));
        assertEquals(10, stock(p, storeA), 0.001);
        assertEquals(0, movements(p));
    }

    @Test
    void aNegativeStockInIsRejected_itNeverActsAsAStockOut() throws Exception {
        Product p = product(true);
        seedStock(p, storeA, "10");
        assertEquals(400, stockIn(p, storeA, "-5"));
        assertEquals(10, stock(p, storeA), 0.001);
        assertEquals(0, movements(p));
    }

    @Test
    void aStockInOnlyTouchesTheNamedStore() throws Exception {
        Product p = product(true);
        seedStock(p, storeA, "10");
        seedStock(p, storeB, "20");
        assertEquals(200, stockIn(p, storeB, "5"));
        assertEquals(10, stock(p, storeA), 0.001);
        assertEquals(25, stock(p, storeB), 0.001);
        assertEquals(0, movements(p, "STOCK_IN", storeA));
    }

    @Test
    void aStockInWithoutAStoreOrWithAnUnknownStoreIsRejected_noFirstStoreFallback() throws Exception {
        Product p = product(true);
        seedStock(p, storeA, "10");
        assertEquals(400, postJson("/api/inventory/stocks/in", "{ \"productId\": %d, \"quantity\": 5 }".formatted(p.getId())));
        assertEquals(403, postJson("/api/inventory/stocks/in",
                "{ \"productId\": %d, \"storeId\": 999999999, \"quantity\": 5 }".formatted(p.getId())),
                "an unknown store is refused (authorization comes before existence)");
        assertEquals(10, stock(p, storeA), 0.001);
        assertEquals(0, movements(p));
    }

    @Test
    void aFirstEverStockInCreatesTheStockRow() throws Exception {
        Product p = product(true);
        assertEquals(200, stockIn(p, storeB, "3"));
        assertEquals(3, stock(p, storeB), 0.001);
        assertEquals(Double.NaN, stock(p, storeA), 0, "no row was created in the other store");
    }

    // ── P1-B adjustment ─────────────────────────────────────────────────

    @Test
    void adjustmentsThatKeepStockAtOrAboveZeroAreAllowed() throws Exception {
        Product p = product(true);
        seedStock(p, storeA, "10");
        assertEquals(200, adjust(p, storeA, "5"));
        assertEquals(15, stock(p, storeA), 0.001);
        assertEquals(200, adjust(p, storeA, "-3"));
        assertEquals(12, stock(p, storeA), 0.001);
        assertEquals(200, adjust(p, storeA, "-12"));
        assertEquals(0, stock(p, storeA), 0.001, "reaching exactly zero is fine");
        assertEquals(3, movements(p, "ADJUSTMENT", storeA));
    }

    private void assertNegativeAdjustmentRejected() throws Exception {
        Product p = product(true);
        seedStock(p, storeA, "10");
        assertEquals(400, adjust(p, storeA, "-11"));
        assertEquals(10, stock(p, storeA), 0.001);
        assertEquals(0, movements(p));
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"ROLE_OWNER", "PERM_INVENTORY_MANAGE"})
    void anOwnerCannotAdjustBelowZero() throws Exception {
        assertNegativeAdjustmentRejected();
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"ROLE_MANAGER", "PERM_INVENTORY_MANAGE"})
    void aManagerCannotAdjustBelowZero() throws Exception {
        assertNegativeAdjustmentRejected();
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_INVENTORY_MANAGE"})
    void aNormalUserCannotAdjustBelowZero() throws Exception {
        assertNegativeAdjustmentRejected();
    }

    @Test
    void aZeroAdjustmentIsRejectedAndWritesNoMovement() throws Exception {
        Product p = product(true);
        seedStock(p, storeA, "10");
        assertEquals(400, adjust(p, storeA, "0"));
        assertEquals(10, stock(p, storeA), 0.001);
        assertEquals(0, movements(p));
    }

    @Test
    void anAdjustmentWithoutAStoreIsRejected() throws Exception {
        Product p = product(true);
        seedStock(p, storeA, "10");
        assertEquals(400, postJson("/api/inventory/stocks/adjust", "{ \"productId\": %d, \"quantity\": 1 }".formatted(p.getId())));
        assertEquals(10, stock(p, storeA), 0.001);
    }

    @Test
    void aNegativeAdjustmentOfAProductNeverStockedHereIsRejected_andCreatesNoRow() throws Exception {
        Product p = product(true);
        assertEquals(400, adjust(p, storeA, "-1"));
        assertEquals(Double.NaN, stock(p, storeA), 0);
        assertEquals(0, movements(p));
    }

    // ── P1-B counts ─────────────────────────────────────────────────────

    private long snapshotFor(Product p, Store s, LocalDate date) throws Exception {
        assertEquals(200, mockMvc.perform(post("/api/inventory/snapshots").header(StoreTerminals.HEADER, terminal(s.getId()))
                .param("date", date.toString()).param("storeId", s.getId().toString())).andReturn().getResponse().getStatus());
        String json = mockMvc.perform(get("/api/inventory/counts").header(StoreTerminals.HEADER, terminal(s.getId())).param("date", date.toString())
                        .param("storeId", s.getId().toString()))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        java.util.List<Number> ids = JsonPath.read(json, "$[?(@.productId == " + p.getId() + ")].snapshotId");
        return ids.get(0).longValue();
    }

    private int countEntry(long snapshotId, Store s, LocalDate date, String counted) throws Exception {
        return postJson("/api/inventory/counts/entry",
                "{ \"snapshotDate\": \"%s\", \"storeId\": %d, \"snapshotId\": %d, \"countedQuantity\": %s }"
                        .formatted(date, s.getId(), snapshotId, counted));
    }

    private int countPost(Store s, LocalDate date) throws Exception {
        return postJson("/api/inventory/counts/post", "{ \"snapshotDate\": \"%s\", \"storeId\": %d }".formatted(date, s.getId()));
    }

    @Test
    void aCountOfZeroIsValid_stockBecomesZeroWithTheVariance() throws Exception {
        Product p = product(true);
        seedStock(p, storeA, "5");
        LocalDate date = LocalDate.of(2031, 1, 2);
        long snap = snapshotFor(p, storeA, date);
        assertEquals(200, countEntry(snap, storeA, date, "0"));
        assertEquals(200, countPost(storeA, date));
        assertEquals(0, stock(p, storeA), 0.001);
        em.flush();
        double variance = ((Number) em.createNativeQuery(
                "select quantity from stock_movements where product_id = ?1 and movement_type = 'COUNT'")
                .setParameter(1, p.getId()).getSingleResult()).doubleValue();
        assertEquals(-5, variance, 0.001);
    }

    @Test
    void aNegativeCountIsRejectedAndNothingChanges() throws Exception {
        Product p = product(true);
        seedStock(p, storeA, "5");
        LocalDate date = LocalDate.of(2031, 1, 3);
        long snap = snapshotFor(p, storeA, date);
        assertEquals(400, countEntry(snap, storeA, date, "-1"));
        assertEquals(200, countPost(storeA, date), "nothing was counted, so nothing is posted");
        assertEquals(5, stock(p, storeA), 0.001);
        assertEquals(0, movements(p));
    }

    @Test
    void aCountEntryForAnotherStoreOrDateIsRejected_andAStoreBCountNeverTouchesStoreA() throws Exception {
        Product p = product(true);
        seedStock(p, storeA, "5");
        seedStock(p, storeB, "7");
        LocalDate date = LocalDate.of(2031, 1, 4);
        long snapA = snapshotFor(p, storeA, date);
        long snapB = snapshotFor(p, storeB, date);

        assertEquals(400, countEntry(snapA, storeB, date, "1"), "store A's snapshot cannot be counted as store B");
        assertEquals(400, countEntry(snapA, storeA, date.plusDays(1), "1"), "wrong date");
        assertEquals(400, countEntry(snapB, storeA, date, "1"));

        assertEquals(200, countEntry(snapB, storeB, date, "2"));
        assertEquals(200, countPost(storeB, date));
        assertEquals(5, stock(p, storeA), 0.001, "store A untouched");
        assertEquals(2, stock(p, storeB), 0.001);
        assertEquals(0, movements(p, "COUNT", storeA));
        assertEquals(1, movements(p, "COUNT", storeB));
    }

    // ── P1-C sale / refund store resolution ─────────────────────────────

    private Shift openShift(Store store) {
        User cashier = userRepository.findByEmail(CASHIER).orElseThrow();
        Shift shift = new Shift();
        shift.setOpenedBy(cashier);
        shift.setStatus("OPEN");
        shift.setOpeningCash(BigDecimal.ZERO);
        shift.setStore(store);
        return shiftRepository.saveAndFlush(shift);
    }

    private long createSale(Product p, int qty) throws Exception {
        String created = mockMvc.perform(post("/api/pos/sales").contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"lines\": [ { \"productId\": %d, \"quantity\": %d } ] }".formatted(p.getId(), qty)))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(created, "$.id")).longValue();
    }

    private int pay(long saleId, int amount) throws Exception {
        return postJson("/api/pos/sales/" + saleId + "/pay", "{ \"payments\": [ { \"method\": \"CASH\", \"amount\": " + amount + " } ] }");
    }

    @Test
    void aSaleOnAStoreBShiftDeductsFromStoreB_andItsRefundRestoresStoreB() throws Exception {
        Product p = product(true);
        seedStock(p, storeA, "10");
        seedStock(p, storeB, "10");
        openShift(storeB);
        long sale = createSale(p, 3);
        assertEquals(200, pay(sale, 300));
        assertEquals(10, stock(p, storeA), 0.001);
        assertEquals(7, stock(p, storeB), 0.001);

        assertEquals(200, postJson("/api/pos/sales/" + sale + "/refund",
                "{ \"method\": \"CASH\", \"amount\": 300, \"reason\": \"test\"" + APPROVAL + " }"));
        assertEquals(10, stock(p, storeA), 0.001, "store A never touched");
        assertEquals(10, stock(p, storeB), 0.001);
    }

    @Test
    void aSaleWhoseStoreCannotBeResolved_canBeDraftedButNeverTakesStock_withSeveralStoresNothingMovesInAnyStore()
            throws Exception {
        Product p = product(true);
        seedStock(p, storeA, "10");
        seedStock(p, storeB, "10");
        Shift shift = openShift(null); // no store, no register: nothing identifies the store
        assertEquals(null, shift.getStore());

        // Drafting is allowed: the stock-availability check on a draft is optional and is skipped when the store cannot be
        // known (SaleService.resolveSaleStoreForAvailabilityCheck), so QR/waiter orders that have no shift can be created.
        long saleId = createSale(p, 3);

        // Taking stock is strict: with several stores and no shift store, the payment is refused and nothing moves.
        var payResult = mockMvc.perform(post("/api/pos/sales/" + saleId + "/pay").contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"payments\": [ { \"method\": \"CASH\", \"amount\": 1000 } ] }"))
                .andReturn().getResponse();
        assertEquals(400, payResult.getStatus());
        org.junit.jupiter.api.Assertions.assertTrue(payResult.getContentAsString().contains("Cannot determine which store"),
                payResult.getContentAsString());

        assertEquals(10, stock(p, storeA), 0.001, "the first store is not used as a guess");
        assertEquals(10, stock(p, storeB), 0.001);
        assertEquals(0, movements(p));
    }
}
