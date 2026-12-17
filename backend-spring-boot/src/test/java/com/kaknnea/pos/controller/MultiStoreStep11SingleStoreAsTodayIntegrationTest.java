package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.service.ZReportService;
import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;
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
import org.springframework.transaction.annotation.Transactional;

/**
 * A ONE-store database (this class adds no store) behaves exactly as before step 11: Z numbers keep the old format and counter, the supplier
 * and customer summaries, the month totals and the end-of-day run give the same figures, with no per-store parts. Uses only what existed before
 * the step, so the SAME class also runs against the pre-step-11 code.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class MultiStoreStep11SingleStoreAsTodayIntegrationTest {

    private static final String[] BOSS = {"ROLE_OWNER", "PERM_POS_SALE", "PERM_SETTINGS_MANAGE", "PERM_REPORTS_VIEW", "PERM_SHIFT_MANAGE", "PERM_PURCHASE_MANAGE",
            "PERM_CUSTOMER_MANAGE", "PERM_OWNER_REPORT_VIEW", "PERM_EXPENSE_VIEW", "PERM_EXPENSE_MANAGE"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private jakarta.persistence.EntityManager em;
    @Autowired private ZReportService zReports;
    @Autowired private com.kaknnea.pos.repository.ShiftRepository shifts;
    @Autowired private com.kaknnea.pos.repository.StoreRepository stores;
    @Autowired private com.kaknnea.pos.repository.SupplierInvoiceRepository supplierInvoices;
    @Autowired private com.kaknnea.pos.repository.ExpenseRepository expenses;

    private User owner;

    @BeforeEach
    void setUp() {
        Phase1Fixtures fx = new Phase1Fixtures(ctx);
        owner = fx.user("s11solo");
        SecurityContextHolder.clearContext();
    }

    private String ok(MockHttpServletRequestBuilder b) throws Exception {
        MvcResult r = mockMvc.perform(b.with(Phase1Fixtures.as(owner, BOSS))).andReturn();
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return r.getResponse().getContentAsString();
    }

    private int year() {
        return Instant.now().atZone(com.kaknnea.pos.util.BusinessTime.ZONE).getYear();
    }

    private long counter() {
        List<Long> v = jdbc.queryForList("select last_number from z_report_counters where report_year = ?", Long.class, year());
        return v.isEmpty() ? 0 : v.get(0);
    }

    private long closedShift() {
        Store main = stores.findAll().get(0);
        Shift s = new Shift();
        s.setOpenedBy(owner);
        s.setStore(main);
        s.setStatus("OPEN");
        s.setOpeningCash(BigDecimal.ZERO);
        s = shifts.saveAndFlush(s);
        s.setStatus("CLOSED");
        s.setClosedAt(Instant.now());
        s.setClosedBy(owner);
        s.setClosingCash(BigDecimal.ZERO);
        s.setExpectedCash(BigDecimal.ZERO);
        s.setVariance(BigDecimal.ZERO);
        shifts.saveAndFlush(s);
        zReports.finalizeShift(s, new ZReportService.Finalization("CASHIER_CLOSE", null, null, null, new BigDecimal("10.00"), 0, 0, BigDecimal.ZERO));
        em.flush();
        return s.getId();
    }

    @Test
    void zNumbers_keepTheOldFormatAndTheOneCounter() throws Exception {
        assertEquals(1, stores.findAll().size(), "the premise: one store");
        jdbc.update("update store_settings set invoice_prefix = 'ONE-'"); // a prefix changes nothing for the Z number of a one-store shop
        long before = counter();
        long a = closedShift();
        long b = closedShift();
        assertEquals(String.format("Z-%d-%06d", year(), before + 1), jdbc.queryForObject("select report_number from shift_z_reports where shift_id = ?", String.class, a));
        assertEquals(String.format("Z-%d-%06d", year(), before + 2), jdbc.queryForObject("select report_number from shift_z_reports where shift_id = ?", String.class, b));
        assertEquals(before + 2, counter());
        String z = ok(get("/api/shifts/{id}/z-report", a));
        assertEquals(String.format("Z-%d-%06d", year(), before + 1), JsonPath.read(z, "$.reportNumber"));
        assertEquals(0, BigDecimal.ZERO.compareTo(new BigDecimal(JsonPath.read(z, "$.sales.grossSales").toString())));
        List<Integer> listed = JsonPath.read(ok(get("/api/shifts/z-report/history")), "$[*].shiftId");
        assertTrue(listed.stream().anyMatch(i -> i.longValue() == a) && listed.stream().anyMatch(i -> i.longValue() == b));
    }

    @Test
    void supplierBalances_areTheShopsTotals() throws Exception {
        BigDecimal expected = supplierInvoices.sumOpenPayableOutstanding();
        String ap = ok(get("/api/finance/ap-summary"));
        assertEquals(0, expected.compareTo(new BigDecimal(JsonPath.read(ap, "$.totalOutstanding").toString())));
        assertTrue(ap.contains("\"invoices\""));
        String ar = ok(get("/api/finance/ar-summary"));
        assertTrue(ar.contains("\"totalOutstanding\""));
        ok(get("/api/finance/ap-ledger"));
    }

    @Test
    void monthTotals_areTheShopsTotals() throws Exception {
        java.time.YearMonth month = java.time.YearMonth.from(com.kaknnea.pos.util.BusinessTime.today());
        BigDecimal expected = expenses.sumAmountByDateRange(month.atDay(1), month.atEndOfMonth());
        String s = ok(get("/api/expenses/summary"));
        assertEquals(0, expected.compareTo(new BigDecimal(JsonPath.read(s, "$.totalThisMonth").toString())));
        ok(get("/api/other-incomes/summary"));
        ok(get("/api/daily-purchases/summary"));
    }

    @Test
    void endOfDay_isOneSnapshot_asBefore() throws Exception {
        String day = "2018-05-05";
        ok(post("/api/owner/eod/run").param("date", day));
        em.flush();
        assertEquals(1, jdbc.queryForObject("select count(*) from eod_snapshots where eod_date = ?", Integer.class, day), "one snapshot, no per-store ones");
        String report = ok(get("/api/owner/eod").param("date", day));
        assertEquals("SNAPSHOT", JsonPath.read(report, "$.summary.source"));
    }
}
