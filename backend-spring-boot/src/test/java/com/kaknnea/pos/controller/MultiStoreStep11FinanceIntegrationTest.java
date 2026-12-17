package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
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
 * Multi-store step 11 (finance leftovers): supplier balances per store (through the bill's store), customer credit stays shared but its
 * activity is shown per store (with a combined total), owner end-of-day snapshots per store plus a company total (old ones stay company-wide),
 * month totals that follow the selected store (decision 35), and re-tagging a finance row (decision 34) which is logged.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class MultiStoreStep11FinanceIntegrationTest {

    private static final String[] FIN = {"ROLE_MANAGER", "PERM_REPORTS_VIEW", "PERM_PURCHASE_MANAGE", "PERM_CUSTOMER_MANAGE", "PERM_OWNER_REPORT_VIEW",
            "PERM_EXPENSE_MANAGE", "PERM_EXPENSE_VIEW"};
    private static final String[] BOSS = {"ROLE_OWNER", "PERM_POS_SALE", "PERM_SETTINGS_MANAGE", "PERM_REPORTS_VIEW", "PERM_COST_VIEW", "PERM_EXPENSE_MANAGE",
            "PERM_EXPENSE_VIEW", "PERM_EXPENSE_APPROVE", "PERM_PURCHASE_MANAGE", "PERM_CUSTOMER_MANAGE", "PERM_OWNER_REPORT_VIEW", "PERM_STORE_MANAGE"};
    private static final String DAY = "2019-07-01";

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private PlatformTransactionManager transactionManager;
    @Autowired private jakarta.persistence.EntityManager em;
    @Autowired private com.kaknnea.pos.repository.ShiftRepository shifts;
    @Autowired private com.kaknnea.pos.repository.SupplierInvoiceRepository supplierInvoices;
    @Autowired private com.kaknnea.pos.repository.ExpenseCategoryRepository expenseCategories;
    @Autowired private com.kaknnea.pos.repository.OtherIncomeCategoryRepository incomeCategories;
    @Autowired private com.kaknnea.pos.repository.CustomerRepository customers;

    private Phase1Fixtures fx;
    private Store storeA;
    private Store storeB;
    private User mgrA;
    private User mgrB;
    private User owner;
    private Long expenseCategory;
    private Long incomeCategory;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        storeA = fx.store("Ms11f A");
        storeB = fx.store("Ms11f B");
        mgrA = fx.member("s11fmgrA", storeA);
        mgrB = fx.member("s11fmgrB", storeB);
        owner = fx.user("s11fowner");
        com.kaknnea.pos.domain.ExpenseCategory c = new com.kaknnea.pos.domain.ExpenseCategory();
        c.setNameEn("Ms11 rent");
        c.setNameKm("Ms11 rent");
        c.setActive(true);
        expenseCategory = expenseCategories.saveAndFlush(c).getId();
        com.kaknnea.pos.domain.OtherIncomeCategory ic = new com.kaknnea.pos.domain.OtherIncomeCategory();
        ic.setNameEn("Ms11 tips");
        ic.setNameKm("Ms11 tips");
        ic.setActive(true);
        incomeCategory = incomeCategories.saveAndFlush(ic).getId();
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

    // ── helpers ─────────────────────────────────────────────────────────

    private void mode(String value) {
        jdbc.update("update system_settings set setting_value = ? where setting_key = 'security.enforcement_mode'", value);
    }

    private MvcResult call(MockHttpServletRequestBuilder b, User who, String... authorities) throws Exception {
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, authorities.length == 0 ? FIN : authorities))).andReturn();
    }

    private MvcResult asOwner(MockHttpServletRequestBuilder b) throws Exception {
        return call(b, owner, BOSS);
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

    private BigDecimal d(Object o) {
        return new BigDecimal(o.toString());
    }

    private MockHttpServletRequestBuilder json(MockHttpServletRequestBuilder b, String body) {
        return b.contentType(MediaType.APPLICATION_JSON).content(body);
    }

    private static String store(Store s) {
        return String.valueOf(s.getId());
    }

    // ── supplier balances per store ─────────────────────────────────────

    private com.kaknnea.pos.domain.Supplier supplier;

    private void bill(Store st, String number, String total, String paid) {
        com.kaknnea.pos.domain.SupplierInvoice inv = new com.kaknnea.pos.domain.SupplierInvoice();
        inv.setSupplier(supplier);
        inv.setStore(st);
        inv.setStatus("OPEN");
        inv.setInvoiceNumber(number);
        inv.setInvoiceDate(LocalDate.parse(DAY));
        inv.setSubtotal(new BigDecimal(total));
        inv.setTaxAmount(BigDecimal.ZERO);
        inv.setTotalAmount(new BigDecimal(total));
        inv.setPaidAmount(new BigDecimal(paid));
        inv.setOutstandingAmount(new BigDecimal(total).subtract(new BigDecimal(paid)));
        supplierInvoices.saveAndFlush(inv);
    }

    private BigDecimal outstanding(String body) {
        return d(JsonPath.read(body, "$.totalOutstanding"));
    }

    @Test
    void supplierBalances_followTheStoreOfTheBill() throws Exception {
        supplier = fx.supplier();
        mode("ENFORCE");
        BigDecimal allBefore = outstanding(ok(asOwner(get("/api/finance/ap-summary"))));
        BigDecimal aBefore = outstanding(ok(call(get("/api/finance/ap-summary"), mgrA)));
        bill(storeA, "MS11-A", "100", "0");
        bill(storeB, "MS11-B", "200", "50");
        bill(null, "MS11-C", "30", "0");
        String a = ok(call(get("/api/finance/ap-summary"), mgrA));
        assertEquals(0, aBefore.add(d(100)).compareTo(outstanding(a)), "only store A's bill");
        assertEquals(storeA.getName(), JsonPath.read(a, "$.storeName"));
        assertEquals(0, d(30).compareTo(d(JsonPath.read(a, "$.companyWide.totalOutstanding"))), "the company-wide bill is shown apart");
        List<String> numbers = JsonPath.read(a, "$.invoices[*].invoiceNumber");
        assertTrue(numbers.contains("MS11-A") && !numbers.contains("MS11-B") && !numbers.contains("MS11-C"), numbers.toString());
        String b = ok(call(get("/api/finance/ap-summary"), mgrB));
        assertTrue(((List<?>) JsonPath.read(b, "$.invoices[?(@.invoiceNumber=='MS11-B')]")).size() == 1);
        assertEquals(0, d(150).compareTo(d(((List<?>) JsonPath.read(b, "$.invoices[?(@.invoiceNumber=='MS11-B')].outstandingAmount")).get(0))));
        String all = ok(asOwner(get("/api/finance/ap-summary")));
        assertEquals(0, allBefore.add(d(280)).compareTo(outstanding(all)), "combined: A + B + company-wide");
        BigDecimal parts = d(0);
        for (Object o : (List<?>) JsonPath.read(all, "$.byStore[*].totalOutstanding")) {
            parts = parts.add(d(o));
        }
        assertEquals(0, outstanding(all).compareTo(parts.add(d(JsonPath.read(all, "$.companyWide.totalOutstanding")))), "totals = sum of parts");
        String onlyB = ok(asOwner(get("/api/finance/ap-summary").param("storeId", store(storeB))));
        assertEquals(storeB.getName(), JsonPath.read(onlyB, "$.storeName"));
        assertFalse(((List<String>) JsonPath.read(onlyB, "$.invoices[*].invoiceNumber")).contains("MS11-A"));
    }

    @Test
    void aStoreAUser_cannotAskForStoreBsBalances_inEnforce_andIsLoggedInAudit() throws Exception {
        mode("ENFORCE");
        assertEquals(403, call(get("/api/finance/ap-summary").param("storeId", store(storeB)), mgrA).getResponse().getStatus());
        assertEquals(403, call(get("/api/finance/ap-ledger").param("storeId", store(storeB)), mgrA).getResponse().getStatus());
        assertEquals(403, call(get("/api/finance/ar-summary").param("storeId", store(storeB)), mgrA).getResponse().getStatus());
        mode("AUDIT");
        int before = violations(mgrA.getEmail());
        assertEquals(200, call(get("/api/finance/ap-summary").param("storeId", store(storeB)), mgrA).getResponse().getStatus());
        assertTrue(violations(mgrA.getEmail()) > before);
    }

    @Test
    void theSupplierLedger_followsTheStoreOfTheBill() throws Exception {
        supplier = fx.supplier();
        bill(storeA, "MS11-LA", "100", "0");
        bill(storeB, "MS11-LB", "200", "0");
        mode("ENFORCE");
        List<String> mine = JsonPath.read(ok(call(get("/api/finance/ap-ledger"), mgrA)), "$[*].documentNumber");
        assertTrue(mine.contains("MS11-LA") && !mine.contains("MS11-LB"), mine.toString());
        List<String> all = JsonPath.read(ok(asOwner(get("/api/finance/ap-ledger"))), "$[*].documentNumber");
        assertTrue(all.contains("MS11-LA") && all.contains("MS11-LB"));
    }

    // ── customer credit: shared, activity per store ─────────────────────

    private com.kaknnea.pos.domain.Customer customer;

    private Shift shiftOf(Store st) {
        Shift s = new Shift();
        s.setOpenedBy(owner);
        s.setStore(st);
        s.setStatus("CLOSED");
        s.setOpeningCash(BigDecimal.ZERO);
        return shifts.saveAndFlush(s);
    }

    /** A credit sale of {@code total} (of which {@code paid} was repaid) on DAY, on a shift of {@code store}. */
    private long creditSale(Store st, String total, String paid) {
        Shift s = shiftOf(st);
        jdbc.update("insert into sales (status, order_source, subtotal, discount_amount, tax_rate, tax_amount, grand_total, total_amount, paid_amount, change_amount,"
                + " shift_id, store_id, customer_id, created_at, updated_at) values ('CREDIT', 'POS', ?, 0, 0, 0, ?, ?, ?, 0, ?, ?, ?, ?, ?)",
                total, total, total, paid, s.getId(), st.getId(), customer.getId(), DAY + " 03:00:00", DAY + " 03:00:00");
        return jdbc.queryForObject("select max(id) from sales", Long.class);
    }

    private void aCustomer() {
        customer = new com.kaknnea.pos.domain.Customer();
        customer.setCustomerCode("MS11" + System.nanoTime() % 100000000L);
        customer.setNameEn("Ms11 customer");
        customer.setNameKm("Ms11 customer");
        customer.setCreditLimit(new BigDecimal("1000"));
        customer = customers.saveAndFlush(customer);
    }

    @Test
    void customerCredit_isShared_butItsActivityIsShownPerStore() throws Exception {
        aCustomer();
        long a = creditSale(storeA, "100", "30");
        long b = creditSale(storeB, "40", "0");
        mode("ENFORCE");
        String mine = ok(call(get("/api/finance/ar-summary"), mgrA));
        List<Integer> ids = JsonPath.read(mine, "$.invoices[*].saleId");
        assertTrue(ids.stream().anyMatch(i -> i.longValue() == a) && ids.stream().noneMatch(i -> i.longValue() == b), "only store A's credit sales");
        assertEquals(storeA.getName(), JsonPath.read(mine, "$.storeName"));
        assertEquals(0, d(70).compareTo(d(JsonPath.read(mine, "$.storeActivity.outstanding"))));
        assertEquals(0, d(100).compareTo(d(JsonPath.read(mine, "$.storeActivity.creditSalesTotal"))));
        assertEquals(0, d(30).compareTo(d(JsonPath.read(mine, "$.storeActivity.collectedTotal"))));
        String all = ok(asOwner(get("/api/finance/ar-summary")));
        List<Integer> allIds = JsonPath.read(all, "$.invoices[*].saleId");
        assertTrue(allIds.stream().anyMatch(i -> i.longValue() == a) && allIds.stream().anyMatch(i -> i.longValue() == b));
        BigDecimal parts = d(0);
        for (Object o : (List<?>) JsonPath.read(all, "$.byStore[*].outstanding")) {
            parts = parts.add(d(o));
        }
        BigDecimal unassigned = JsonPath.read(all, "$.unassigned") == null ? d(0) : d(JsonPath.read(all, "$.unassigned.outstanding"));
        assertEquals(0, d(JsonPath.read(all, "$.totalOutstanding")).compareTo(parts.add(unassigned)), "combined total = sum of the stores");
        assertEquals(0, d(JsonPath.read(mine, "$.totalCreditLimit")).compareTo(d(JsonPath.read(all, "$.totalCreditLimit"))),
                "the credit limit is the customer's, shared by every store");
    }

    // ── owner end-of-day snapshots ──────────────────────────────────────

    private static final String EOD = "2019-07-02";

    private void saleOn(Store st, String total, String status) {
        Shift s = shiftOf(st);
        jdbc.update("insert into sales (status, order_source, subtotal, discount_amount, tax_rate, tax_amount, grand_total, total_amount, paid_amount, change_amount,"
                + " shift_id, store_id, created_at, updated_at) values (?, 'POS', ?, 0, 0, 0, ?, ?, 0, 0, ?, ?, ?, ?)",
                status, total, total, total, s.getId(), st.getId(), EOD + " 03:00:00", EOD + " 03:00:00");
    }

    @Test
    void theEodRun_makesOneSnapshotPerStorePlusACompanyTotal() throws Exception {
        saleOn(storeA, "100", "CREDIT");
        saleOn(storeB, "40", "CREDIT");
        ok(asOwner(post("/api/owner/eod/run").param("date", EOD)));
        em.flush();
        assertEquals(1, jdbc.queryForObject("select count(*) from eod_snapshots where eod_date = ? and store_id = ?", Integer.class, EOD, storeA.getId()));
        assertEquals(1, jdbc.queryForObject("select count(*) from eod_snapshots where eod_date = ? and store_id = ?", Integer.class, EOD, storeB.getId()));
        assertEquals(1, jdbc.queryForObject("select count(*) from eod_snapshots where eod_date = ? and store_id is null", Integer.class, EOD));
        assertEquals(0, d(100).compareTo(jdbc.queryForObject("select new_credit_today from eod_snapshots where eod_date = ? and store_id = ?", BigDecimal.class, EOD, storeA.getId())));
        assertEquals(0, d(40).compareTo(jdbc.queryForObject("select new_credit_today from eod_snapshots where eod_date = ? and store_id = ?", BigDecimal.class, EOD, storeB.getId())));
        BigDecimal total = jdbc.queryForObject("select new_credit_today from eod_snapshots where eod_date = ? and store_id is null", BigDecimal.class, EOD);
        BigDecimal stores = jdbc.queryForObject("select coalesce(sum(new_credit_today), 0) from eod_snapshots where eod_date = ? and store_id is not null", BigDecimal.class, EOD);
        assertEquals(0, total.compareTo(stores), "the company total is the stores added up: " + total + " vs " + stores);
        assertTrue(total.compareTo(d(140)) >= 0);
    }

    @Test
    void theEodReport_isTheCallersStoresSnapshot_andAnAllStoresUserChoosesOrSeesTheTotal() throws Exception {
        saleOn(storeA, "100", "CREDIT");
        saleOn(storeB, "40", "CREDIT");
        ok(asOwner(post("/api/owner/eod/run").param("date", EOD)));
        mode("ENFORCE");
        String a = ok(call(get("/api/owner/eod").param("date", EOD), mgrA));
        assertEquals(0, d(100).compareTo(d(JsonPath.read(a, "$.summary.newCreditToday"))));
        assertEquals(storeA.getName(), JsonPath.read(a, "$.summary.storeName"));
        assertEquals("SNAPSHOT", JsonPath.read(a, "$.summary.source"));
        assertEquals(403, call(get("/api/owner/eod").param("date", EOD).param("storeId", store(storeB)), mgrA).getResponse().getStatus());
        String b = ok(asOwner(get("/api/owner/eod").param("date", EOD).param("storeId", store(storeB))));
        assertEquals(0, d(40).compareTo(d(JsonPath.read(b, "$.summary.newCreditToday"))));
        String total = ok(asOwner(get("/api/owner/eod").param("date", EOD)));
        assertTrue(d(JsonPath.read(total, "$.summary.newCreditToday")).compareTo(d(140)) >= 0);
        assertEquals(Boolean.TRUE, JsonPath.read(total, "$.summary.companyWide"));
    }

    @Test
    void aSnapshotMadeBeforeThisVersion_staysCompanyWide_andIsLabelledAsSuch() throws Exception {
        String old = "2019-06-30";
        jdbc.update("insert into eod_snapshots (eod_date, status, net_sales_today, new_credit_today, processed_by) values (?, 'COMPLETED', 555, 0, 'old')", old);
        String total = ok(asOwner(get("/api/owner/eod").param("date", old)));
        assertEquals("SNAPSHOT", JsonPath.read(total, "$.summary.source"));
        assertEquals(0, d(555).compareTo(d(JsonPath.read(total, "$.summary.netSalesToday"))));
        assertEquals(Boolean.TRUE, JsonPath.read(total, "$.summary.companyWide"));
        mode("ENFORCE");
        String mine = ok(call(get("/api/owner/eod").param("date", old), mgrA));
        assertEquals("LIVE", JsonPath.read(mine, "$.summary.source"), "a store user never gets the company-wide snapshot");
        assertEquals(0, d(0).compareTo(d(JsonPath.read(mine, "$.summary.netSalesToday"))));
    }

    @Test
    void aLiveEodReport_isScopedToTheStore() throws Exception {
        saleOn(storeA, "100", "PAID");
        saleOn(storeB, "40", "PAID");
        mode("ENFORCE");
        assertEquals(0, d(100).compareTo(d(JsonPath.read(ok(call(get("/api/owner/eod").param("date", EOD), mgrA)), "$.summary.netSalesToday"))));
        assertEquals(0, d(40).compareTo(d(JsonPath.read(ok(call(get("/api/owner/eod").param("date", EOD), mgrB)), "$.summary.netSalesToday"))));
    }

    // ── month totals follow the store ───────────────────────────────────

    private String today() {
        return com.kaknnea.pos.util.BusinessTime.today().toString();
    }

    private long expenseToday(String amount, String extra) throws Exception {
        return ((Number) JsonPath.read(ok(asOwner(json(post("/api/expenses"), "{ \"expenseDate\": \"" + today() + "\", \"categoryId\": " + expenseCategory
                + ", \"description\": \"Ms11\", \"amount\": " + amount + ", " + extra + " }"))), "$.id")).longValue();
    }

    @Test
    void theExpenseMonthTotals_followTheSelectedStore() throws Exception {
        mode("ENFORCE");
        BigDecimal aBefore = d(JsonPath.read(ok(call(get("/api/expenses/summary"), mgrA)), "$.totalThisMonth"));
        BigDecimal allBefore = d(JsonPath.read(ok(asOwner(get("/api/expenses/summary"))), "$.totalThisMonth"));
        expenseToday("100", "\"storeId\": " + storeA.getId());
        expenseToday("40", "\"storeId\": " + storeB.getId());
        expenseToday("10", "\"companyWide\": true");
        String a = ok(call(get("/api/expenses/summary"), mgrA));
        assertEquals(0, aBefore.add(d(100)).compareTo(d(JsonPath.read(a, "$.totalThisMonth"))), "store B's 40 and the company-wide 10 are not in it");
        assertEquals(storeA.getName(), JsonPath.read(a, "$.storeName"));
        assertTrue(d(JsonPath.read(a, "$.companyWide.totalThisMonth")).compareTo(d(10)) >= 0, "company-wide costs apart");
        assertEquals(0, allBefore.add(d(150)).compareTo(d(JsonPath.read(ok(asOwner(get("/api/expenses/summary"))), "$.totalThisMonth"))), "combined view");
        assertEquals(0, d(40).compareTo(d(JsonPath.read(ok(asOwner(get("/api/expenses/summary").param("storeId", store(storeB)))), "$.totalThisMonth"))));
        assertEquals(403, call(get("/api/expenses/summary").param("storeId", store(storeB)), mgrA).getResponse().getStatus());
    }

    @Test
    void theOtherIncomeMonthTotals_followTheSelectedStore() throws Exception {
        mode("ENFORCE");
        for (Object[] row : new Object[][] {{storeA, "25"}, {storeB, "5"}}) {
            ok(asOwner(json(post("/api/other-incomes"), "{ \"incomeDate\": \"" + today() + "\", \"categoryId\": " + incomeCategory + ", \"description\": \"Ms11\", \"amount\": "
                    + row[1] + ", \"storeId\": " + ((Store) row[0]).getId() + " }")));
        }
        assertEquals(0, d(25).compareTo(d(JsonPath.read(ok(call(get("/api/other-incomes/summary"), mgrA)), "$.totalThisMonth"))));
        assertEquals(0, d(5).compareTo(d(JsonPath.read(ok(call(get("/api/other-incomes/summary"), mgrB)), "$.totalThisMonth"))));
        assertTrue(d(JsonPath.read(ok(asOwner(get("/api/other-incomes/summary"))), "$.totalThisMonth")).compareTo(d(30)) >= 0);
    }

    @Test
    void theDailyPurchaseSummary_followsTheSelectedStore() throws Exception {
        mode("ENFORCE");
        for (Store st : new Store[] {storeA, storeB}) {
            ok(asOwner(json(post("/api/daily-purchases"), "{ \"purchaseDate\": \"" + today() + "\", \"itemName\": \"Eggs\", \"quantity\": 2, \"unitPrice\": 3, \"storeId\": " + st.getId() + " }")));
        }
        assertEquals(1, ((Number) JsonPath.read(ok(call(get("/api/daily-purchases/summary").param("from", today()).param("to", today()), mgrA)), "$.count")).intValue());
        assertTrue(((Number) JsonPath.read(ok(asOwner(get("/api/daily-purchases/summary").param("from", today()).param("to", today()))), "$.count")).intValue() >= 2);
    }

    // ── re-tag ──────────────────────────────────────────────────────────

    private int retagLogs(long expenseId) {
        return jdbc.queryForObject("select count(*) from audit_logs where action = 'EXPENSE_STORE_RETAG' and entity_id = ?", Integer.class, String.valueOf(expenseId));
    }

    private MockHttpServletRequestBuilder edit(long id, String extra) {
        return json(put("/api/expenses/{id}", id), "{ \"expenseDate\": \"" + today() + "\", \"categoryId\": " + expenseCategory + ", \"description\": \"Ms11\", \"amount\": 10" + (extra.isEmpty() ? "" : ", " + extra) + " }");
    }

    @Test
    void anAllStoresUser_canRetagARow_includingToAndFromCompanyWide_andItIsLogged() throws Exception {
        long id = expenseToday("10", "\"companyWide\": true"); // what V180 leaves in a multi-store shop
        assertEquals(0, retagLogs(id));
        assertEquals(storeA.getId().intValue(), (Integer) JsonPath.read(ok(asOwner(edit(id, "\"storeId\": " + storeA.getId()))), "$.storeId"));
        assertEquals(1, retagLogs(id), "company-wide -> A is logged");
        assertEquals(Boolean.TRUE, JsonPath.read(ok(asOwner(edit(id, "\"companyWide\": true"))), "$.companyWide"));
        assertEquals(2, retagLogs(id), "A -> company-wide is logged");
        ok(asOwner(edit(id, ""))); // an edit that leaves the store alone is not a re-tag
        assertEquals(2, retagLogs(id));
    }

    @Test
    void aStoreUser_cannotRetagToCompanyWide_orToAnotherStore() throws Exception {
        long id = expenseToday("10", "\"storeId\": " + storeA.getId());
        mode("ENFORCE");
        assertEquals(403, call(edit(id, "\"companyWide\": true"), mgrA).getResponse().getStatus());
        assertEquals(403, call(edit(id, "\"storeId\": " + storeB.getId()), mgrA).getResponse().getStatus());
        assertEquals(0, retagLogs(id));
    }
}
