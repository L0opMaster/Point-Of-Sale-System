package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.Supplier;
import com.kaknnea.pos.domain.Unit;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UnitRepository;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.LocalDate;
import java.util.List;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionTemplate;

/**
 * Multi-store step 2: purchase orders, RFQ -> PO, purchase returns and the initial stock of a new product go to an explicit
 * or resolved store (device -> register -> store, else the caller's single permitted store), never to "store 1" or "the first
 * store". A store the caller may not use is logged (AUDIT) or refused with 403 (ENFORCE); PO and return lists are scoped to
 * the caller's stores (AUDIT: all rows returned, the excess logged).
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class MultiStoreStep2PurchasingIntegrationTest {

    private static final String[] BUYER = {"ROLE_CASHIER", "PERM_PURCHASE_MANAGE", "PERM_INVENTORY_MANAGE", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE",
            "PERM_REPORTS_VIEW", "PERM_INV_SUPPLIERS_VIEW", "PERM_INV_SUPPLIERS_MANAGE", "PERM_INV_SUPPLIERS_DELETE", "PERM_FINANCE_PAYABLES_VIEW", "PERM_INV_PURCHASES_VIEW"};
    /** Loading the sample catalog needs its own permission (CATALOG_ITEMS_SEED); PRODUCT_MANAGE no longer opens it. */
    private static final String[] SEEDER = {"ROLE_CASHIER", "PERM_PURCHASE_MANAGE", "PERM_INVENTORY_MANAGE", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE",
            "PERM_REPORTS_VIEW", "PERM_INV_SUPPLIERS_VIEW", "PERM_INV_SUPPLIERS_MANAGE", "PERM_INV_SUPPLIERS_DELETE", "PERM_FINANCE_PAYABLES_VIEW", "PERM_INV_PURCHASES_VIEW", "PERM_CATALOG_ITEMS_SEED"};
    private static final String[] OWNER = {"ROLE_OWNER", "PERM_PURCHASE_MANAGE", "PERM_INVENTORY_MANAGE", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE",
            "PERM_REPORTS_VIEW", "PERM_INV_SUPPLIERS_VIEW", "PERM_INV_SUPPLIERS_MANAGE", "PERM_INV_SUPPLIERS_DELETE", "PERM_FINANCE_PAYABLES_VIEW", "PERM_INV_PURCHASES_VIEW"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private StoreRepository storeRepository;
    @Autowired private DeviceRepository deviceRepository;
    @Autowired private RegisterRepository registerRepository;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private UnitRepository unitRepository;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private PlatformTransactionManager transactionManager;

    private Phase1Fixtures fx;
    private StoreTerminals terminals;
    private Store storeA;
    private Store storeB;
    private Product product;
    private Supplier supplier;
    private User onlyA;   // member of A
    private User onlyB;   // member of B
    private User both;    // member of A and B
    private User none;    // no membership
    private User owner;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        terminals = new StoreTerminals(deviceRepository, registerRepository, storeRepository);
        storeA = fx.store("Ms2 A");
        storeB = fx.store("Ms2 B");
        product = fx.product("Ms2 item", "2");
        fx.stock(product, storeA, "50");
        fx.stock(product, storeB, "50");
        supplier = fx.supplier();
        onlyA = fx.member("onlyA", storeA);
        onlyB = fx.member("onlyB", storeB);
        both = fx.member("both", storeA, storeB);
        none = fx.user("none");
        owner = fx.user("owner");
    }

    @AfterEach
    void removeCommittedViolations() {
        // ENFORCE-mode violations are written in their own transaction (so they survive the refusal): they outlive the test
        // (the ids are read first: a delete by e-mail would wait on this test's own uncommitted AUDIT rows)
        TransactionTemplate tx = new TransactionTemplate(transactionManager);
        tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        tx.executeWithoutResult(s -> {
            List<Long> ids = jdbc.queryForList("select id from permission_violations where user_email like '%@phase1.test'", Long.class);
            for (Long id : ids) {
                jdbc.update("delete from permission_violations where id = ?", id);
            }
        });
    }

    // ── helpers ─────────────────────────────────────────────────────────

    private void mode(String value) {
        jdbc.update("update system_settings set setting_value = ? where setting_key = 'security.enforcement_mode'", value);
    }

    private MvcResult call(MockHttpServletRequestBuilder b, User who, String terminal, String... authorities) throws Exception {
        if (terminal != null) {
            b = b.header(StoreTerminals.HEADER, terminal);
        }
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, authorities.length == 0 ? BUYER : authorities))).andReturn();
    }

    private MvcResult call(MockHttpServletRequestBuilder b, User who) throws Exception {
        return call(b, who, null);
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

    private MockHttpServletRequestBuilder poRequest(Long storeId) {
        return json(post("/api/purchase-orders"), "{ \"supplierId\": %d, %s\"lines\": [ { \"productId\": %d, \"quantity\": 2, \"unitCost\": 3 } ] }"
                .formatted(supplier.getId(), store(storeId), product.getId()));
    }

    private MockHttpServletRequestBuilder returnRequest(Long storeId) {
        return json(post("/api/purchase-returns"), "{ \"supplierId\": %d, %s\"returnDate\": \"%s\", \"lines\": [ { \"productId\": %d, \"quantity\": 1, \"unitCost\": 3 } ] }"
                .formatted(supplier.getId(), store(storeId), LocalDate.now(), product.getId()));
    }

    private MockHttpServletRequestBuilder rfqRequest(Long storeId) {
        return json(post("/api/purchase-rfqs"), "{ \"supplierId\": %d, %s\"lines\": [ { \"productId\": %d, \"quantity\": 2, \"estimatedUnitCost\": 3 } ] }"
                .formatted(supplier.getId(), store(storeId), product.getId()));
    }

    private long id(MvcResult r) throws Exception {
        return ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.id")).longValue();
    }

    private long storeOf(MvcResult r) throws Exception {
        return ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.storeId")).longValue();
    }

    private int orders() {
        return fx.count("select count(*) from purchase_orders where supplier_id = ?", supplier.getId());
    }

    private int returns() {
        return fx.count("select count(*) from purchase_returns where supplier_id = ?", supplier.getId());
    }

    private int violations(String who, String mode) {
        String sql = "select count(*) from permission_violations where `rule` = 'STORE_SCOPE_VIOLATION' and user_email = ? and mode = ?";
        // violation records are written in their own transaction (they survive a refusal and work from read-only requests), so they are
        // read the same way: this test's own transaction has a snapshot that predates them
        TransactionTemplate tx = new TransactionTemplate(transactionManager);
        tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        return tx.execute(s -> jdbc.queryForObject(sql, Integer.class, who, mode));
    }

    // ── purchase order ──────────────────────────────────────────────────

    @Test
    void poFromAStoreBDevice_landsInStoreB_evenForAMemberOfBoth() throws Exception {
        String terminalB = terminals.forStore(storeB.getId());
        MvcResult r = call(poRequest(null), both, terminalB);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(storeB.getId().longValue(), storeOf(r));
    }

    @Test
    void poWithNoStore_usesTheCallersSingleStore_notStoreOne() throws Exception {
        MvcResult r = call(poRequest(null), onlyB);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(storeB.getId().longValue(), storeOf(r));
    }

    @Test
    void poWithNoStore_severalOrNone_is400_andNothingIsCreated() throws Exception {
        MvcResult several = call(poRequest(null), both);
        assertEquals(400, several.getResponse().getStatus());
        assertTrue(message(several).contains("several stores") && message(several).contains("storeId"), message(several));
        MvcResult noStore = call(poRequest(null), none);
        assertEquals(400, noStore.getResponse().getStatus());
        assertTrue(message(noStore).contains("no assigned store"), message(noStore));
        assertEquals(0, orders());
    }

    @Test
    void poForAnotherStore_inAudit_isAllowedAndLogged() throws Exception {
        mode("AUDIT");
        MvcResult r = call(poRequest(storeB.getId()), onlyA);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(storeB.getId().longValue(), storeOf(r));
        assertEquals(1, violations(onlyA.getEmail(), "AUDIT"));
    }

    @Test
    void poForAnotherStore_inEnforce_is403_loggedAndNothingCreated() throws Exception {
        mode("ENFORCE");
        MvcResult r = call(poRequest(storeB.getId()), onlyA);
        assertEquals(403, r.getResponse().getStatus());
        assertEquals(0, orders());
        assertEquals(1, violations(onlyA.getEmail(), "ENFORCE"));
    }

    @Test
    void poForOwnStore_isNotLogged() throws Exception {
        MvcResult r = call(poRequest(storeA.getId()), onlyA);
        assertEquals(200, r.getResponse().getStatus());
        assertEquals(0, violations(onlyA.getEmail(), "AUDIT"));
    }

    @Test
    void editingAPoWithoutAStore_keepsItsStore() throws Exception {
        long poId = id(call(poRequest(storeB.getId()), both));
        MvcResult r = call(json(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put("/api/purchase-orders/{id}", poId),
                "{ \"supplierId\": %d, \"lines\": [ { \"productId\": %d, \"quantity\": 3, \"unitCost\": 3 } ] }".formatted(supplier.getId(), product.getId())), both,
                terminals.forStore(storeB.getId()));
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(storeB.getId().longValue(), storeOf(r));
    }

    // ── RFQ -> PO ───────────────────────────────────────────────────────

    private long approvedRfq(Long storeId, User who) throws Exception {
        long rfq = id(call(rfqRequest(storeId), who));
        assertEquals(200, call(post("/api/purchase-rfqs/{id}/approve", rfq), who).getResponse().getStatus());
        return rfq;
    }

    @Test
    void rfqWithoutAStore_convertsIntoTheCallersStore() throws Exception {
        long rfq = approvedRfq(null, onlyB);
        MvcResult r = call(post("/api/purchase-rfqs/{id}/convert-to-po", rfq), onlyB);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(storeB.getId().longValue(), storeOf(r));
    }

    @Test
    void rfqWithoutAStore_convertedByAMemberOfSeveralStores_is400_andStaysApproved() throws Exception {
        long rfq = approvedRfq(null, both); // an RFQ may be raised without a store
        MvcResult r = call(post("/api/purchase-rfqs/{id}/convert-to-po", rfq), both);
        assertEquals(400, r.getResponse().getStatus());
        assertEquals(0, orders());
    }

    @Test
    void rfqWithAStore_convertsIntoThatStore() throws Exception {
        long rfq = approvedRfq(storeB.getId(), both);
        MvcResult r = call(post("/api/purchase-rfqs/{id}/convert-to-po", rfq), both);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(storeB.getId().longValue(), storeOf(r));
    }

    @Test
    void rfqForAnotherStore_isLoggedInAuditAndRefusedInEnforce() throws Exception {
        mode("AUDIT");
        assertEquals(200, call(rfqRequest(storeB.getId()), onlyA).getResponse().getStatus());
        assertEquals(1, violations(onlyA.getEmail(), "AUDIT"));
        mode("ENFORCE");
        assertEquals(403, call(rfqRequest(storeB.getId()), onlyA).getResponse().getStatus());
    }

    // ── purchase return ─────────────────────────────────────────────────

    @Test
    void returnFromAStoreBDevice_landsInStoreB() throws Exception {
        MvcResult r = call(returnRequest(null), both, terminals.forStore(storeB.getId()));
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(storeB.getId().longValue(), storeOf(r));
        assertEquals(0, fx.qty(product, storeB).compareTo(new java.math.BigDecimal("49")));
        assertEquals(0, fx.qty(product, storeA).compareTo(new java.math.BigDecimal("50")), "store A untouched");
    }

    @Test
    void returnWithNoStore_severalOrNone_is400_andStockIsUntouched() throws Exception {
        assertEquals(400, call(returnRequest(null), both).getResponse().getStatus());
        assertEquals(400, call(returnRequest(null), none).getResponse().getStatus());
        assertEquals(0, returns());
        assertEquals(0, fx.qty(product, storeA).compareTo(new java.math.BigDecimal("50")));
        assertEquals(0, fx.qty(product, storeB).compareTo(new java.math.BigDecimal("50")));
    }

    @Test
    void returnWithNoStore_usesTheCallersSingleStore() throws Exception {
        MvcResult r = call(returnRequest(null), onlyA);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(storeA.getId().longValue(), storeOf(r));
    }

    @Test
    void returnForAnotherStore_isLoggedInAuditAndRefusedInEnforce() throws Exception {
        mode("AUDIT");
        assertEquals(200, call(returnRequest(storeB.getId()), onlyA).getResponse().getStatus());
        assertEquals(1, violations(onlyA.getEmail(), "AUDIT"));
        mode("ENFORCE");
        assertEquals(403, call(returnRequest(storeB.getId()), onlyA).getResponse().getStatus());
        assertEquals(1, returns());
    }

    // ── lists ───────────────────────────────────────────────────────────

    private void createOrdersInBothStores() throws Exception {
        assertEquals(200, call(poRequest(storeA.getId()), both).getResponse().getStatus());
        assertEquals(200, call(poRequest(storeB.getId()), both).getResponse().getStatus());
        assertEquals(200, call(returnRequest(storeA.getId()), both).getResponse().getStatus());
        assertEquals(200, call(returnRequest(storeB.getId()), both).getResponse().getStatus());
    }

    private List<Integer> storeIds(MvcResult r, String path) throws Exception {
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return JsonPath.read(r.getResponse().getContentAsString(), path);
    }

    private long mine(List<Integer> ids, Store s) {
        return ids.stream().filter(i -> i.longValue() == s.getId()).count();
    }

    @Test
    void lists_inEnforce_showOnlyTheCallersStores() throws Exception {
        createOrdersInBothStores();
        mode("ENFORCE");
        List<Integer> po = storeIds(call(get("/api/purchase-orders"), onlyA), "$[*].storeId");
        assertEquals(1, mine(po, storeA));
        assertEquals(0, mine(po, storeB));
        List<Integer> ret = storeIds(call(get("/api/purchase-returns"), onlyA), "$[*].storeId");
        assertEquals(1, mine(ret, storeA));
        assertEquals(0, mine(ret, storeB));
        List<Integer> paged = storeIds(call(get("/api/purchase-orders").param("page", "0").param("size", "200"), onlyA), "$.content[*].storeId");
        assertEquals(1, mine(paged, storeA));
        assertEquals(0, mine(paged, storeB));
    }

    @Test
    void lists_inAudit_returnEverything_andLogTheExcess() throws Exception {
        createOrdersInBothStores();
        mode("AUDIT");
        List<Integer> po = storeIds(call(get("/api/purchase-orders"), onlyA), "$[*].storeId");
        assertEquals(1, mine(po, storeA));
        assertEquals(1, mine(po, storeB));
        assertTrue(violations(onlyA.getEmail(), "AUDIT") >= 1);
        int before = violations(onlyA.getEmail(), "AUDIT");
        storeIds(call(get("/api/purchase-returns"), onlyA), "$[*].storeId");
        assertTrue(violations(onlyA.getEmail(), "AUDIT") > before);
        int beforePaged = violations(onlyA.getEmail(), "AUDIT");
        List<Integer> paged = storeIds(call(get("/api/purchase-orders").param("page", "0").param("size", "200"), onlyA), "$.content[*].storeId");
        assertEquals(1, mine(paged, storeB));
        assertTrue(violations(onlyA.getEmail(), "AUDIT") > beforePaged);
    }

    @Test
    void allStoresCallers_seeEverythingWithoutALog_andMayFilterByStore() throws Exception {
        createOrdersInBothStores();
        mode("ENFORCE");
        List<Integer> everything = storeIds(call(get("/api/purchase-orders"), owner, null, OWNER), "$[*].storeId");
        assertEquals(1, mine(everything, storeA));
        assertEquals(1, mine(everything, storeB));
        List<Integer> onlyB = storeIds(call(get("/api/purchase-orders").param("storeId", String.valueOf(storeB.getId())), owner, null, OWNER), "$[*].storeId");
        assertEquals(0, mine(onlyB, storeA));
        assertEquals(1, mine(onlyB, storeB));
        // a member of both stores is an all-stores caller only when the two are every store that exists, so no check here
        assertEquals(0, violations(owner.getEmail(), "AUDIT") + violations(owner.getEmail(), "ENFORCE"));
    }

    @Test
    void listFilteredToAnotherStore_isRefusedInEnforce_andLoggedInAudit() throws Exception {
        createOrdersInBothStores();
        mode("ENFORCE");
        assertEquals(403, call(get("/api/purchase-orders").param("storeId", String.valueOf(storeB.getId())), onlyA).getResponse().getStatus());
        assertEquals(403, call(get("/api/purchase-returns").param("storeId", String.valueOf(storeB.getId())), onlyA).getResponse().getStatus());
        mode("AUDIT");
        List<Integer> shown = storeIds(call(get("/api/purchase-orders").param("storeId", String.valueOf(storeB.getId())), onlyA), "$[*].storeId");
        assertEquals(1, mine(shown, storeB));
        assertEquals(0, mine(shown, storeA));
        assertTrue(violations(onlyA.getEmail(), "AUDIT") >= 1);
    }

    @Test
    void aBoundDevice_listsOnlyItsStoreInEnforce() throws Exception {
        createOrdersInBothStores();
        mode("ENFORCE");
        List<Integer> po = storeIds(call(get("/api/purchase-orders"), both, terminals.forStore(storeB.getId())), "$[*].storeId");
        assertEquals(0, mine(po, storeA));
        assertEquals(1, mine(po, storeB));
    }

    // ── initial stock of a new product ──────────────────────────────────

    private MockHttpServletRequestBuilder productRequest(Long storeId, String initialStock) {
        Category category = categoryRepository.findAll().stream().findFirst().orElseGet(() -> {
            Category c = new Category();
            c.setNameEn("Ms2");
            c.setNameKm("Ms2");
            c.setActive(true);
            return categoryRepository.save(c);
        });
        Unit unit = unitRepository.findByCode("KG").orElseThrow();
        long n = System.nanoTime();
        return json(post("/api/products"), """
                { "sku": "MS2-%d", "barcode": "MS2-%d", "nameEn": "Ms2 new item", "nameKm": "Ms2", "cost": 1, "price": 2,
                  "taxRate": 0, "active": true, "sellable": true, "purchasable": true, "trackInventory": true,
                  "productType": "SALE_ITEM", "lowStockThreshold": 1, "categoryId": %d, "saleUnitId": %d,
                  "purchaseUnitId": %d, "stockUnitId": %d, %s"initialStock": %s }
                """.formatted(n, n, category.getId(), unit.getId(), unit.getId(), unit.getId(), store(storeId), initialStock));
    }

    private int initialStockRows(Store s) {
        return fx.count("select count(*) from stock_items si join products p on p.id = si.product_id where si.store_id = ? and p.sku like 'MS2-%'", s.getId());
    }

    private int initialMovements(Store s) {
        return fx.count("select count(*) from stock_movements m join products p on p.id = m.product_id where m.store_id = ? and p.sku like 'MS2-%' and m.reason = 'Initial stock'", s.getId());
    }

    private int newProducts() {
        return fx.count("select count(*) from products where sku like 'MS2-%'");
    }

    @Test
    void initialStock_landsInTheCallersStore_notStoreOne() throws Exception {
        MvcResult r = call(productRequest(null, "5"), onlyB);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(1, initialStockRows(storeB));
        assertEquals(1, initialMovements(storeB));
        assertEquals(0, initialStockRows(storeA));
        // "store 1" is the lowest id: nothing may have landed there whichever store that is
        assertEquals(0, fx.count("select count(*) from stock_items si join products p on p.id = si.product_id where si.store_id = (select min(id) from stores) and p.sku like 'MS2-%'"));
    }

    @Test
    void initialStock_fromABoundDevice_landsInTheDevicesStore() throws Exception {
        MvcResult r = call(productRequest(null, "5"), both, terminals.forStore(storeB.getId()));
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(1, initialStockRows(storeB));
        assertEquals(0, initialStockRows(storeA));
    }

    @Test
    void initialStock_withAnExplicitStore_landsThere() throws Exception {
        assertEquals(200, call(productRequest(storeB.getId(), "5"), both).getResponse().getStatus());
        assertEquals(1, initialStockRows(storeB));
        assertEquals(0, initialStockRows(storeA));
    }

    @Test
    void initialStock_withNoResolvableStore_is400_andNoProductIsCreated() throws Exception {
        MvcResult several = call(productRequest(null, "5"), both);
        assertEquals(400, several.getResponse().getStatus());
        assertTrue(message(several).contains("storeId"), message(several));
        MvcResult noStore = call(productRequest(null, "5"), none);
        assertEquals(400, noStore.getResponse().getStatus());
        assertEquals(0, newProducts());
    }

    @Test
    void aProductWithoutInitialStock_needsNoStore() throws Exception {
        assertEquals(200, call(productRequest(null, "0"), none).getResponse().getStatus());
        assertEquals(1, newProducts());
        assertEquals(0, initialStockRows(storeA) + initialStockRows(storeB));
    }

    @Test
    void initialStock_forAnotherStore_isLoggedInAuditAndRefusedInEnforce() throws Exception {
        mode("AUDIT");
        assertEquals(200, call(productRequest(storeB.getId(), "5"), onlyA).getResponse().getStatus());
        assertEquals(1, initialStockRows(storeB));
        assertEquals(1, violations(onlyA.getEmail(), "AUDIT"));
        mode("ENFORCE");
        assertEquals(403, call(productRequest(storeB.getId(), "5"), onlyA).getResponse().getStatus());
        assertEquals(1, newProducts());
        assertEquals(1, violations(onlyA.getEmail(), "ENFORCE"));
    }

    @Test
    void sampleProducts_needTheirOwnPermission_PRODUCT_MANAGE_isRefused() throws Exception {
        MvcResult refused = call(json(post("/api/products/seed-samples"), "{ \"businessType\": \"PRODUCTION\" }"), onlyB);
        assertEquals(403, refused.getResponse().getStatus(), refused.getResponse().getContentAsString());
        assertEquals(0, newProducts());
    }

    @Test
    void sampleProducts_areStockedInTheCallersStore_orRefusedWhenNoneResolves() throws Exception {
        MvcResult none400 = call(json(post("/api/products/seed-samples"), "{ \"businessType\": \"PRODUCTION\" }"), both, null, SEEDER);
        assertEquals(400, none400.getResponse().getStatus(), none400.getResponse().getContentAsString());
        assertTrue(message(none400).contains("storeId"), message(none400));
        MvcResult ok = call(json(post("/api/products/seed-samples"), "{ \"businessType\": \"PRODUCTION\" }"), onlyB, null, SEEDER);
        assertEquals(200, ok.getResponse().getStatus(), ok.getResponse().getContentAsString());
        // only the fixture product has stock in A; the sample products' stock rows are all in B
        assertEquals(0, fx.count("select count(*) from stock_items where store_id = ? and product_id <> ?", storeA.getId(), product.getId()));
        assertTrue(fx.count("select count(*) from stock_items where store_id = ? and product_id <> ?", storeB.getId(), product.getId()) > 0);
    }

    // ── no code path picks store 1 ──────────────────────────────────────

    @Test
    void theSources_haveNoStoreOneFallback() throws Exception {
        for (String file : List.of("src/main/java/com/kaknnea/pos/service/ProductService.java",
                "src/main/java/com/kaknnea/pos/service/PurchasingWorkflowService.java")) {
            String text = Files.readString(Path.of(file));
            assertFalse(text.contains("findById(1L)"), file + " still looks up store 1");
            assertFalse(text.contains("resolvePrimaryStore"), file + " still has resolvePrimaryStore");
            assertFalse(text.matches("(?s).*resolveStore\\([^)]*,\\s*1L\\).*"), file + " still falls back to store 1");
            assertFalse(text.contains("Main Store"), file + " still creates a 'Main Store'");
        }
    }
}
