package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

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
 * Multi-store step 12: the store daily close (decision 38), the end-of-day run for one store, the customer credit split in SQL (no row cap), month-total category breakdown. (Z helpers of step 11.)
 * (Step 11: the Z Report is per store - it covers one store's shift, has its own number counter, shows the store header
 * and can only be read by someone who may use that store. The store that has produced Z Reports keeps today's counter and format
 * ({@code Z-2026-000001}); another store numbers {@code <its prefix>Z-2026-000001} from its own counter.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class MultiStoreStep12IntegrationTest {

    private static final String[] MGR = {"ROLE_MANAGER", "PERM_REPORTS_VIEW", "PERM_POS_SALE", "PERM_OWNER_REPORT_VIEW", "PERM_CUSTOMER_MANAGE"};
    private static final String[] BOSS = {"ROLE_OWNER", "PERM_POS_SALE", "PERM_SETTINGS_MANAGE", "PERM_REPORTS_VIEW", "PERM_SHIFT_MANAGE",
            "PERM_TABLE_MANAGE", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE", "PERM_STORE_MANAGE", "PERM_OWNER_REPORT_VIEW", "PERM_EXPENSE_MANAGE", "PERM_CUSTOMER_MANAGE"};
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
        jdbc.update("insert into cash_events (shift_id, sale_id, user_id, type, amount, created_at) values (?, ?, ?, 'SALE_CASH', ?, now())", s.getId(), saleId, owner.getId(), amount);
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

    @Autowired private com.kaknnea.pos.repository.CustomerRepository customers;
    @Autowired private com.kaknnea.pos.repository.ExpenseCategoryRepository expenseCategories;

    private String today() {
        return com.kaknnea.pos.util.BusinessTime.today().toString();
    }

    private BigDecimal d(Object o) {
        return new BigDecimal(o.toString());
    }

    private MockHttpServletRequestBuilder close(Store s) {
        return get("/api/shifts/daily-close").param("date", today()).param("storeId", String.valueOf(s.getId()));
    }

    // ── store daily close (decision 38) ─────────────────────────────────

    private void voidSaleIn(long shiftId, Store st, String amount) {
        jdbc.update("insert into sales (status, order_source, subtotal, discount_amount, tax_rate, tax_amount, grand_total, total_amount, paid_amount, change_amount,"
                + " shift_id, store_id, created_at, updated_at) values ('VOID', 'POS', ?, 0, 0, 0, ?, ?, 0, 0, ?, ?, now(), now())", amount, amount, amount, shiftId, st.getId());
    }

    @Test
    void theDailyClose_combinesAllTheStoresShiftsOfTheDay() throws Exception {
        long a1 = closedShiftWithSale(storeA, "10");
        long a2 = closedShiftWithSale(storeA, "20");
        long b1 = closedShiftWithSale(storeB, "70");
        voidSaleIn(a1, storeA, "5");
        String a = ok(call(close(storeA), owner, BOSS));
        assertEquals(storeA.getName(), JsonPath.read(a, "$.storeName"));
        assertEquals(2, ((Number) JsonPath.read(a, "$.shiftCount")).intValue());
        assertEquals(0, d(30).compareTo(d(JsonPath.read(a, "$.sales.grossSales"))), a);
        assertEquals(0, d(30).compareTo(d(JsonPath.read(a, "$.payments.total"))));
        assertEquals(0, d(30).compareTo(d(((List<?>) JsonPath.read(a, "$.payments.byMethod[?(@.method=='CASH')].total")).get(0))));
        assertEquals(0, d(0).compareTo(d(JsonPath.read(a, "$.cashDrawer.openingCash"))), "the drawer sections are added up too");
        assertEquals(1, ((Number) JsonPath.read(a, "$.voids.count")).intValue());
        assertEquals(0, d(5).compareTo(d(JsonPath.read(a, "$.voids.total"))));
        List<String> numbers = JsonPath.read(a, "$.shiftReports[*].reportNumber");
        assertTrue(numbers.contains(numberOf(a1)) && numbers.contains(numberOf(a2)) && !numbers.contains(numberOf(b1)), numbers.toString());
        assertEquals(storeA.getName() + " Cafe", JsonPath.read(a, "$.storeHeader.businessName"));
        assertEquals(0, d(70).compareTo(d(JsonPath.read(ok(call(close(storeB), owner, BOSS)), "$.sales.grossSales"))));
    }

    @Test
    void anAllStoresUser_withNoStore_getsEveryStoresCloseAndTheTotal() throws Exception {
        closedShiftWithSale(storeA, "10");
        closedShiftWithSale(storeB, "70");
        String all = ok(call(get("/api/shifts/daily-close").param("date", today()), owner, BOSS));
        BigDecimal parts = d(0);
        for (Object o : (List<?>) JsonPath.read(all, "$.byStore[*].sales.grossSales")) {
            parts = parts.add(d(o));
        }
        assertEquals(0, d(JsonPath.read(all, "$.sales.grossSales")).compareTo(parts), "total = sum of the stores");
        assertTrue(d(JsonPath.read(all, "$.sales.grossSales")).compareTo(d(80)) >= 0);
        assertEquals(1, ((List<?>) JsonPath.read(all, "$.byStore[?(@.storeId==" + storeA.getId() + ")]")).size());
    }

    @Test
    void aStoreAUser_getsTheirOwnStoresClose_andCannotReadStoreBs() throws Exception {
        closedShiftWithSale(storeA, "10");
        closedShiftWithSale(storeB, "70");
        mode("ENFORCE");
        assertEquals(0, d(10).compareTo(d(JsonPath.read(ok(call(get("/api/shifts/daily-close").param("date", today()), mgrA)), "$.sales.grossSales"))), "no store sent: their own");
        assertEquals(403, call(close(storeB), mgrA).getResponse().getStatus());
        mode("AUDIT");
        int before = violations(mgrA.getEmail());
        assertEquals(200, call(close(storeB), mgrA).getResponse().getStatus());
        assertTrue(violations(mgrA.getEmail()) > before);
    }

    @Test
    void aDayWithNoShift_isAnEmptyClose() throws Exception {
        String empty = ok(call(get("/api/shifts/daily-close").param("date", "2001-01-01").param("storeId", String.valueOf(storeA.getId())), owner, BOSS));
        assertEquals(0, ((Number) JsonPath.read(empty, "$.shiftCount")).intValue());
        assertEquals(0, d(0).compareTo(d(JsonPath.read(empty, "$.sales.grossSales"))));
    }

    // ── end-of-day for one store ────────────────────────────────────────

    @Test
    void theEndOfDayRun_canBeForOneStore() throws Exception {
        String day = "2018-03-03";
        ok(call(post("/api/owner/eod/run").param("date", day).param("storeId", String.valueOf(storeA.getId())), mgrA));
        em.flush();
        assertEquals(1, jdbc.queryForObject("select count(*) from eod_snapshots where eod_date = ? and store_id = ?", Integer.class, day, storeA.getId()));
        assertEquals(0, jdbc.queryForObject("select count(*) from eod_snapshots where eod_date = ? and (store_id is null or store_id = ?)", Integer.class, day, storeB.getId()));
        mode("ENFORCE");
        assertEquals(403, call(post("/api/owner/eod/run").param("date", day).param("storeId", String.valueOf(storeB.getId())), mgrA).getResponse().getStatus());
        assertEquals(403, call(post("/api/owner/eod/run").param("date", day), mgrA).getResponse().getStatus(), "all stores needs access to every store");
        // all-stores users can still run everything; the store whose snapshot is complete is left alone
        ok(call(post("/api/owner/eod/run").param("date", day), owner, BOSS));
        em.flush();
        assertEquals(1, jdbc.queryForObject("select count(*) from eod_snapshots where eod_date = ? and store_id = ?", Integer.class, day, storeA.getId()));
        assertEquals(1, jdbc.queryForObject("select count(*) from eod_snapshots where eod_date = ? and store_id is null", Integer.class, day));
    }

    @Test
    void runningOneStoreTwice_isRefused() throws Exception {
        String day = "2018-03-04";
        ok(call(post("/api/owner/eod/run").param("date", day).param("storeId", String.valueOf(storeA.getId())), owner, BOSS));
        em.flush();
        assertEquals(400, call(post("/api/owner/eod/run").param("date", day).param("storeId", String.valueOf(storeA.getId())), owner, BOSS).getResponse().getStatus());
    }

    // ── customer credit split in SQL ────────────────────────────────────

    @Test
    void theCreditSplit_isNotCappedAtTwentyThousandRows() throws Exception {
        com.kaknnea.pos.domain.Customer c = new com.kaknnea.pos.domain.Customer();
        c.setCustomerCode("MS12" + System.nanoTime() % 100000000L);
        c.setNameEn("Ms12 c");
        c.setNameKm("Ms12 c");
        c.setCreditLimit(new BigDecimal("1000"));
        c = customers.saveAndFlush(c);
        long ca = shiftFor(storeA);
        long cb = shiftFor(storeB);
        String sql = "insert into sales (status, order_source, subtotal, discount_amount, tax_rate, tax_amount, grand_total, total_amount, paid_amount, change_amount,"
                + " shift_id, store_id, customer_id, created_at, updated_at) values ('CREDIT', 'POS', 2, 0, 0, 0, 2, 2, 1, 0, ?, ?, ?, now(), now())";
        final long cust = c.getId();
        List<Object[]> rows = new java.util.ArrayList<>();
        for (int i = 0; i < 25_000; i++) {
            boolean inA = i % 5 != 0; // 20 000 in A, 5 000 in B
            rows.add(new Object[] {inA ? ca : cb, (inA ? storeA : storeB).getId(), cust});
        }
        jdbc.batchUpdate(sql, rows);
        String all = ok(call(get("/api/finance/ar-summary"), owner, BOSS));
        BigDecimal a = d(((List<?>) JsonPath.read(all, "$.byStore[?(@.storeId==" + storeA.getId() + ")].outstanding")).get(0));
        BigDecimal b = d(((List<?>) JsonPath.read(all, "$.byStore[?(@.storeId==" + storeB.getId() + ")].outstanding")).get(0));
        assertEquals(0, d(20_000).compareTo(a), "20 000 credit sales of 1 owed in store A");
        assertEquals(0, d(5_000).compareTo(b));
        assertTrue(((Number) JsonPath.read(all, "$.invoiceCount")).intValue() >= 25_000, "the count is not capped");
        assertTrue(((List<?>) JsonPath.read(all, "$.invoices")).size() <= 200, "the detail list stays short");
        mode("ENFORCE");
        String mine = ok(call(get("/api/finance/ar-summary"), mgrA));
        assertEquals(20_000, ((Number) JsonPath.read(mine, "$.storeActivity.invoiceCount")).intValue());
    }

    private long shiftFor(Store st) {
        Shift s = new Shift();
        s.setOpenedBy(owner);
        s.setStore(st);
        s.setStatus("CLOSED");
        s.setOpeningCash(BigDecimal.ZERO);
        return shifts.saveAndFlush(s).getId();
    }

    // ── month totals by category ────────────────────────────────────────

    @Test
    void theMonthTotals_haveARealCategoryBreakdown_thatFollowsTheStore() throws Exception {
        com.kaknnea.pos.domain.ExpenseCategory rent = new com.kaknnea.pos.domain.ExpenseCategory();
        rent.setNameEn("Ms12 rent");
        rent.setNameKm("Ms12 rent");
        rent.setActive(true);
        long rentId = expenseCategories.saveAndFlush(rent).getId();
        for (Object[] row : new Object[][] {{storeA, "40"}, {storeA, "2"}, {storeB, "9"}}) {
            ok(call(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post("/api/expenses").contentType(org.springframework.http.MediaType.APPLICATION_JSON)
                    .content("{ \"expenseDate\": \"" + today() + "\", \"categoryId\": " + rentId + ", \"description\": \"x\", \"amount\": " + row[1] + ", \"storeId\": " + ((Store) row[0]).getId() + " }"), owner, BOSS));
        }
        mode("ENFORCE");
        String a = ok(call(get("/api/expenses/summary"), mgrA));
        assertEquals(0, d(42).compareTo(d(((List<?>) JsonPath.read(a, "$.byCategory[?(@.categoryId==" + rentId + ")].total")).get(0))));
        String b = ok(call(get("/api/expenses/summary"), mgrB));
        assertEquals(0, d(9).compareTo(d(((List<?>) JsonPath.read(b, "$.byCategory[?(@.categoryId==" + rentId + ")].total")).get(0))));
    }

    // ── gaps found by the final review ──────────────────────────────────

    private long saleIn(Store st) {
        long shift = shiftFor(st);
        jdbc.update("insert into sales (status, order_source, subtotal, discount_amount, tax_rate, tax_amount, grand_total, total_amount, paid_amount, change_amount,"
                + " shift_id, store_id, created_at, updated_at) values ('PAID', 'POS', 1, 0, 0, 0, 1, 1, 1, 0, ?, ?, now(), now())", shift, st.getId());
        return jdbc.queryForObject("select max(id) from sales", Long.class);
    }

    @Test
    void theDeliveryNoteList_followsTheStoreOfTheSale() throws Exception {
        long a = saleIn(storeA);
        long b = saleIn(storeB);
        for (long sale : new long[] {a, b}) {
            jdbc.update("insert into delivery_notes (note_number, sale_id, status, delivery_date, created_at) values (?, ?, 'DRAFT', curdate(), now())", "DNX-" + sale, sale);
        }
        mode("ENFORCE");
        List<Integer> mine = JsonPath.read(ok(call(get("/api/delivery-notes"), mgrA, MGR)), "$[*].saleId");
        assertTrue(mine.stream().anyMatch(i -> i.longValue() == a) && mine.stream().noneMatch(i -> i.longValue() == b), "only store A's notes");
        List<Integer> all = JsonPath.read(ok(call(get("/api/delivery-notes"), owner, BOSS)), "$[*].saleId");
        assertTrue(all.stream().anyMatch(i -> i.longValue() == a) && all.stream().anyMatch(i -> i.longValue() == b));
        List<Integer> onlyB = JsonPath.read(ok(call(get("/api/delivery-notes").param("storeId", String.valueOf(storeB.getId())), owner, BOSS)), "$[*].saleId");
        assertTrue(onlyB.stream().anyMatch(i -> i.longValue() == b) && onlyB.stream().noneMatch(i -> i.longValue() == a));
    }

    @Test
    void theDailyZReportPdf_isAuthorizedForTheStore() throws Exception {
        mode("ENFORCE");
        assertEquals(403, call(get("/api/reports/daily-z-report.pdf").param("date", today()).param("storeId", String.valueOf(storeB.getId())), mgrA, MGR).getResponse().getStatus());
        assertEquals(200, call(get("/api/reports/daily-z-report.pdf").param("date", today()).param("storeId", String.valueOf(storeA.getId())), mgrA, MGR).getResponse().getStatus());
    }
}
