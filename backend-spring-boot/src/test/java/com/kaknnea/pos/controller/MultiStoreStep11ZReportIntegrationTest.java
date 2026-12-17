package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.service.ZReportService;
import java.math.BigDecimal;
import java.util.List;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionTemplate;

/**
 * Multi-store step 11 (decision 36): the Z Report is per store - it covers one store's shift, has its own number counter, shows the store header
 * and can only be read by someone who may use that store. The store that has produced Z Reports keeps today's counter and format
 * ({@code Z-2026-000001}); another store numbers {@code <its prefix>Z-2026-000001} from its own counter.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class MultiStoreStep11ZReportIntegrationTest {

    private static final String[] MGR = {"ROLE_MANAGER", "PERM_REPORTS_VIEW", "PERM_POS_SALE"};
    private static final String[] BOSS = {"ROLE_OWNER", "PERM_POS_SALE", "PERM_SETTINGS_MANAGE", "PERM_REPORTS_VIEW", "PERM_SHIFT_MANAGE",
            "PERM_TABLE_MANAGE", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE", "PERM_STORE_MANAGE"};
    private static final java.util.regex.Pattern LEGACY = java.util.regex.Pattern.compile("Z-\\d{4}-\\d{6}");

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private PlatformTransactionManager transactionManager;
    @Autowired private jakarta.persistence.EntityManager em;
    @Autowired private ZReportService zReports;
    @Autowired private com.kaknnea.pos.repository.ShiftRepository shifts;

    private Phase1Fixtures fx;
    private Store storeA;
    private Store storeB;
    private User mgrA;
    private User mgrB;
    private User owner;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        storeA = fx.store("Ms11 A");
        storeB = fx.store("Ms11 B");
        mgrA = fx.member("s11mgrA", storeA);
        mgrB = fx.member("s11mgrB", storeB);
        owner = fx.user("s11owner");
        prefix(storeA, "KA-");
        prefix(storeB, "KB-");
        jdbc.update("update business_settings set business_name = 'Company Cafe', address = 'Company street 1', phone = '011 111'");
        em.clear();
        SecurityContextHolder.clearContext();
    }

    @AfterEach
    void cleanUp() {
        SecurityContextHolder.clearContext();
        TransactionTemplate tx = new TransactionTemplate(transactionManager);
        tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        tx.executeWithoutResult(s -> {
            for (Long id : jdbc.queryForList("select id from permission_violations where user_email like '%@phase1.test'", Long.class)) {
                jdbc.update("delete from permission_violations where id = ?", id);
            }
        });
    }

    private void prefix(Store s, String prefix) {
        jdbc.update("insert into store_settings (store_id, invoice_prefix) values (?, ?) on duplicate key update invoice_prefix = ?", s.getId(), prefix, prefix);
        // a store of this test is also given its own header
        jdbc.update("update store_settings set display_name = ?, address = ?, phone = ? where store_id = ?", s.getName() + " Cafe", s.getName() + " street", "012 " + s.getId(), s.getId());
    }

    private void mode(String value) {
        jdbc.update("update system_settings set setting_value = ? where setting_key = 'security.enforcement_mode'", value);
    }

    private MvcResult call(MockHttpServletRequestBuilder b, User who, String... authorities) throws Exception {
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, authorities.length == 0 ? MGR : authorities))).andReturn();
    }

    private String ok(MvcResult r) throws Exception {
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return r.getResponse().getContentAsString();
    }

    private int violations(String who) {
        TransactionTemplate tx = new TransactionTemplate(transactionManager);
        tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        return tx.execute(s -> jdbc.queryForObject("select count(*) from permission_violations where `rule` = 'STORE_SCOPE_VIOLATION' and user_email = ?", Integer.class, who));
    }

    /** A shift of {@code store} that holds one cash sale of {@code amount}, closed and given its Z Report; returns the shift id. */
    private long closedShiftWithSale(Store store, String amount) {
        Shift s = new Shift();
        s.setOpenedBy(owner);
        s.setStore(store);
        s.setStatus("OPEN");
        s.setOpeningCash(BigDecimal.ZERO);
        s = shifts.saveAndFlush(s);
        jdbc.update("insert into sales (status, order_source, subtotal, discount_amount, tax_rate, tax_amount, grand_total, total_amount, paid_amount, change_amount,"
                + " shift_id, store_id, created_at, updated_at) values ('PAID', 'POS', ?, 0, 0, 0, ?, ?, ?, 0, ?, ?, now(), now())", amount, amount, amount, amount, s.getId(), store.getId());
        long saleId = jdbc.queryForObject("select max(id) from sales", Long.class);
        jdbc.update("insert into payments (sale_id, shift_id, method, amount, status, created_at, updated_at) values (?, ?, 'CASH', ?, 'COMPLETED', now(), now())", saleId, s.getId(), amount);
        em.clear();
        s = shifts.findById(s.getId()).orElseThrow();
        s.setStatus("CLOSED");
        s.setClosedAt(java.time.Instant.now());
        s.setClosedBy(owner);
        s.setClosingCash(new BigDecimal(amount));
        s.setExpectedCash(new BigDecimal(amount));
        s.setVariance(BigDecimal.ZERO);
        shifts.saveAndFlush(s);
        zReports.finalizeShift(s, new ZReportService.Finalization("CASHIER_CLOSE", null, null, null, new BigDecimal("10.00"), 0, 0, BigDecimal.ZERO));
        em.flush();
        return s.getId();
    }

    private String numberOf(long shiftId) {
        return jdbc.queryForObject("select report_number from shift_z_reports where shift_id = ?", String.class, shiftId);
    }

    // ── numbers ─────────────────────────────────────────────────────────

    @Test
    void theFirstStoreToCloseKeepsTodaysFormat_anotherStoreGetsItsPrefix() {
        long a = closedShiftWithSale(storeA, "10");
        long b = closedShiftWithSale(storeB, "20");
        assertTrue(LEGACY.matcher(numberOf(a)).matches(), "the store that produced Z Reports keeps Z-yyyy-nnnnnn: " + numberOf(a));
        assertTrue(numberOf(b).matches("KB-Z-\\d{4}-000001"), "the other store: its prefix, its own counter from 1: " + numberOf(b));
    }

    @Test
    void theCountersAreIndependent() {
        long a1 = closedShiftWithSale(storeA, "10");
        long b1 = closedShiftWithSale(storeB, "10");
        long b2 = closedShiftWithSale(storeB, "10");
        long a2 = closedShiftWithSale(storeA, "10");
        assertTrue(numberOf(b1).endsWith("-000001") && numberOf(b2).endsWith("-000002"), numberOf(b1) + " " + numberOf(b2));
        long first = Long.parseLong(numberOf(a1).substring(numberOf(a1).length() - 6));
        long second = Long.parseLong(numberOf(a2).substring(numberOf(a2).length() - 6));
        assertEquals(first + 1, second, "store B's reports did not move store A's counter");
    }

    @Test
    void aStoreWithoutAPrefix_stillGetsADistinctNumber() {
        long a = closedShiftWithSale(storeA, "10"); // claims today's counter
        jdbc.update("update store_settings set invoice_prefix = null where store_id = ?", storeB.getId());
        em.clear();
        long b = closedShiftWithSale(storeB, "10");
        assertTrue(numberOf(b).matches("S" + storeB.getId() + "-Z-\\d{4}-000001"), "falls back to S<id>-: " + numberOf(b));
        assertNotEquals(numberOf(a), numberOf(b));
    }

    // ── the content: one store ──────────────────────────────────────────

    @Test
    void theZReportOfStoreA_excludesStoreBsSales_andShowsTheStoreHeader() throws Exception {
        long a = closedShiftWithSale(storeA, "10");
        long b = closedShiftWithSale(storeB, "70");
        String za = ok(call(get("/api/shifts/{id}/z-report", a), owner, BOSS));
        String zb = ok(call(get("/api/shifts/{id}/z-report", b), owner, BOSS));
        assertEquals(0, new BigDecimal("10").compareTo(new BigDecimal(JsonPath.read(za, "$.sales.grossSales").toString())), za);
        assertEquals(0, new BigDecimal("70").compareTo(new BigDecimal(JsonPath.read(zb, "$.sales.grossSales").toString())));
        assertEquals(storeA.getName(), JsonPath.read(za, "$.shift.storeName"));
        assertEquals(storeA.getName() + " Cafe", JsonPath.read(za, "$.storeHeader.businessName"));
        assertEquals(storeA.getName() + " street", JsonPath.read(za, "$.storeHeader.address"));
        assertEquals(storeB.getName() + " Cafe", JsonPath.read(zb, "$.storeHeader.businessName"));
    }

    // ── who may read ────────────────────────────────────────────────────

    @Test
    void aStoreAUser_cannotReadStoreBsZReport_inEnforce_andIsLoggedInAudit() throws Exception {
        long a = closedShiftWithSale(storeA, "10");
        long b = closedShiftWithSale(storeB, "10");
        mode("ENFORCE");
        assertEquals(200, call(get("/api/shifts/{id}/z-report", a), mgrA).getResponse().getStatus());
        assertEquals(403, call(get("/api/shifts/{id}/z-report", b), mgrA).getResponse().getStatus());
        mode("AUDIT");
        int before = violations(mgrA.getEmail());
        assertEquals(200, call(get("/api/shifts/{id}/z-report", b), mgrA).getResponse().getStatus());
        assertTrue(violations(mgrA.getEmail()) > before, "AUDIT logs it");
    }

    @Test
    void anAllStoresUser_readsAnyStoresZReport() throws Exception {
        long b = closedShiftWithSale(storeB, "10");
        mode("ENFORCE");
        assertEquals(200, call(get("/api/shifts/{id}/z-report", b), owner, BOSS).getResponse().getStatus());
    }

    @Test
    void theHistoryList_inEnforce_isTheCallersStore_andAnAllStoresUserMayFilter() throws Exception {
        long a = closedShiftWithSale(storeA, "10");
        long b = closedShiftWithSale(storeB, "10");
        mode("ENFORCE");
        List<Integer> mine = JsonPath.read(ok(call(get("/api/shifts/z-report/history"), mgrA)), "$[*].shiftId");
        assertTrue(mine.stream().anyMatch(i -> i.longValue() == a) && mine.stream().noneMatch(i -> i.longValue() == b));
        List<Integer> all = JsonPath.read(ok(call(get("/api/shifts/z-report/history"), owner, BOSS)), "$[*].shiftId");
        assertTrue(all.stream().anyMatch(i -> i.longValue() == a) && all.stream().anyMatch(i -> i.longValue() == b));
        List<Integer> onlyB = JsonPath.read(ok(call(get("/api/shifts/z-report/history").param("storeId", String.valueOf(storeB.getId())), owner, BOSS)), "$[*].shiftId");
        assertTrue(onlyB.stream().anyMatch(i -> i.longValue() == b) && onlyB.stream().noneMatch(i -> i.longValue() == a));
        assertEquals(403, call(get("/api/shifts/z-report/history").param("storeId", String.valueOf(storeB.getId())), mgrA).getResponse().getStatus());
    }

    @Test
    void theListItemShowsTheStoreName() throws Exception {
        long a = closedShiftWithSale(storeA, "10");
        List<String> names = JsonPath.read(ok(call(get("/api/shifts/z-report/history"), owner, BOSS)), "$[?(@.shiftId==" + a + ")].storeName");
        assertEquals(List.of(storeA.getName()), names);
        assertFalse(names.isEmpty());
        assertNull(null);
    }
}
