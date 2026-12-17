package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.Supplier;
import com.kaknnea.pos.domain.Unit;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.SupplierRepository;
import com.kaknnea.pos.repository.UnitRepository;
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
 * Quantity scale on the inventory-moving documents. A quantity that the target column cannot hold exactly must be
 * REJECTED, never silently rounded by the database: stock rows and movements hold at most 6 decimals (DECIMAL(22,6)),
 * while transfer and purchasing document lines hold at most 2 (DECIMAL(18,2)). Without the check a transfer of 1.005
 * would store 1.01 (or 1.00) on its line but move 1.005 of stock, so the document and the stock ledger disagree.
 *
 * <p>Every rejected request must change nothing; the control cases show that exact values are still accepted.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
@WithMockUser(
        username = InventoryQuantityScaleIntegrationTest.USER,
        authorities = {"ROLE_OWNER", "PERM_INVENTORY_MANAGE", "PERM_INV_TRANSFERS_VIEW", "PERM_INV_TRANSFERS_CREATE", "PERM_INV_TRANSFERS_COMPLETE", "PERM_INV_TRANSFERS_CANCEL", "PERM_PURCHASE_MANAGE"})
class InventoryQuantityScaleIntegrationTest {

    static final String USER = "owner@kaknnea.local";

    @Autowired private com.kaknnea.pos.repository.DeviceRepository terminalDevices;
    @Autowired private com.kaknnea.pos.repository.RegisterRepository terminalRegisters;
    private StoreTerminals terminalSupport;

    private String terminal(long storeId) {
        if (terminalSupport == null) {
            terminalSupport = new StoreTerminals(terminalDevices, terminalRegisters, storeRepository);
        }
        return terminalSupport.forStore(storeId);
    }

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager em;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private StoreRepository storeRepository;
    @Autowired private StockItemRepository stockItemRepository;
    @Autowired private SupplierRepository supplierRepository;
    @Autowired private UnitRepository unitRepository;
    @Autowired private BusinessSettingsRepository businessSettingsRepository;
    @Autowired private org.springframework.context.ApplicationContext applicationContext;

    private Category category;
    private Store storeA;
    private Store storeB;
    private Product product;

    @BeforeEach
    void setUp() {
        BusinessSettings settings = businessSettingsRepository.findFirstByOrderByIdAsc().orElseGet(BusinessSettings::new);
        if (settings.getId() == null) {
            settings.setBusinessName("Scale Shop");
            settings.setCurrency("USD");
            settings.setTaxRate(0);
            businessSettingsRepository.saveAndFlush(settings);
        }
        category = new Category();
        category.setNameEn("Scale");
        category.setNameKm("Scale");
        category.setActive(true);
        category = categoryRepository.save(category);
        storeA = newStore("Scale Store A");
        storeB = newStore("Scale Store B");
        SeededUsersStoreAccess.grantAll(applicationContext);
        product = newProduct();
        seedStock(product, storeA, "10");
    }

    // ── fixtures ────────────────────────────────────────────────────────────────

    private Store newStore(String name) {
        Store s = new Store();
        s.setName(name + " " + UUID.randomUUID().toString().substring(0, 6));
        return storeRepository.saveAndFlush(s);
    }

    private Product newProduct() {
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        // a unit that allows fractions: these tests are about decimal places, not about whole-number units
        Unit each = unitRepository.findByCode("KG").orElseThrow();
        Product p = new Product();
        p.setSku("SC-" + sfx);
        p.setBarcode("SCBC-" + sfx);
        p.setNameEn("Scale item " + sfx);
        p.setNameKm("Scale item");
        p.setPrice(new BigDecimal("100"));
        p.setCost(new BigDecimal("40"));
        p.setTaxEnabled(false);
        p.setTaxRate(0);
        p.setActive(true);
        p.setSellable(true);
        p.setPurchasable(true);
        p.setTrackInventory(true);
        p.setCategory(category);
        p.setSaleUnit(each);
        p.setPurchaseUnit(each);
        p.setStockUnit(each);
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

    private BigDecimal stock(Store s) {
        em.flush();
        em.clear();
        Object r = em.createNativeQuery("select quantity from stock_items where product_id = ?1 and store_id = ?2")
                .setParameter(1, product.getId()).setParameter(2, s.getId()).getResultList().stream().findFirst().orElse(null);
        return r == null ? null : new BigDecimal(r.toString());
    }

    private int count(String table) {
        em.flush();
        return ((Number) em.createNativeQuery("select count(*) from " + table).getSingleResult()).intValue();
    }

    private int movements() {
        em.flush();
        return ((Number) em.createNativeQuery("select count(*) from stock_movements where product_id = ?1")
                .setParameter(1, product.getId()).getSingleResult()).intValue();
    }

    private int send(String url, long storeId, String body) throws Exception {
        return mockMvc.perform(post(url).contentType(MediaType.APPLICATION_JSON).content(body)
                        .header(StoreTerminals.HEADER, terminal(storeId)))
                .andReturn().getResponse().getStatus();
    }

    private int stockIn(String qty) throws Exception {
        return send("/api/inventory/stocks/in", storeA.getId(),
                "{ \"productId\": %d, \"storeId\": %d, \"quantity\": %s }".formatted(product.getId(), storeA.getId(), qty));
    }

    private int adjust(String qty) throws Exception {
        return send("/api/inventory/stocks/adjust", storeA.getId(),
                "{ \"productId\": %d, \"storeId\": %d, \"quantity\": %s }".formatted(product.getId(), storeA.getId(), qty));
    }

    private int transfer(String qty) throws Exception {
        return send("/api/inventory/transfers", storeA.getId(),
                "{ \"fromStoreId\": %d, \"toStoreId\": %d, \"lines\": [ { \"productId\": %d, \"quantity\": %s } ] }"
                        .formatted(storeA.getId(), storeB.getId(), product.getId(), qty));
    }

    private int purchaseOrder(String qty) throws Exception {
        Supplier supplier = new Supplier();
        supplier.setName("Scale Supplier " + UUID.randomUUID().toString().substring(0, 6));
        supplier.setEmail("scale-supplier@example.com");
        supplier.setDefaultCurrency("USD");
        supplier.setActive(true);
        supplier = supplierRepository.saveAndFlush(supplier);
        return send("/api/purchase-orders", storeA.getId(), """
                { "supplierId": %d, "storeId": %d, "orderDeadline": "%s", "expectedArrival": "%s", "taxRate": 0,
                  "lines": [ { "productId": %d, "quantity": %s, "unitCost": 5 } ] }
                """.formatted(supplier.getId(), storeA.getId(), LocalDate.now().plusDays(1), LocalDate.now().plusDays(2),
                product.getId(), qty));
    }

    private int legacyPurchase(String qty, String unitCost) throws Exception {
        Supplier supplier = new Supplier();
        supplier.setName("Legacy Supplier " + UUID.randomUUID().toString().substring(0, 6));
        supplier.setEmail("legacy-supplier@example.com");
        supplier.setDefaultCurrency("USD");
        supplier.setActive(true);
        supplier = supplierRepository.saveAndFlush(supplier);
        return send("/api/purchases", storeA.getId(),
                "{ \"supplierId\": %d, \"storeId\": %d, \"lines\": [ { \"productId\": %d, \"quantity\": %s, \"unitCost\": %s } ] }"
                        .formatted(supplier.getId(), storeA.getId(), product.getId(), qty, unitCost));
    }

    // ── stock rows and movements: user-entered quantities have at most 3 decimals ────────────────────────────

    @Test
    void aStockInOfMoreThanThreeDecimalsIsRejected_notRoundedToZero() throws Exception {
        assertEquals(400, stockIn("0.0004"));
        assertEquals(0, stock(storeA).compareTo(new BigDecimal("10")));
        assertEquals(0, movements());
    }

    @Test
    void aStockInOfExactlyThreeDecimalsIsAccepted() throws Exception {
        assertEquals(200, stockIn("2.123"));
        assertEquals(0, stock(storeA).compareTo(new BigDecimal("12.123")));
        assertEquals(1, movements());
    }

    @Test
    void anAdjustmentOfMoreThanThreeDecimalsIsRejected() throws Exception {
        assertEquals(400, adjust("-0.0004"));
        assertEquals(0, stock(storeA).compareTo(new BigDecimal("10")));
        assertEquals(0, movements());
    }

    // ── documents: at most 3 decimals ───────────────────────────────────────────

    @Test
    void aTransferOfMoreThanThreeDecimalsIsRejected_theLineCouldNotHoldItExactly() throws Exception {
        int before = count("stock_transfers");
        assertEquals(400, transfer("1.0005"));
        assertEquals(before, count("stock_transfers"));
        assertEquals(0, stock(storeA).compareTo(new BigDecimal("10")));
    }

    @Test
    void aTransferOfThreeDecimalsIsAccepted() throws Exception {
        assertEquals(200, transfer("1.375"));
    }

    @Test
    void aPurchaseOrderLineOfMoreThanThreeDecimalsIsRejected() throws Exception {
        int before = count("purchase_orders");
        assertEquals(400, purchaseOrder("0.0005"));
        assertEquals(before, count("purchase_orders"));
    }

    @Test
    void aPurchaseOrderLineOfThreeDecimalsIsAccepted() throws Exception {
        assertEquals(200, purchaseOrder("2.125"));
    }

    // ── legacy /api/purchases: the same rules as every other purchasing line ───

    @Test
    void aLegacyPurchaseLineWithAZeroQuantityIsRejected() throws Exception {
        int before = count("purchases");
        assertEquals(400, legacyPurchase("0", "4"));
        assertEquals(before, count("purchases"));
    }

    @Test
    void aLegacyPurchaseLineWithANegativeQuantityIsRejected_itWouldReceiveAsAStockOut() throws Exception {
        int before = count("purchases");
        assertEquals(400, legacyPurchase("-5", "4"));
        assertEquals(before, count("purchases"));
    }

    @Test
    void aLegacyPurchaseLineOfMoreThanThreeDecimalsIsRejected() throws Exception {
        int before = count("purchases");
        assertEquals(400, legacyPurchase("0.0005", "4"));
        assertEquals(before, count("purchases"));
    }

    @Test
    void aLegacyPurchaseLineWithANegativeUnitCostIsRejected() throws Exception {
        int before = count("purchases");
        assertEquals(400, legacyPurchase("2", "-4"));
        assertEquals(before, count("purchases"));
    }

    @Test
    void aLegacyPurchaseLineWithAMissingQuantityOrUnitCostIsRejected() throws Exception {
        int before = count("purchases");
        assertEquals(400, legacyPurchase("null", "4"));
        assertEquals(400, legacyPurchase("2", "null"));
        assertEquals(before, count("purchases"));
    }

    @Test
    void aValidLegacyPurchaseIsStillAccepted() throws Exception {
        assertEquals(200, legacyPurchase("2.5", "4"));
    }

    // ── physical counts: at most 3 decimals ─────────────────────────────────────

    private long snapshot(LocalDate date) throws Exception {
        assertEquals(200, mockMvc.perform(post("/api/inventory/snapshots").header(StoreTerminals.HEADER, terminal(storeA.getId()))
                .param("date", date.toString()).param("storeId", storeA.getId().toString())).andReturn().getResponse().getStatus());
        String json = mockMvc.perform(get("/api/inventory/counts").header(StoreTerminals.HEADER, terminal(storeA.getId()))
                        .param("date", date.toString()).param("storeId", storeA.getId().toString()))
                .andReturn().getResponse().getContentAsString();
        java.util.List<Number> ids = com.jayway.jsonpath.JsonPath.read(json, "$[?(@.productId == " + product.getId() + ")].snapshotId");
        return ids.get(0).longValue();
    }

    private int countEntry(long snapshotId, LocalDate date, String counted) throws Exception {
        return send("/api/inventory/counts/entry", storeA.getId(),
                "{ \"snapshotDate\": \"%s\", \"storeId\": %d, \"snapshotId\": %d, \"countedQuantity\": %s }"
                        .formatted(date, storeA.getId(), snapshotId, counted));
    }

    @Test
    void aCountOfMoreThanThreeDecimalsIsRejected_andNothingIsRecorded() throws Exception {
        LocalDate date = LocalDate.of(2032, 3, 4);
        long snap = snapshot(date);
        assertEquals(400, countEntry(snap, date, "1.2345"));
        em.flush();
        Object counted = em.createNativeQuery("select counted_quantity from inventory_snapshots where id = ?1")
                .setParameter(1, snap).getSingleResult();
        assertEquals(null, counted, "a rejected count records nothing");
    }

    @Test
    void aCountOfExactlyThreeDecimalsIsAccepted() throws Exception {
        LocalDate date = LocalDate.of(2032, 3, 5);
        long snap = snapshot(date);
        assertEquals(200, countEntry(snap, date, "1.234"));
    }
}
