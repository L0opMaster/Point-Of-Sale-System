package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.service.ReportPermissions;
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
 * Reports, the granular permissions (V196). Two things:
 * <ol>
 *   <li>THE STORE FILTER FOLLOWS THE NEW PERMISSIONS. {@code ReportStoreScopeConfig} used to resolve the caller's store only for a holder of
 *       REPORTS_VIEW, so a caller holding only {@code REPORTS_SALES_VIEW} (or any other new one) would have received every store's data. A user
 *       who holds ONLY a new permission is scoped exactly like a REPORTS_VIEW holder.</li>
 *   <li>Every report endpoint accepts its category's permission OR the legacy ones, and nothing else; the profit and cost reports accept
 *       REPORTS_PROFIT_VIEW, or REPORTS_VIEW AND COST_VIEW together.</li>
 * </ol>
 * Mock users hold ONLY the listed authorities.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class ReportGranularPermissionsIntegrationTest {

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private PlatformTransactionManager transactionManager;
    @Autowired private SaleRepository saleRepository;
    @Autowired private ShiftRepository shiftRepository;

    private Phase1Fixtures fx;
    private Store storeA;
    private Store storeB;
    private User onlyA;
    private User both;
    private User owner;
    private Shift shiftA;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        storeA = fx.store("Rpt A");
        storeB = fx.store("Rpt B");
        onlyA = fx.member("rptA", storeA);
        both = fx.member("rptBoth", storeA, storeB);
        owner = fx.user("rptOwner");
        shiftA = shift(storeA, onlyA);
        sale(shiftA, onlyA, "10");
        sale(shift(storeB, both), both, "20");
    }

    @AfterEach
    void removeCommittedViolations() {
        // violation records are written in their own transaction, so they outlive the test
        TransactionTemplate tx = new TransactionTemplate(transactionManager);
        tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        tx.executeWithoutResult(s -> {
            for (Long id : jdbc.queryForList("select id from permission_violations where user_email like '%@phase1.test'", Long.class)) {
                jdbc.update("delete from permission_violations where id = ?", id);
            }
        });
    }

    private Shift shift(Store store, User by) {
        Shift s = new Shift();
        s.setOpenedBy(by);
        s.setStatus("CLOSED");
        s.setOpeningCash(BigDecimal.ZERO);
        s.setStore(store);
        return shiftRepository.saveAndFlush(s);
    }

    private void sale(Shift shift, User by, String total) {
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
        saleRepository.saveAndFlush(s);
    }

    private void mode(String value) {
        jdbc.update("update system_settings set setting_value = ? where setting_key = 'security.enforcement_mode'", value);
    }

    private int violations(String who) {
        String sql = "select count(*) from permission_violations where `rule` = 'STORE_SCOPE_VIOLATION' and user_email = ?";
        TransactionTemplate tx = new TransactionTemplate(transactionManager);
        tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        return tx.execute(s -> jdbc.queryForObject(sql, Integer.class, who));
    }

    private static String[] perms(String... names) {
        // exactly these permissions (RBAC purge 11.3: the legacy names are no fallback, so the principal is not expanded the way a migrated user is)
        return java.util.stream.Stream.concat(java.util.Arrays.stream(names).map(n -> "PERM_" + n), java.util.stream.Stream.of("TEST_NO_LEGACY_EXPANSION")).toArray(String[]::new);
    }

    private MvcResult call(MockHttpServletRequestBuilder request, User who, String... permissions) throws Exception {
        return mockMvc.perform(request.with(Phase1Fixtures.as(who, perms(permissions)))).andReturn();
    }

    /** The authorities exactly as written (a role name included). */
    private MvcResult callAs(MockHttpServletRequestBuilder request, User who, String... authorities) throws Exception {
        return mockMvc.perform(request.with(Phase1Fixtures.as(who, authorities))).andReturn();
    }

    /** A report request with every parameter any report may need, so a refusal is the permission's and never a missing-parameter 400. */
    private MockHttpServletRequestBuilder report(String path, Long storeId) {
        MockHttpServletRequestBuilder b = get(path).param("from", LocalDate.now().minusDays(1).toString()).param("to", LocalDate.now().plusDays(1).toString())
                .param("date", LocalDate.now().toString()).param("year", String.valueOf(LocalDate.now().getYear()))
                .param("shiftId", String.valueOf(shiftA.getId())).param("limit", "10").param("category", "SALE");
        return storeId == null ? b : b.param("storeId", String.valueOf(storeId));
    }

    private int status(String path, User who, String... permissions) throws Exception {
        return call(report(path, storeA.getId()), who, permissions).getResponse().getStatus();
    }

    private void assertAllowed(String path, String... permissions) throws Exception {
        if (java.util.Arrays.asList(permissions).contains("REPORTS_VIEW")) {
            // written before the purge as "REPORTS_VIEW opens it": the legacy catch-all was purged (11.3) and opens nothing now
            assertEquals(403, status(path, onlyA, permissions), path + " as the purged " + String.join("+", permissions));
            return;
        }
        int s = status(path, onlyA, permissions);
        assertTrue(s != 403 && s != 401, path + " as " + String.join("+", permissions) + " should be allowed but was " + s);
    }

    private void assertDenied(String path, String... permissions) throws Exception {
        assertEquals(403, status(path, onlyA, permissions), path + " as " + String.join("+", permissions));
    }

    // ── 1. the store filter ─────────────────────────────────────────────

    @Test
    void theInterceptorListCoversLegacyEveryNewPermissionAndInvSummary() {
        assertFalse(ReportPermissions.SCOPED_CALLERS.contains("REPORTS_VIEW"), "the legacy catch-all was purged (11.3)");
        assertTrue(ReportPermissions.SCOPED_CALLERS.contains("INV_SUMMARY_VIEW"));
        assertEquals(12, ReportPermissions.GRANULAR.size());
        assertTrue(ReportPermissions.SCOPED_CALLERS.containsAll(ReportPermissions.GRANULAR));
        for (String p : ReportPermissions.GRANULAR) {
            assertTrue(p.startsWith("REPORTS_") && (p.endsWith("_VIEW") || p.endsWith("_EXPORT")), p);
        }
    }

    private int monthlyCount(MvcResult r) throws Exception {
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        List<Integer> counts = JsonPath.read(r.getResponse().getContentAsString(), "$[*].count");
        return counts.stream().mapToInt(Integer::intValue).sum();
    }

    @Test
    void aUserHoldingOnlyReportsSalesViewIsScopedLikeAReportsViewHolder() throws Exception {
        mode("ENFORCE");
        // no storeId sent: a one-store member gets THEIR store's sale only (not the other store's)
        assertEquals(1, monthlyCount(call(report("/api/reports/monthly", null), onlyA, "REPORTS_SALES_VIEW")),
                "the interceptor ran: only store A's sale is counted");
        // an owner (every store) sees both - proof that the 1 above is the filter and not an empty database
        assertTrue(monthlyCount(callAs(report("/api/reports/monthly", null), owner, "ROLE_OWNER", "PERM_REPORTS_SALES_VIEW")) >= 2);
        // another store's report is refused (and logged in AUDIT): only the interceptor can say so
        MvcResult other = call(report("/api/reports/sales", storeB.getId()), onlyA, "REPORTS_SALES_VIEW");
        assertEquals(403, other.getResponse().getStatus());
        mode("AUDIT");
        assertEquals(200, call(report("/api/reports/sales", storeB.getId()), onlyA, "REPORTS_SALES_VIEW").getResponse().getStatus());
        assertTrue(violations(onlyA.getEmail()) >= 1, "the cross-store read was logged: the interceptor caught the new permission");
    }

    /** Each new permission, alone, on a report it opens: a member of two stores who names none is told to choose (only the interceptor says that). */
    @Test
    void everyNewPermissionTriggersTheStoreFilterOnItsOwnReports() throws Exception {
        mode("ENFORCE");
        String[][] cases = {
                {"REPORTS_SALES_VIEW", "/api/reports/monthly"},
                {"REPORTS_SALES_VIEW", "/api/reports/sales-summary"},
                {"REPORTS_STAFF_VIEW", "/api/reports/cashier-performance"},
                {"REPORTS_STAFF_VIEW", "/api/reports/discounts"},
                {"REPORTS_DAILY_VIEW", "/api/reports/daily"},
                {"REPORTS_TAXES_VIEW", "/api/reports/tax-report"},
                {"REPORTS_INVENTORY_VIEW", "/api/reports/stock-movements"},
                {"REPORTS_FINANCE_VIEW", "/api/reports/income"},
                {"REPORTS_FINANCE_VIEW", "/api/reports/expense"},
                {"REPORTS_PROFIT_VIEW", "/api/reports/profit-loss"},
                {"REPORTS_SALES_EXPORT", "/api/reports/top-products.csv"},
                {"REPORTS_DAILY_EXPORT", "/api/reports/daily.csv"},
                {"REPORTS_INVENTORY_EXPORT", "/api/reports/stock-movements.csv"},
        };
        for (String[] c : cases) {
            MvcResult r = call(report(c[1], null), both, c[0]);
            assertEquals(400, r.getResponse().getStatus(), c[0] + " on " + c[1] + ": " + r.getResponse().getContentAsString());
            String message = JsonPath.read(r.getResponse().getContentAsString(), "$.message");
            assertTrue(message.contains("choose a store"), c[0] + " on " + c[1] + ": " + message);
        }
    }

    @Test
    void aCallerWithNoReportPermissionIsStillAnsweredByThePermissionCheck() throws Exception {
        mode("ENFORCE");
        assertEquals(403, call(report("/api/reports/monthly", null), both, "SETTINGS_MANAGE").getResponse().getStatus());
        assertEquals(403, call(report("/api/reports/monthly", null), both, "COST_VIEW").getResponse().getStatus());
    }

    // ── 2. the guards ───────────────────────────────────────────────────

    private static final String[] SALES = {"/api/reports/sales", "/api/reports/sales-summary", "/api/reports/sales-by-item",
            "/api/reports/sales-by-modifier", "/api/reports/category-performance", "/api/reports/payment-mix", "/api/reports/top-products",
            "/api/reports/monthly"};
    private static final String[] STAFF = {"/api/reports/cashier-performance", "/api/reports/discounts"};
    private static final String[] DAILY = {"/api/reports/daily", "/api/reports/shift-summary", "/api/payments/daily"};
    private static final String[] TAXES = {"/api/reports/tax-report", "/api/reports/tax"};
    private static final String[] INVENTORY = {"/api/reports/stock-movements", "/api/reports/purchase-summary"};
    private static final String[] INVENTORY_LEGACY_STRICT = {"/api/reports/stock-adjustments-audit", "/api/reports/stock-count-variance"};
    private static final String[] FINANCE = {"/api/reports/income", "/api/reports/expense", "/api/reports/payables", "/api/reports/payment-in-out",
            "/api/reports/cash-adjustments", "/api/finance/ap-summary", "/api/finance/ap-ledger", "/api/finance/ar-summary"};
    private static final String[] AUDIT = {"/api/reports/audit-trail", "/api/reports/audit-category", "/api/reports/login-history"};
    private static final String[] PROFIT = {"/api/reports/profit-loss", "/api/reports/cogs", "/api/reports/gross-profit", "/api/reports/purchase-cost"};

    private void category(String[] paths, String view, String... others) throws Exception {
        for (String path : paths) {
            assertAllowed(path, view);
            assertAllowed(path, "REPORTS_VIEW");
            // another category's view, an export, or an unrelated permission opens nothing here
            for (String other : others) {
                assertDenied(path, other);
            }
            assertDenied(path, "COST_VIEW");
            assertDenied(path, "SETTINGS_MANAGE");
        }
    }

    @Test
    void salesReportsNeedTheSalesViewOrReportsView() throws Exception {
        category(SALES, "REPORTS_SALES_VIEW", "REPORTS_STAFF_VIEW", "REPORTS_DAILY_VIEW", "REPORTS_TAXES_VIEW", "REPORTS_FINANCE_VIEW", "REPORTS_SALES_EXPORT");
    }

    @Test
    void staffReportsNeedTheStaffViewOrReportsView() throws Exception {
        category(STAFF, "REPORTS_STAFF_VIEW", "REPORTS_SALES_VIEW", "REPORTS_DAILY_VIEW", "REPORTS_FINANCE_VIEW");
    }

    @Test
    void dailyReportsNeedTheDailyViewOrReportsView() throws Exception {
        category(DAILY, "REPORTS_DAILY_VIEW", "REPORTS_SALES_VIEW", "REPORTS_FINANCE_VIEW", "REPORTS_DAILY_EXPORT");
    }

    @Test
    void taxReportsNeedTheTaxesViewOrReportsView() throws Exception {
        category(TAXES, "REPORTS_TAXES_VIEW", "REPORTS_SALES_VIEW", "REPORTS_FINANCE_VIEW");
    }

    @Test
    void inventoryReportsNeedTheInventoryViewOrReportsViewOrInvSummaryView() throws Exception {
        category(INVENTORY, "REPORTS_INVENTORY_VIEW", "REPORTS_SALES_VIEW", "REPORTS_FINANCE_VIEW", "REPORTS_INVENTORY_EXPORT");
        for (String path : INVENTORY) {
            assertAllowed(path, "INV_SUMMARY_VIEW");
        }
        // these two never accepted INV_SUMMARY_VIEW and still do not
        for (String path : INVENTORY_LEGACY_STRICT) {
            assertAllowed(path, "REPORTS_INVENTORY_VIEW");
            assertAllowed(path, "REPORTS_VIEW");
            assertDenied(path, "INV_SUMMARY_VIEW");
            assertDenied(path, "REPORTS_SALES_VIEW");
        }
    }

    @Test
    void financeReportsNeedTheFinanceViewOrReportsView() throws Exception {
        for (String path : FINANCE) {
            assertAllowed(path, "REPORTS_FINANCE_VIEW");
            assertAllowed(path, "REPORTS_VIEW");
            assertDenied(path, "REPORTS_SALES_VIEW");
            assertDenied(path, "REPORTS_PROFIT_VIEW");
            assertDenied(path, "SETTINGS_MANAGE");
        }
    }

    @Test
    void auditReportsNeedTheAuditViewOrReportsView() throws Exception {
        category(AUDIT, "REPORTS_AUDIT_VIEW", "REPORTS_SALES_VIEW", "REPORTS_FINANCE_VIEW", "REPORTS_DAILY_VIEW");
    }

    @Test
    void profitAndCostReportsNeedProfitViewOrBothLegacyPermissionsTogether() throws Exception {
        for (String path : PROFIT) {
            assertAllowed(path, "REPORTS_PROFIT_VIEW");
            assertAllowed(path, "REPORTS_VIEW", "COST_VIEW");
            assertDenied(path, "REPORTS_VIEW");
            assertDenied(path, "COST_VIEW");
            assertDenied(path, "REPORTS_FINANCE_VIEW");
            assertDenied(path, "REPORTS_SALES_VIEW", "COST_VIEW");
            assertDenied(path, "REPORTS_PROFIT_EXPORT");
        }
    }

    @Test
    void theStockValuationNeedsTheInventoryViewAndCostViewTogether() throws Exception {
        String path = "/api/reports/inventory-valuation";
        assertAllowed(path, "REPORTS_INVENTORY_VIEW", "COST_VIEW");
        assertAllowed(path, "REPORTS_VIEW", "COST_VIEW");
        assertDenied(path, "REPORTS_INVENTORY_VIEW");
        assertDenied(path, "COST_VIEW");
        assertDenied(path, "REPORTS_PROFIT_VIEW", "COST_VIEW");
    }

    @Test
    void exportFilesNeedTheirExportPermissionOrReportsView() throws Exception {
        String[][] exports = {
                {"/api/reports/daily.csv", "REPORTS_DAILY_EXPORT", "REPORTS_DAILY_VIEW"},
                {"/api/reports/daily-z-report.pdf", "REPORTS_DAILY_EXPORT", "REPORTS_DAILY_VIEW"},
                {"/api/reports/top-products.csv", "REPORTS_SALES_EXPORT", "REPORTS_SALES_VIEW"},
                {"/api/reports/cashiers.csv", "REPORTS_SALES_EXPORT", "REPORTS_SALES_VIEW"},
                {"/api/reports/stock-movements.csv", "REPORTS_INVENTORY_EXPORT", "REPORTS_INVENTORY_VIEW"},
        };
        for (String[] e : exports) {
            assertAllowed(e[0], e[1]);
            assertAllowed(e[0], "REPORTS_VIEW");
            assertDenied(e[0], e[2]); // the view of the category does not let the file out
            assertDenied(e[0], "REPORTS_PROFIT_EXPORT");
        }
        assertAllowed("/api/reports/stock-movements.csv", "INV_SUMMARY_VIEW"); // as before
    }

    @Test
    void theOwnerEndOfDayKeepsItsOwnPermission() throws Exception {
        assertDenied("/api/owner/eod", "REPORTS_VIEW");
        assertDenied("/api/owner/eod", "REPORTS_DAILY_VIEW", "REPORTS_FINANCE_VIEW", "REPORTS_PROFIT_VIEW");
        assertAllowed("/api/owner/eod", "OWNER_REPORT_VIEW");
    }
}
