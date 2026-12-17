package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.Supplier;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import java.math.BigDecimal;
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
 * Multi-store step 3 (read side): receipts / sales, shifts, reports, the remaining purchasing lists, and the shared store-resolution
 * fallback, all with the AUDIT / ENFORCE setting. A store-A user cannot read store B (ENFORCE: 403 or filtered; AUDIT: allowed and
 * logged); an owner sees both and may filter; a device bound to a store defaults to it.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class MultiStoreStep3ReadScopeIntegrationTest {

    private static final String[] STAFF = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_REPORTS_VIEW", "PERM_SHIFT_MANAGE", "PERM_PURCHASE_MANAGE", "PERM_FINANCE_PAYABLES_VIEW", "PERM_FINANCE_PAYABLES_MANAGE",
            "PERM_INV_SUPPLIERS_VIEW", "PERM_INV_SUPPLIERS_MANAGE", "PERM_INV_SUPPLIERS_DELETE", "PERM_FINANCE_PAYABLES_VIEW", "PERM_INV_PURCHASES_VIEW", "PERM_INVENTORY_MANAGE", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE"};
    private static final String[] OWNER = {"ROLE_OWNER", "PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_REPORTS_VIEW", "PERM_SHIFT_MANAGE", "PERM_PURCHASE_MANAGE", "PERM_FINANCE_PAYABLES_VIEW", "PERM_FINANCE_PAYABLES_MANAGE",
            "PERM_INV_SUPPLIERS_VIEW", "PERM_INV_SUPPLIERS_MANAGE", "PERM_INV_SUPPLIERS_DELETE", "PERM_FINANCE_PAYABLES_VIEW", "PERM_INV_PURCHASES_VIEW", "PERM_INVENTORY_MANAGE", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private PlatformTransactionManager transactionManager;
    @Autowired private SaleRepository saleRepository;
    @Autowired private ShiftRepository shiftRepository;

    private Phase1Fixtures fx;
    private StoreTerminals terminals;
    private Store storeA;
    private Store storeB;
    private User onlyA;
    private User both;
    private User none;
    private User owner;
    private Sale saleA;
    private Sale saleB;
    private Shift shiftA;
    private Shift shiftB;
    private Product product;
    private Supplier supplier;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        terminals = new StoreTerminals(ctx.getBean(com.kaknnea.pos.repository.DeviceRepository.class),
                ctx.getBean(com.kaknnea.pos.repository.RegisterRepository.class), ctx.getBean(com.kaknnea.pos.repository.StoreRepository.class));
        storeA = fx.store("Ms3 A");
        storeB = fx.store("Ms3 B");
        onlyA = fx.member("onlyA", storeA);
        both = fx.member("both", storeA, storeB);
        none = fx.user("none");
        owner = fx.user("owner");
        product = fx.product("Ms3 item", "2");
        fx.stock(product, storeA, "50");
        fx.stock(product, storeB, "50");
        supplier = fx.supplier();
        shiftA = shift(storeA, onlyA);
        shiftB = shift(storeB, both);
        saleA = sale(shiftA, onlyA, "10");
        saleB = sale(shiftB, both, "20");
    }

    @AfterEach
    void removeCommittedViolations() {
        // violation records are written in their own transaction, so they outlive the test (read ids first: no waiting on our own rows)
        TransactionTemplate tx = new TransactionTemplate(transactionManager);
        tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        tx.executeWithoutResult(s -> {
            for (Long id : jdbc.queryForList("select id from permission_violations where user_email like '%@phase1.test'", Long.class)) {
                jdbc.update("delete from permission_violations where id = ?", id);
            }
        });
    }

    // ── fixtures ────────────────────────────────────────────────────────

    private Shift shift(Store store, User by) {
        Shift s = new Shift();
        s.setOpenedBy(by);
        s.setStatus("CLOSED");
        s.setOpeningCash(BigDecimal.ZERO);
        s.setStore(store);
        return shiftRepository.saveAndFlush(s);
    }

    private Sale sale(Shift shift, User by, String total) {
        Sale s = new Sale();
        s.setStatus("PAID");
        s.setShift(shift);
        s.setCreatedBy(by);
        BigDecimal t = new BigDecimal(total);
        s.setSubtotal(t);
        s.setDiscountAmount(BigDecimal.ZERO);
        s.setTaxAmount(BigDecimal.ZERO);
        s.setGrandTotal(t);
        s.setTotalAmount(t);
        s.setPaidAmount(t);
        s.setChangeAmount(BigDecimal.ZERO);
        return saleRepository.saveAndFlush(s);
    }

    private void mode(String value) {
        jdbc.update("update system_settings set setting_value = ? where setting_key = 'security.enforcement_mode'", value);
    }

    private MvcResult call(MockHttpServletRequestBuilder b, User who, String terminal, String... authorities) throws Exception {
        if (terminal != null) {
            b = b.header(StoreTerminals.HEADER, terminal);
        }
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, authorities.length == 0 ? STAFF : authorities))).andReturn();
    }

    private MvcResult call(MockHttpServletRequestBuilder b, User who) throws Exception {
        return call(b, who, null);
    }

    private MvcResult asOwner(MockHttpServletRequestBuilder b) throws Exception {
        return call(b, owner, null, OWNER);
    }

    private int violations(String who) {
        String sql = "select count(*) from permission_violations where `rule` = 'STORE_SCOPE_VIOLATION' and user_email = ?";
        TransactionTemplate tx = new TransactionTemplate(transactionManager);
        tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        return tx.execute(s -> jdbc.queryForObject(sql, Integer.class, who));
    }

    private int notices(String who) {
        String sql = "select count(*) from permission_violations where `rule` = 'STORE_FALLBACK_ONLY_STORE' and user_email = ?";
        TransactionTemplate tx = new TransactionTemplate(transactionManager);
        tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        return tx.execute(s -> jdbc.queryForObject(sql, Integer.class, who));
    }

    private <T> List<T> read(MvcResult r, String path) throws Exception {
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return JsonPath.read(r.getResponse().getContentAsString(), path);
    }

    private boolean has(List<Integer> ids, long id) {
        return ids.stream().anyMatch(i -> i.longValue() == id);
    }

    private String message(MvcResult r) throws Exception {
        return JsonPath.read(r.getResponse().getContentAsString(), "$.message");
    }

    // ── Part A: the shared resolution order, over HTTP ──────────────────

    private MockHttpServletRequestBuilder poRequest(Long storeId) {
        return post("/api/purchase-orders").contentType(MediaType.APPLICATION_JSON).content(
                "{ \"supplierId\": %d, %s\"lines\": [ { \"productId\": %d, \"quantity\": 2, \"unitCost\": 3 } ] }".formatted(
                        supplier.getId(), storeId == null ? "" : "\"storeId\": " + storeId + ", ", product.getId()));
    }

    @Test
    void anOwnerWithNoStoreSent_inAManyStoreDatabase_isToldToChooseAStore() throws Exception {
        MvcResult r = call(poRequest(null), owner, null, OWNER);
        assertEquals(400, r.getResponse().getStatus());
        assertTrue(message(r).contains("choose a store"), message(r));
    }

    @Test
    void anOwnerWhoChoosesAStore_usesThatStore_withoutAViolation() throws Exception {
        mode("ENFORCE");
        MvcResult r = call(poRequest(storeB.getId()), owner, null, OWNER);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(storeB.getId().longValue(), ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.storeId")).longValue());
        assertEquals(0, violations(owner.getEmail()));
    }

    @Test
    void aUserWithNoMembership_inAManyStoreDatabase_gets400_chooseAStore() throws Exception {
        MvcResult r = call(poRequest(null), none);
        assertEquals(400, r.getResponse().getStatus());
        assertTrue(message(r).contains("choose a store"), message(r));
        assertEquals(0, notices(none.getEmail()), "no fallback when there are several stores");
    }

    // ── receipts and sales ──────────────────────────────────────────────

    @Test
    void aReceiptOfAnotherStore_inAudit_isShownAndLogged_inEnforce_is403() throws Exception {
        mode("AUDIT");
        assertEquals(200, call(get("/api/pos/sales/{id}", saleB.getId()), onlyA).getResponse().getStatus());
        assertEquals(1, violations(onlyA.getEmail()));
        assertEquals(200, call(get("/api/pos/sales/{id}/receipt", saleB.getId()), onlyA).getResponse().getStatus());
        assertEquals(2, violations(onlyA.getEmail()));
        mode("ENFORCE");
        assertEquals(403, call(get("/api/pos/sales/{id}", saleB.getId()), onlyA).getResponse().getStatus());
        assertEquals(403, call(get("/api/pos/sales/{id}/receipt", saleB.getId()), onlyA).getResponse().getStatus());
        assertEquals(403, call(get("/api/pos/sales/{id}/invoice.pdf", saleB.getId()), onlyA).getResponse().getStatus());
    }

    @Test
    void aReceiptOfTheCallersOwnStore_isNotLogged() throws Exception {
        mode("ENFORCE");
        assertEquals(200, call(get("/api/pos/sales/{id}", saleA.getId()), onlyA).getResponse().getStatus());
        assertEquals(200, call(get("/api/pos/sales/{id}/receipt", saleA.getId()), onlyA).getResponse().getStatus());
        assertEquals(0, violations(onlyA.getEmail()));
    }

    @Test
    void anOwnerReadsAnyReceipt_withoutALog() throws Exception {
        mode("ENFORCE");
        assertEquals(200, asOwner(get("/api/pos/sales/{id}", saleB.getId())).getResponse().getStatus());
        assertEquals(200, asOwner(get("/api/pos/sales/{id}/receipt", saleA.getId())).getResponse().getStatus());
        assertEquals(0, violations(owner.getEmail()));
    }

    @Test
    void aBoundDeviceReadsOnlyItsStoresReceipts_evenForAMemberOfBoth() throws Exception {
        mode("ENFORCE");
        String terminalA = terminals.forStore(storeA.getId());
        assertEquals(200, call(get("/api/pos/sales/{id}", saleA.getId()), both, terminalA).getResponse().getStatus());
        assertEquals(403, call(get("/api/pos/sales/{id}", saleB.getId()), both, terminalA).getResponse().getStatus());
    }

    @Test
    void theReceiptList_inEnforce_isTheCallersStore_inAudit_everythingWithTheExcessLogged() throws Exception {
        mode("ENFORCE");
        List<Integer> mine = read(call(get("/api/pos/sales").param("status", "PAID"), onlyA), "$[*].id");
        assertTrue(has(mine, saleA.getId()));
        assertTrue(!has(mine, saleB.getId()));
        mode("AUDIT");
        List<Integer> all = read(call(get("/api/pos/sales").param("status", "PAID"), onlyA), "$[*].id");
        assertTrue(has(all, saleA.getId()) && has(all, saleB.getId()));
        assertTrue(violations(onlyA.getEmail()) >= 1);
    }

    @Test
    void theReceiptList_ownerSeesBoth_andMayFilterByStore() throws Exception {
        mode("ENFORCE");
        List<Integer> everything = read(asOwner(get("/api/pos/sales").param("status", "PAID")), "$[*].id");
        assertTrue(has(everything, saleA.getId()) && has(everything, saleB.getId()));
        List<Integer> onlyB = read(asOwner(get("/api/pos/sales").param("status", "PAID").param("storeId", String.valueOf(storeB.getId()))), "$[*].id");
        assertTrue(has(onlyB, saleB.getId()) && !has(onlyB, saleA.getId()));
        assertEquals(0, violations(owner.getEmail()));
    }

    @Test
    void theReceiptList_filteredToAnotherStore_is403InEnforce() throws Exception {
        mode("ENFORCE");
        assertEquals(403, call(get("/api/pos/sales").param("storeId", String.valueOf(storeB.getId())), onlyA).getResponse().getStatus());
    }

    // ── shifts ──────────────────────────────────────────────────────────

    @Test
    void shifts_inEnforce_areTheCallersStores_inAudit_all_withTheExcessLogged() throws Exception {
        mode("ENFORCE");
        for (String path : List.of("/api/shifts", "/api/shifts/history")) {
            List<Integer> mine = read(call(get(path), onlyA), "$[*].id");
            assertTrue(has(mine, shiftA.getId()) && !has(mine, shiftB.getId()), path);
        }
        mode("AUDIT");
        List<Integer> all = read(call(get("/api/shifts"), onlyA), "$[*].id");
        assertTrue(has(all, shiftA.getId()) && has(all, shiftB.getId()));
        assertTrue(violations(onlyA.getEmail()) >= 1);
    }

    @Test
    void pendingApproval_isScopedToo() throws Exception {
        shiftA.setStatus("PENDING_APPROVAL");
        shiftB.setStatus("PENDING_APPROVAL");
        shiftRepository.saveAndFlush(shiftA);
        shiftRepository.saveAndFlush(shiftB);
        mode("ENFORCE");
        List<Integer> mine = read(call(get("/api/shifts/pending-approval"), onlyA), "$[*].id");
        assertTrue(has(mine, shiftA.getId()) && !has(mine, shiftB.getId()));
        List<Integer> all = read(asOwner(get("/api/shifts/pending-approval")), "$[*].id");
        assertTrue(has(all, shiftA.getId()) && has(all, shiftB.getId()));
    }

    @Test
    void shifts_ownerMayFilter_andAMemberMayNotFilterToAnotherStore() throws Exception {
        mode("ENFORCE");
        List<Integer> onlyB = read(asOwner(get("/api/shifts").param("storeId", String.valueOf(storeB.getId()))), "$[*].id");
        assertTrue(has(onlyB, shiftB.getId()) && !has(onlyB, shiftA.getId()));
        assertEquals(403, call(get("/api/shifts").param("storeId", String.valueOf(storeB.getId())), onlyA).getResponse().getStatus());
    }

    // ── reports ─────────────────────────────────────────────────────────

    private MockHttpServletRequestBuilder monthly() {
        return get("/api/reports/monthly").param("year", String.valueOf(LocalDate.now().getYear()));
    }

    private int monthlyCount(MvcResult r) throws Exception {
        List<Integer> counts = read(r, "$[*].count");
        return counts.stream().mapToInt(Integer::intValue).sum();
    }

    private MockHttpServletRequestBuilder salesReport(Long storeId) {
        MockHttpServletRequestBuilder b = get("/api/reports/sales").param("from", LocalDate.now().minusDays(1).toString())
                .param("to", LocalDate.now().plusDays(1).toString());
        return storeId == null ? b : b.param("storeId", String.valueOf(storeId));
    }

    @Test
    void aReportWithNoStoreSent_defaultsToTheCallersStore_evenWhenTheReportHasNoStoreParameter() throws Exception {
        mode("ENFORCE");
        int everything = monthlyCount(asOwner(monthly()));
        assertTrue(everything >= 2);
        int mine = monthlyCount(call(monthly(), onlyA));
        assertEquals(1, mine, "only store A's sale is counted");
        assertEquals(1, monthlyCount(call(monthly(), both, terminals.forStore(storeB.getId()))), "a device bound to B defaults to B");
    }

    @Test
    void aReportForAnotherStore_isLoggedInAudit_andRefusedInEnforce() throws Exception {
        mode("AUDIT");
        assertEquals(200, call(salesReport(storeB.getId()), onlyA).getResponse().getStatus());
        assertTrue(violations(onlyA.getEmail()) >= 1);
        mode("ENFORCE");
        assertEquals(403, call(salesReport(storeB.getId()), onlyA).getResponse().getStatus());
        assertEquals(403, call(get("/api/reports/sales-by-item").param("from", LocalDate.now().toString()).param("to", LocalDate.now().toString())
                .param("storeId", String.valueOf(storeB.getId())), onlyA).getResponse().getStatus());
    }

    @Test
    void anOwner_seesAllStores_orOne() throws Exception {
        mode("ENFORCE");
        int all = monthlyCount(asOwner(monthly()));
        int b = monthlyCount(asOwner(monthly().param("storeId", String.valueOf(storeB.getId()))));
        assertEquals(1, b);
        assertTrue(all > b);
        assertEquals(200, asOwner(salesReport(null)).getResponse().getStatus());
        assertEquals(0, violations(owner.getEmail()));
    }

    @Test
    void aMemberOfSeveralStores_withNoStoreSent_mustChooseInEnforce_andIsLoggedInAudit() throws Exception {
        mode("ENFORCE");
        MvcResult r = call(monthly(), both);
        assertEquals(400, r.getResponse().getStatus());
        assertTrue(message(r).contains("choose a store"), message(r));
        mode("AUDIT");
        assertEquals(200, call(monthly(), both).getResponse().getStatus());
        assertTrue(violations(both.getEmail()) >= 1);
        // choosing one works
        mode("ENFORCE");
        assertEquals(1, monthlyCount(call(monthly().param("storeId", String.valueOf(storeB.getId())), both)));
    }

    @Test
    void reportsWithNoStoreInTheirData_areNotScoped() throws Exception {
        // finance reports have no store column: they answer as before for everyone (listed in the report as "not scopable yet")
        mode("ENFORCE");
        assertEquals(200, call(get("/api/reports/expense").param("from", LocalDate.now().toString()).param("to", LocalDate.now().toString()), onlyA)
                .getResponse().getStatus());
    }

    // ── remaining purchasing lists ──────────────────────────────────────

    @Test
    void legacyPurchases_areScoped() throws Exception {
        long inA = fx.purchase(storeA, product, "1", "2").getId();
        long inB = fx.purchase(storeB, product, "1", "2").getId();
        mode("ENFORCE");
        List<Integer> mine = read(call(get("/api/purchases"), onlyA), "$[*].id");
        assertTrue(has(mine, inA) && !has(mine, inB));
        List<Integer> all = read(asOwner(get("/api/purchases")), "$[*].id");
        assertTrue(has(all, inA) && has(all, inB));
        List<Integer> onlyBRows = read(asOwner(get("/api/purchases").param("storeId", String.valueOf(storeB.getId()))), "$[*].id");
        assertTrue(has(onlyBRows, inB) && !has(onlyBRows, inA));
        mode("AUDIT");
        List<Integer> audit = read(call(get("/api/purchases"), onlyA), "$[*].id");
        assertTrue(has(audit, inB));
        assertTrue(violations(onlyA.getEmail()) >= 1);
    }

    @Test
    void rfqs_areScoped() throws Exception {
        for (Store s : List.of(storeA, storeB)) {
            assertEquals(200, call(post("/api/purchase-rfqs").contentType(MediaType.APPLICATION_JSON).content(
                    "{ \"supplierId\": %d, \"storeId\": %d, \"lines\": [ { \"productId\": %d, \"quantity\": 2, \"estimatedUnitCost\": 3 } ] }"
                            .formatted(supplier.getId(), s.getId(), product.getId())), both, terminals.forStore(s.getId())).getResponse().getStatus());
        }
        mode("ENFORCE");
        List<Integer> mine = read(call(get("/api/purchase-rfqs"), onlyA), "$[*].storeId");
        assertTrue(has(mine, storeA.getId()) && !has(mine, storeB.getId()));
        List<Integer> filtered = read(asOwner(get("/api/purchase-rfqs").param("storeId", String.valueOf(storeB.getId()))), "$[*].storeId");
        assertTrue(has(filtered, storeB.getId()) && !has(filtered, storeA.getId()));
    }

    @Test
    void supplierInvoices_andGoodsReceipts_listsAreScopedLikeOrders() throws Exception {
        mode("ENFORCE");
        assertEquals(200, call(get("/api/supplier-invoices"), onlyA).getResponse().getStatus());
        assertEquals(200, call(get("/api/supplier-invoices").param("page", "0"), onlyA).getResponse().getStatus());
        assertEquals(200, call(get("/api/goods-receipts"), onlyA).getResponse().getStatus());
        assertEquals(403, call(get("/api/goods-receipts").param("storeId", String.valueOf(storeB.getId())), onlyA).getResponse().getStatus());
        assertEquals(403, call(get("/api/supplier-invoices").param("storeId", String.valueOf(storeB.getId())), onlyA).getResponse().getStatus());
    }
}
