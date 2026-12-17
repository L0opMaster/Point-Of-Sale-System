package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import com.kaknnea.pos.testsupport.LegacyAuditMode;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Customer;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.util.BusinessTime;
import jakarta.persistence.EntityManager;
import org.hibernate.SessionFactory;
import org.hibernate.stat.Statistics;
import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.util.Arrays;
import java.util.UUID;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * Phase 2G-2: the Daily Report as an event-dated ledger report. Sales are dated by completed_at and owned by
 * Sale.shift; money received / refunds / repayments by the payment's own timestamp and Payment.shift; cash by the
 * cash ledger; credit returns by their own dated event. Nothing is rewritten by a later refund, repayment or return.
 *
 * <p>The events are made through the real API (so the real ledger rows exist) and then dated into March 2031 with
 * native updates, so each test controls "which day" independently of when it runs and nothing else in the database can
 * fall on those dates. Money is dated through the same Hibernate bindings the report's queries use.
 */
@SpringBootTest
@ExtendWith(SeededUsersStoreAccess.class)
@AutoConfigureMockMvc
@Transactional
@LegacyAuditMode
@TestPropertySource(locations = "classpath:application-test.properties",
        properties = "spring.jpa.properties.hibernate.generate_statistics=true")
class DailyReportIntegrationTest {

    private static final String MGR = "\"managerEmail\":\"manager@kaknnea.local\",\"managerPassword\":\"Password123!\"";
    private static final LocalDate D1 = LocalDate.of(2031, 3, 10);
    private static final LocalDate D2 = D1.plusDays(1);
    private static final ObjectMapper JSON = new ObjectMapper();

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager em;
    @Autowired private StoreRepository storeRepository;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private CustomerRepository customerRepository;
    @Autowired private BusinessSettingsRepository businessSettingsRepository;

    private RequestPostProcessor john;   // cashier on register A (store A)
    private RequestPostProcessor mary;   // cashier on register B (store A)
    private RequestPostProcessor boss;   // owner, shift on register C (store B)
    private Long storeA;
    private Long storeB;
    private Long regA;
    private Long regB;
    private Long regC;
    private long shiftA;
    private long shiftB;
    private long shiftC;
    private Category category;
    private Customer customer;

    private static RequestPostProcessor as(String email, String... authorities) {
        return user(email).authorities(Arrays.stream(com.kaknnea.pos.testsupport.TestAuthorities.expand(authorities)).map(SimpleGrantedAuthority::new).toList());
    }

    @BeforeEach
    void setUp() throws Exception {
        john = as("cashier@kaknnea.local", "ROLE_CASHIER", "PERM_POS_SALE", "PERM_POS_REFUND");
        mary = as("accountant@kaknnea.local", "ROLE_CASHIER", "PERM_POS_SALE", "PERM_POS_REFUND");
        boss = as("owner@kaknnea.local", "ROLE_OWNER", "PERM_SHIFT_MANAGE", "PERM_POS_SALE", "PERM_SETTINGS_MANAGE",
                "PERM_REPORTS_VIEW", "PERM_POS_REFUND");
        BusinessSettings settings = businessSettingsRepository.findFirstByOrderByIdAsc().orElseGet(BusinessSettings::new);
        if (settings.getId() == null) {
            settings.setBusinessName("Daily Shop");
            settings.setCurrency("USD");
            settings.setTaxRate(0);
        }
        settings.setRequireShiftForSales(true);
        settings.setTaxEnabled(true);
        settings.setLoyaltyEnabled(false);
        businessSettingsRepository.saveAndFlush(settings);
        Store a = storeRepository.findAll().stream().findFirst().orElseGet(() -> {
            Store s = new Store();
            s.setName("Store A");
            return storeRepository.save(s);
        });
        storeA = a.getId();
        Store b = new Store();
        b.setName("Store B " + UUID.randomUUID().toString().substring(0, 5));
        storeB = storeRepository.saveAndFlush(b).getId();
        String sfx = UUID.randomUUID().toString().substring(0, 6);
        regA = register(storeA, "DA-" + sfx);
        regB = register(storeA, "DB-" + sfx);
        regC = register(storeB, "DC-" + sfx);
        category = new Category();
        category.setNameEn("Daily");
        category.setNameKm("Daily");
        category.setActive(true);
        category = categoryRepository.save(category);
        customer = new Customer();
        customer.setCustomerCode("DR-" + sfx);
        customer.setNameEn("Daily Customer");
        customer.setNameKm("Daily Customer");
        customer.setType("REGULAR");
        customer = customerRepository.save(customer);
        shiftA = openShift(john, regA);
        shiftB = openShift(mary, regB);
        shiftC = openShift(boss, regC);
    }

    // ── helpers: making events ───────────────────────────────────────────────────────────────────────────────────

    private Long register(Long store, String code) throws Exception {
        String body = mockMvc.perform(post("/api/registers").with(com.kaknnea.pos.testsupport.SystemAdminCaller.systemAdmin()).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"storeId\":%d,\"code\":\"%s\",\"name\":\"%s\"}".formatted(store, code, code)))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(body, "$.id")).longValue();
    }

    private long openShift(RequestPostProcessor who, Long reg) throws Exception {
        SeededUsersStoreAccess.grantAll();
        String body = mockMvc.perform(post("/api/shifts/open").with(who).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"openingCash\":100,\"registerId\":%d}".formatted(reg)))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(body, "$.id")).longValue();
    }

    private Product product(String price, boolean taxed) {
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("DR-" + sfx);
        p.setBarcode("DRBC-" + sfx);
        p.setNameEn("Item " + sfx);
        p.setNameKm("Item");
        p.setPrice(new BigDecimal(price));
        p.setCost(new BigDecimal("1"));
        p.setTaxEnabled(taxed);
        p.setTaxRate(taxed ? 0.10 : 0); // a fraction, as ProductRequest documents
        p.setActive(true);
        p.setSellable(true);
        p.setTrackInventory(false);
        p.setCategory(category);
        return productRepository.saveAndFlush(p);
    }

    private long newSale(RequestPostProcessor who, Product p, boolean withCustomer, String extra) throws Exception {
        String cust = withCustomer ? ",\"customerId\":" + customer.getId() : "";
        String body = mockMvc.perform(post("/api/pos/sales").with(who).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"lines\":[{\"productId\":%d,\"quantity\":1}]%s%s}".formatted(p.getId(), cust, extra)))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(body, "$.id")).longValue();
    }

    private long newSale(RequestPostProcessor who, String price) throws Exception {
        return newSale(who, product(price, false), false, "");
    }

    private ResultActions pay(RequestPostProcessor who, Long regHeader, long sale, String payments) throws Exception {
        var req = post("/api/pos/sales/{id}/pay", sale).with(who).contentType(MediaType.APPLICATION_JSON)
                .content("{\"payments\":[" + payments + "]}");
        return mockMvc.perform(regHeader == null ? req : req.header("X-Register-Id", regHeader));
    }

    private static String part(String method, String amount) {
        return "{\"method\":\"%s\",\"amount\":%s}".formatted(method, amount);
    }

    private void makeCredit(RequestPostProcessor who, long sale) throws Exception {
        mockMvc.perform(post("/api/pos/sales/{id}/credit", sale).with(who).contentType(MediaType.APPLICATION_JSON).content("{}"))
                .andExpect(status().isOk());
    }

    private void repay(RequestPostProcessor who, Long regHeader, long sale, String method, String amount) throws Exception {
        var req = post("/api/pos/sales/{id}/repayments", sale).with(who).contentType(MediaType.APPLICATION_JSON)
                .content("{\"method\":\"%s\",\"amount\":%s}".formatted(method, amount));
        mockMvc.perform(regHeader == null ? req : req.header("X-Register-Id", regHeader)).andExpect(status().isOk());
    }

    private ResultActions refund(RequestPostProcessor who, Long regHeader, long sale, String method, String amount) throws Exception {
        var req = post("/api/pos/sales/{id}/refund", sale).with(who).contentType(MediaType.APPLICATION_JSON)
                .content("{\"amount\":%s,\"method\":\"%s\",\"reason\":\"x\",\"approvalReason\":\"ok\",\"forceApproval\":true,%s}"
                        .formatted(amount, method, MGR));
        return mockMvc.perform(regHeader == null ? req : req.header("X-Register-Id", regHeader));
    }

    private void cashEvent(RequestPostProcessor who, long shift, String type, String amount) throws Exception {
        mockMvc.perform(post("/api/shifts/{id}/cash-events", shift).with(who).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"type\":\"%s\",\"amount\":%s,\"reason\":\"x\"}".formatted(type, amount)))
                .andExpect(status().isOk());
    }

    // ── helpers: dating events ───────────────────────────────────────────────────────────────────────────────────

    private static Instant at(LocalDate day, int h, int m, int s) {
        return day.atTime(h, m, s).atZone(BusinessTime.ZONE).toInstant();
    }

    private long maxId(String table) {
        em.flush();
        Object v = em.createNativeQuery("select coalesce(max(id), 0) from " + table).getSingleResult();
        return ((Number) v).longValue();
    }

    /** Runs [action] and dates every payment, cash event and credit return it created at [when]. */
    private void act(Instant when, ThrowingRunnable action) throws Exception {
        long p = maxId("payments");
        long c = maxId("cash_events");
        long r = maxId("sale_credit_returns");
        action.run();
        em.flush();
        em.createNativeQuery("update payments set created_at = ?1 where id > ?2")
                .setParameter(1, LocalDateTime.ofInstant(when, ZoneId.systemDefault())).setParameter(2, p).executeUpdate();
        em.createNativeQuery("update cash_events set created_at = ?1 where id > ?2 and type <> 'OPEN_SHIFT'")
                .setParameter(1, when).setParameter(2, c).executeUpdate();
        em.createNativeQuery("update sale_credit_returns set created_at = ?1 where id > ?2")
                .setParameter(1, when).setParameter(2, r).executeUpdate();
        em.clear();
    }

    /** Makes the sale a sale on [when]; created_at is moved far away so any report still using it would miss the sale. */
    private void completedAt(long sale, Instant when) {
        em.flush();
        em.createNativeQuery("update sales set completed_at = ?1, created_at = ?2 where id = ?3")
                .setParameter(1, when).setParameter(2, Instant.parse("2030-01-01T00:00:00Z")).setParameter(3, sale).executeUpdate();
        em.clear();
    }

    /** A cash/other sale paid in full by [who] at [when]. */
    private long paidSale(RequestPostProcessor who, Long regHeader, String price, String payments, Instant when) throws Exception {
        long sale = newSale(who, price);
        act(when, () -> pay(who, regHeader, sale, payments).andExpect(status().isOk()));
        completedAt(sale, when);
        return sale;
    }

    private long creditSale(RequestPostProcessor who, String price, Instant when) throws Exception {
        long sale = newSale(who, product(price, false), true, "");
        act(when, () -> makeCredit(who, sale));
        completedAt(sale, when);
        return sale;
    }

    // ── helpers: reading the report ──────────────────────────────────────────────────────────────────────────────

    private String daily(LocalDate day) throws Exception {
        em.flush();
        em.clear();
        return mockMvc.perform(get("/api/reports/daily").with(boss).param("date", day.toString()))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
    }

    private static JsonNode tree(String json) throws Exception {
        return JSON.readTree(json);
    }

    /**
     * The report without the shifts' reconciliation blocks. A still-OPEN shift's reconciliation is LIVE by design (its
     * expected cash follows the drawer as it moves), so it is the one part of a past day that may legitimately change; every
     * financial ledger must not.
     */
    private static String ledgersOnly(String json) throws Exception {
        JsonNode root = JSON.readTree(json);
        strip(root);
        // summary, money received by method, and the whole financials tree (the legacy flat shifts[] repeats the live figures)
        return root.get("summary") + "|" + root.get("payments") + "|" + root.get("financials");
    }

    private static void strip(JsonNode node) {
        if (node.isObject()) {
            ((com.fasterxml.jackson.databind.node.ObjectNode) node).remove("reconciliation");
            node.forEach(DailyReportIntegrationTest::strip);
        } else if (node.isArray()) {
            node.forEach(DailyReportIntegrationTest::strip);
        }
    }

    private static double n(JsonNode node, String path) {
        JsonNode cur = node;
        for (String p : path.split("\\.")) {
            cur = cur.get(p);
            assertNotNull(cur, "missing " + path);
        }
        return cur.asDouble();
    }

    /** The grand totals node of the whole report. */
    private static JsonNode grand(String json) throws Exception {
        return tree(json).get("financials").get("totals");
    }

    private static JsonNode storeNode(String json, Long storeId) throws Exception {
        for (JsonNode s : tree(json).get("financials").get("stores")) {
            if (s.get("storeId").asLong() == storeId) {
                return s;
            }
        }
        return null;
    }

    private static JsonNode registerNode(String json, Long storeId, Long regId) throws Exception {
        JsonNode store = storeNode(json, storeId);
        if (store == null) {
            return null;
        }
        for (JsonNode r : store.get("registers")) {
            if (r.get("registerId").asLong() == regId) {
                return r;
            }
        }
        return null;
    }

    private static JsonNode shiftNode(String json, Long storeId, Long regId, long shiftId) throws Exception {
        JsonNode reg = registerNode(json, storeId, regId);
        if (reg == null) {
            return null;
        }
        for (JsonNode s : reg.get("shifts")) {
            if (s.get("shiftId").asLong() == shiftId) {
                return s;
            }
        }
        return null;
    }

    private static JsonNode method(JsonNode section, String method) {
        for (JsonNode m : section.get("byMethod")) {
            if (m.get("method").asText().equals(method)) {
                return m;
            }
        }
        return null;
    }

    private String saleColumn(long sale, String column) {
        em.flush();
        Object v = em.createNativeQuery("select " + column + " from sales where id = ?1").setParameter(1, sale).getSingleResult();
        return v == null ? null : v.toString();
    }

    /** paid_at / credit_issued_at are whole-second columns (they round); completed_at keeps microseconds. */
    private static void assertWithinASecond(String a, String b, String message) {
        long diff = Math.abs(java.sql.Timestamp.valueOf(a).getTime() - java.sql.Timestamp.valueOf(b).getTime());
        assertTrue(diff <= 1000, message + " (" + a + " vs " + b + ")");
    }

    @FunctionalInterface
    private interface ThrowingRunnable {
        void run() throws Exception;
    }

    // ── 1-2. normal sales ────────────────────────────────────────────────────────────────────────────────────────

    @Test
    void test01_normalCashSale() throws Exception {
        paidSale(john, null, "100", part("CASH", "100"), at(D1, 10, 0, 0));
        JsonNode g = grand(daily(D1));
        assertEquals(1, n(g, "sales.salesCount"), 0);
        assertEquals(100, n(g, "sales.totalSales"), 0.001);
        assertEquals(100, n(g, "payments.cash"), 0.001);
        assertEquals(100, n(g, "payments.total"), 0.001);
        assertEquals(100, n(g, "cashMovement.saleCash"), 0.001);
        assertEquals(100, n(g, "cashMovement.netMovement"), 0.001);
        assertEquals(0, n(g, "refunds.total"), 0.001);
        assertEquals(0, n(g, "repayments.total"), 0.001);
    }

    @Test
    void test02_normalKhqrSale_noCashMovement() throws Exception {
        paidSale(john, null, "100", part("KHQR", "100"), at(D1, 10, 0, 0));
        JsonNode g = grand(daily(D1));
        assertEquals(100, n(g, "sales.totalSales"), 0.001);
        assertEquals(100, n(method(g.get("payments"), "KHQR"), "total"), 0.001);
        assertEquals(0, n(g, "payments.cash"), 0.001);
        assertEquals(100, n(g, "payments.nonCash"), 0.001);
        assertEquals(0, n(g, "cashMovement.netMovement"), 0.001); // a non-cash sale never touches the drawer
    }

    // ── 3-4. credit and its repayment ────────────────────────────────────────────────────────────────────────────

    @Test
    void test03_creditSale_isASaleButNotMoney() throws Exception {
        creditSale(john, "100", at(D1, 10, 0, 0));
        JsonNode g = grand(daily(D1));
        assertEquals(1, n(g, "sales.salesCount"), 0);
        assertEquals(100, n(g, "sales.totalSales"), 0.001);
        assertEquals(1, n(g, "sales.creditSalesCount"), 0);
        assertEquals(100, n(g, "sales.creditSales"), 0.001);
        assertEquals(0, n(g, "payments.total"), 0.001);
        assertEquals(0, n(g, "repayments.total"), 0.001);
        assertEquals(0, n(g, "cashMovement.netMovement"), 0.001);
    }

    @Test
    void test04_nextDayRepayment_day1IsUntouched_day2ShowsRepayment() throws Exception {
        long sale = creditSale(john, "100", at(D1, 10, 0, 0));
        String day1Before = daily(D1);
        act(at(D2, 11, 0, 0), () -> repay(john, null, sale, "CASH", "60"));
        assertEquals(ledgersOnly(day1Before), ledgersOnly(daily(D1)), "a later repayment must not change the day of the credit sale");
        JsonNode g2 = grand(daily(D2));
        assertEquals(0, n(g2, "sales.salesCount"), 0); // not a new sale
        assertEquals(0, n(g2, "payments.total"), 0.001); // not an ordinary sale payment
        assertEquals(60, n(g2, "repayments.cash"), 0.001);
        assertEquals(60, n(g2, "repayments.total"), 0.001);
        assertEquals(60, n(g2, "cashMovement.cashRepayments"), 0.001);
        assertEquals(60, n(g2, "cashMovement.netMovement"), 0.001);
    }

    @Test
    void test04b_nonCashRepayment_createsNoCashEvent() throws Exception {
        long sale = creditSale(john, "100", at(D1, 10, 0, 0));
        act(at(D2, 11, 0, 0), () -> repay(john, null, sale, "KHQR", "60"));
        JsonNode g2 = grand(daily(D2));
        assertEquals(60, n(method(g2.get("repayments"), "KHQR"), "total"), 0.001);
        assertEquals(0, n(g2, "repayments.cash"), 0.001);
        assertEquals(0, n(g2, "cashMovement.netMovement"), 0.001);
    }

    // ── 5-6, 20. refunds never rewrite the sale's day ───────────────────────────────────────────────────────────

    @Test
    void test05_nextDayRefund_isItsOwnDatedEvent() throws Exception {
        long sale = paidSale(john, null, "100", part("CASH", "100"), at(D1, 10, 0, 0));
        String day1Before = daily(D1);
        act(at(D2, 9, 0, 0), () -> refund(john, null, sale, "CASH", "20").andExpect(status().isOk()));
        assertEquals(ledgersOnly(day1Before), ledgersOnly(daily(D1)), "a later refund must not change the sale's day");
        JsonNode g1 = grand(day1Before);
        assertEquals(100, n(g1, "sales.totalSales"), 0.001);
        assertEquals(0, n(g1, "refunds.total"), 0.001);
        JsonNode g2 = grand(daily(D2));
        assertEquals(0, n(g2, "sales.totalSales"), 0.001);
        assertEquals(-20, n(g2, "refunds.cash"), 0.001);
        assertEquals(-20, n(g2, "refunds.total"), 0.001);
        assertEquals(-20, n(g2, "cashMovement.cashRefunds"), 0.001);
        assertEquals(-20, n(g2, "cashMovement.netMovement"), 0.001);
        assertEquals(0, n(g2, "payments.total"), 0.001); // a refund is not negative sales payments
    }

    @Test
    void test06_and_20_partialAndFullRefund_saleStaysRecognisedOnItsDay() throws Exception {
        long partial = paidSale(john, null, "100", part("CASH", "100"), at(D1, 10, 0, 0));
        long full = paidSale(john, null, "50", part("CASH", "50"), at(D1, 11, 0, 0));
        act(at(D2, 9, 0, 0), () -> {
            refund(john, null, partial, "CASH", "20").andExpect(status().isOk());
            refund(john, null, full, "CASH", "50").andExpect(status().isOk());
        });
        assertEquals("PARTIALLY_REFUNDED", saleColumn(partial, "status"));
        assertEquals("REFUNDED", saleColumn(full, "status"));
        JsonNode g1 = grand(daily(D1));
        assertEquals(2, n(g1, "sales.salesCount"), 0);
        assertEquals(150, n(g1, "sales.totalSales"), 0.001);
        JsonNode g2 = grand(daily(D2));
        assertEquals(0, n(g2, "sales.salesCount"), 0);
        assertEquals(-70, n(g2, "refunds.total"), 0.001);
    }

    // ── 7. delayed payment ──────────────────────────────────────────────────────────────────────────────────────

    @Test
    void test07_ticketOpenedDay1PaidDay2_isASaleOfDay2() throws Exception {
        long sale = newSale(john, "100");
        em.flush();
        em.createNativeQuery("update sales set created_at = ?1 where id = ?2").setParameter(1, at(D1, 10, 0, 0))
                .setParameter(2, sale).executeUpdate();
        em.clear();
        assertNull(saleColumn(sale, "completed_at"), "an unpaid ticket is not a sale yet");
        JsonNode d1 = grand(daily(D1));
        assertEquals(0, n(d1, "sales.salesCount"), 0);
        act(at(D2, 14, 0, 0), () -> pay(john, null, sale, part("CASH", "100")).andExpect(status().isOk()));
        completedAt(sale, at(D2, 14, 0, 0));
        assertEquals(0, n(grand(daily(D1)), "sales.salesCount"), 0); // Day 1 never gains the sale
        JsonNode d2 = grand(daily(D2));
        assertEquals(1, n(d2, "sales.salesCount"), 0);
        assertEquals(100, n(d2, "payments.total"), 0.001);
    }

    @Test
    void test07b_creditSaleCompletedDay1_fullyRepaidDay2() throws Exception {
        long sale = creditSale(john, "100", at(D1, 10, 0, 0));
        act(at(D2, 14, 0, 0), () -> repay(john, null, sale, "CASH", "100"));
        JsonNode d1 = grand(daily(D1));
        assertEquals(100, n(d1, "sales.totalSales"), 0.001);
        assertEquals(0, n(d1, "payments.total"), 0.001);
        JsonNode d2 = grand(daily(D2));
        assertEquals(0, n(d2, "sales.totalSales"), 0.001);
        assertEquals(100, n(d2, "repayments.total"), 0.001);
        assertEquals("PAID", saleColumn(sale, "status"));
    }

    // ── 8-11. who owns what ─────────────────────────────────────────────────────────────────────────────────────

    @Test
    void test08_and_09_crossShiftCrossRegisterPayment_saleToA_moneyToB() throws Exception {
        long sale = newSale(john, "100");                                // Sale.shift = shift A (register A)
        act(at(D1, 10, 0, 0), () -> pay(mary, regB, sale, part("CASH", "60") + "," + part("KHQR", "40")).andExpect(status().isOk()));
        completedAt(sale, at(D1, 10, 0, 0));
        String json = daily(D1);
        JsonNode a = shiftNode(json, storeA, regA, shiftA);
        JsonNode b = shiftNode(json, storeA, regB, shiftB);
        assertNotNull(a);
        assertNotNull(b);
        assertEquals(1, n(a, "totals.sales.salesCount"), 0);   // the sale belongs to A ...
        assertEquals(100, n(a, "totals.sales.totalSales"), 0.001);
        assertEquals(0, n(a, "totals.payments.total"), 0.001); // ... and A received none of the money
        assertEquals(0, n(a, "totals.cashMovement.netMovement"), 0.001);
        assertEquals(0, n(b, "totals.sales.salesCount"), 0);   // B sold nothing ...
        assertEquals(60, n(b, "totals.payments.cash"), 0.001); // ... but received it all
        assertEquals(40, n(method(b.get("totals").get("payments"), "KHQR"), "total"), 0.001);
        assertEquals(60, n(b, "totals.cashMovement.netMovement"), 0.001);
        // the register nodes carry the same split
        assertEquals(0, n(registerNode(json, storeA, regA), "totals.payments.total"), 0.001);
        assertEquals(100, n(registerNode(json, storeA, regB), "totals.payments.total"), 0.001);
    }

    @Test
    void test10_and_11_multipleStoresAndRegisters_neverCrossAggregate() throws Exception {
        paidSale(john, null, "100", part("CASH", "100"), at(D1, 10, 0, 0));      // store A, register A
        paidSale(mary, regB, "50", part("KHQR", "50"), at(D1, 11, 0, 0));        // store A, register B
        paidSale(boss, regC, "70", part("CASH", "70"), at(D1, 12, 0, 0));        // store B, register C
        String json = daily(D1);
        assertEquals(150, n(storeNode(json, storeA), "totals.sales.totalSales"), 0.001);
        assertEquals(70, n(storeNode(json, storeB), "totals.sales.totalSales"), 0.001);
        assertEquals(220, n(tree(json).get("financials"), "totals.sales.totalSales"), 0.001);
        assertEquals(100, n(registerNode(json, storeA, regA), "totals.sales.totalSales"), 0.001);
        assertEquals(50, n(registerNode(json, storeA, regB), "totals.sales.totalSales"), 0.001);
        assertEquals(70, n(registerNode(json, storeB, regC), "totals.sales.totalSales"), 0.001);
        assertNull(registerNode(json, storeA, regC), "a store never holds another store's register");
        // cash follows the register that took it: store A's drawer got john's 100 (mary's sale was KHQR), store B's got 70
        assertEquals(100, n(storeNode(json, storeA).get("totals"), "cashMovement.netMovement"), 0.001);
        assertEquals(70, n(storeNode(json, storeB).get("totals"), "cashMovement.netMovement"), 0.001);
        assertEquals(170, n(grand(json), "cashMovement.netMovement"), 0.001);
    }

    // ── 12. several shifts on one register ───────────────────────────────────────────────────────────────────────

    @Test
    void test12_twoShiftsOneRegister_activityAddsUp_drawerBalancesAreNotSummed() throws Exception {
        paidSale(john, null, "50", part("CASH", "50"), at(D1, 9, 0, 0));
        mockMvc.perform(post("/api/shifts/{id}/close", shiftA).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"closingCash\":150}")).andExpect(status().isOk());
        long second = openShift(john, regA);                                    // the afternoon shift on the same drawer
        paidSale(john, null, "30", part("CASH", "30"), at(D1, 15, 0, 0));
        String json = daily(D1);
        JsonNode reg = registerNode(json, storeA, regA);
        assertEquals(80, n(reg, "totals.sales.totalSales"), 0.001);
        assertEquals(80, n(reg, "totals.payments.cash"), 0.001);
        assertEquals(80, n(reg, "totals.cashMovement.netMovement"), 0.001);
        assertEquals(2, reg.get("shifts").size());
        // each shift keeps its OWN stored reconciliation figures
        assertEquals(100, n(shiftNode(json, storeA, regA, shiftA), "reconciliation.openingCash"), 0.001);
        assertEquals(100, n(shiftNode(json, storeA, regA, second), "reconciliation.openingCash"), 0.001);
        // and nothing at register / store / grand level carries a drawer balance
        for (JsonNode totals : new JsonNode[] {reg.get("totals"), storeNode(json, storeA).get("totals"), grand(json)}) {
            for (String key : new String[] {"openingCash", "closingCash", "expectedCash", "variance"}) {
                assertFalse(totals.has(key) || totals.get("cashMovement").has(key), "totals must not carry " + key);
            }
        }
    }

    // ── 13, 29. midnight ────────────────────────────────────────────────────────────────────────────────────────

    @Test
    void test13_and_29_aShiftSpanningMidnight_eventsFollowTheirOwnTimestamp() throws Exception {
        long before = paidSale(john, null, "40", part("CASH", "40"), at(D1, 23, 59, 59));
        long after = paidSale(john, null, "60", part("CASH", "60"), at(D2, 0, 0, 0));
        String d1 = daily(D1);
        String d2 = daily(D2);
        assertEquals(40, n(grand(d1), "sales.totalSales"), 0.001);
        assertEquals(40, n(grand(d1), "payments.cash"), 0.001);
        assertEquals(40, n(grand(d1), "cashMovement.netMovement"), 0.001);
        assertEquals(60, n(grand(d2), "sales.totalSales"), 0.001);
        assertEquals(60, n(grand(d2), "payments.cash"), 0.001);
        assertEquals(60, n(grand(d2), "cashMovement.netMovement"), 0.001);
        // the one shift is listed once on each day with only that day's slice - never duplicated
        assertEquals(1, registerNode(d1, storeA, regA).get("shifts").size());
        assertEquals(1, registerNode(d2, storeA, regA).get("shifts").size());
        assertTrue(before > 0 && after > 0);
        // 00:00:00 +07 exactly is the NEW day, 23:59:59 the old one, for refunds as well
        act(at(D1, 23, 59, 59), () -> refund(john, null, before, "CASH", "10").andExpect(status().isOk()));
        act(at(D2, 0, 0, 0), () -> refund(john, null, after, "CASH", "5").andExpect(status().isOk()));
        assertEquals(-10, n(grand(daily(D1)), "refunds.total"), 0.001);
        assertEquals(-5, n(grand(daily(D2)), "refunds.total"), 0.001);
    }

    // ── 14-16. frozen tax / discount ─────────────────────────────────────────────────────────────────────────────

    @Test
    void test14_taxAndDiscount_useTheStoredSaleValues() throws Exception {
        long sale = newSale(john, product("100", true), false, ",\"invoiceDiscount\":10");
        act(at(D1, 10, 0, 0), () -> pay(john, null, sale, part("CASH", "200")).andExpect(status().isOk()));
        completedAt(sale, at(D1, 10, 0, 0));
        assertEquals("PAID", saleColumn(sale, "status"));
        assertEquals(99.0, new BigDecimal(saleColumn(sale, "grand_total")).doubleValue(), 0.001); // 100 - 10 + 9
        BigDecimal subtotal = new BigDecimal(saleColumn(sale, "subtotal"));
        BigDecimal discount = new BigDecimal(saleColumn(sale, "discount_amount"));
        BigDecimal tax = new BigDecimal(saleColumn(sale, "tax_amount"));
        BigDecimal grandTotal = new BigDecimal(saleColumn(sale, "grand_total"));
        assertTrue(tax.signum() > 0 && discount.signum() > 0, "the fixture must really have tax and discount");
        JsonNode s = grand(daily(D1)).get("sales");
        assertEquals(subtotal.doubleValue(), s.get("subtotal").asDouble(), 0.001);
        assertEquals(discount.doubleValue(), s.get("discounts").asDouble(), 0.001);
        assertEquals(tax.doubleValue(), s.get("tax").asDouble(), 0.001);
        assertEquals(grandTotal.doubleValue(), s.get("totalSales").asDouble(), 0.001);
        assertEquals(grandTotal.subtract(tax).doubleValue(), s.get("salesBeforeTax").asDouble(), 0.001);
        // the stored identity: subtotal - discounts + charges + tax = total
        assertEquals(s.get("totalSales").asDouble(),
                s.get("subtotal").asDouble() - s.get("discounts").asDouble() + s.get("charges").asDouble() + s.get("tax").asDouble(), 0.001);
        // the legacy summary names the including-tax figure honestly
        JsonNode summary = tree(daily(D1)).get("summary");
        assertEquals(grandTotal.doubleValue(), summary.get("totalSales").asDouble(), 0.001);
        assertEquals(grandTotal.doubleValue(), summary.get("netSales").asDouble(), 0.001);
    }

    @Test
    void test15_and_16_changingProductTaxOrPrice_neverRewritesAnOldDay() throws Exception {
        Product p = product("100", true);
        long sale = newSale(john, p, false, "");
        act(at(D1, 10, 0, 0), () -> pay(john, null, sale, part("CASH", "200")).andExpect(status().isOk()));
        completedAt(sale, at(D1, 10, 0, 0));
        String before = daily(D1);
        assertTrue(n(grand(before), "sales.tax") > 0);
        Product live = productRepository.findById(p.getId()).orElseThrow();
        live.setTaxEnabled(false);
        live.setTaxRate(0);
        live.setPrice(new BigDecimal("999"));
        productRepository.saveAndFlush(live);
        long sale2 = newSale(john, live, false, "");
        act(at(D2, 10, 0, 0), () -> pay(john, null, sale2, part("CASH", "2000")).andExpect(status().isOk()));
        completedAt(sale2, at(D2, 10, 0, 0));
        assertEquals(ledgersOnly(before), ledgersOnly(daily(D1)), "today's tax and price settings must not touch a past day");
        assertEquals(0, n(grand(daily(D2)), "sales.tax"), 0.001); // the new sale used the new settings
    }

    // ── 17-19. legacy / unassigned ──────────────────────────────────────────────────────────────────────────────

    @Test
    void test17_unassignedSale_isNotDropped_andNotGivenARegister() throws Exception {
        long sale = paidSale(john, null, "100", part("CASH", "100"), at(D1, 10, 0, 0));
        em.createNativeQuery("update sales set shift_id = null where id = ?1").setParameter(1, sale).executeUpdate();
        String json = daily(D1);
        JsonNode un = tree(json).get("financials").get("unassigned").get("totals");
        assertEquals(1, n(un, "sales.salesCount"), 0);
        assertEquals(100, n(un, "sales.totalSales"), 0.001);
        for (JsonNode st : tree(json).get("financials").get("stores")) {
            assertEquals(0, n(st, "totals.sales.salesCount"), 0, "no store may absorb a shift-less sale");
        }
        assertEquals(100, n(grand(json), "sales.totalSales"), 0.001); // still in the grand total
    }

    @Test
    void test18_unassignedPayment_isVisibleAsUnassigned() throws Exception {
        long sale = paidSale(john, null, "100", part("KHQR", "100"), at(D1, 10, 0, 0));
        em.createNativeQuery("update payments set shift_id = null where sale_id = ?1").setParameter(1, sale).executeUpdate();
        String json = daily(D1);
        JsonNode un = tree(json).get("financials").get("unassigned").get("totals");
        assertEquals(100, n(method(un.get("payments"), "KHQR"), "total"), 0.001);
        assertEquals(0, n(registerNode(json, storeA, regA), "totals.payments.total"), 0.001);
        assertEquals(100, n(grand(json), "payments.total"), 0.001);
    }

    @Test
    void test18b_unassignedLegacyCashPayment_usesItsStoredAmount_becauseItHasNoLedger() throws Exception {
        long sale = paidSale(john, null, "100", part("CASH", "100"), at(D1, 10, 0, 0));
        // a legacy payment: no shift and (it predates the ledger) no cash event
        em.createNativeQuery("update payments set shift_id = null where sale_id = ?1").setParameter(1, sale).executeUpdate();
        em.createNativeQuery("delete from cash_events where sale_id = ?1").setParameter(1, sale).executeUpdate();
        JsonNode un = tree(daily(D1)).get("financials").get("unassigned").get("totals");
        assertEquals(100, n(un, "payments.cash"), 0.001);
        assertEquals(0, n(un, "cashMovement.netMovement"), 0.001);
    }

    @Test
    void test19_cashEventsCanNeverBeUnassigned_byTheSchema() throws Exception {
        Object nullable = em.createNativeQuery("select is_nullable from information_schema.columns "
                + "where table_schema = database() and table_name = 'cash_events' and column_name = 'shift_id'").getSingleResult();
        assertEquals("NO", nullable.toString());
        paidSale(john, null, "10", part("CASH", "10"), at(D1, 10, 0, 0));
        assertEquals(0, n(tree(daily(D1)).get("financials").get("unassigned").get("totals"), "cashMovement.netMovement"), 0.001);
    }

    // ── 21-22, 30. what is not a sale; completed_at ─────────────────────────────────────────────────────────────

    @Test
    void test21_draftHoldInProgress_areNotSales_andHaveNoCompletedAt() throws Exception {
        long draft = newSale(john, "10");
        long hold = newSale(john, "20");
        long inProgress = newSale(john, "30");
        mockMvc.perform(post("/api/pos/sales/{id}/hold", hold).with(john)).andExpect(status().isOk());
        em.flush();
        em.createNativeQuery("update sales set status = 'IN_PROGRESS' where id = ?1").setParameter(1, inProgress).executeUpdate();
        em.clear();
        for (long id : new long[] {draft, hold, inProgress}) {
            assertNull(saleColumn(id, "completed_at"), "ticket " + id + " is not a sale");
        }
        // even if one of them carried a date it would still not be a sale
        em.createNativeQuery("update sales set completed_at = ?1 where id in (?2, ?3, ?4)").setParameter(1, at(D1, 10, 0, 0))
                .setParameter(2, draft).setParameter(3, hold).setParameter(4, inProgress).executeUpdate();
        assertEquals(0, n(grand(daily(D1)), "sales.salesCount"), 0);
    }

    @Test
    void test22_voidedTickets_areExcluded() throws Exception {
        long unpaid = newSale(john, "10");
        mockMvc.perform(put("/api/pos/sales/{id}/void", unpaid).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"reason\":\"mistake\"}")).andExpect(status().isOk());
        long credit = creditSale(john, "40", at(D1, 10, 0, 0));
        assertEquals(40, n(grand(daily(D1)), "sales.totalSales"), 0.001);
        mockMvc.perform(put("/api/pos/sales/{id}/void", credit).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"reason\":\"cancelled\"}")).andExpect(status().is4xxClientError());
        assertEquals("CREDIT", saleColumn(credit, "status")); // a completed sale can no longer be voided (Phase 2G-4A)
        assertEquals(1, n(grand(daily(D1)), "sales.salesCount"), 0);
    }

    @Test
    void test30_completedAt_isSetOnceAtTheRealBusinessEvent_andNeverMoved() throws Exception {
        long ticket = newSale(john, "100");
        assertNull(saleColumn(ticket, "completed_at"));
        Instant before = Instant.now().minusSeconds(2);
        pay(john, null, ticket, part("CASH", "100")).andExpect(status().isOk());
        String paidCompleted = saleColumn(ticket, "completed_at");
        assertNotNull(paidCompleted, "PAID sets it");
        assertWithinASecond(saleColumn(ticket, "paid_at"), paidCompleted, "it is the very paid_at the payment stamped");
        assertTrue(Instant.parse(paidCompleted.replace(' ', 'T').substring(0, 19) + "Z").isAfter(before));

        long credit = newSale(john, product("50", false), true, "");
        makeCredit(john, credit);
        String creditCompleted = saleColumn(credit, "completed_at");
        assertNotNull(creditCompleted, "CREDIT sets it");
        assertWithinASecond(saleColumn(credit, "credit_issued_at"), creditCompleted, "it is the very credit_issued_at");

        refund(john, null, ticket, "CASH", "10").andExpect(status().isOk());
        repay(john, null, credit, "CASH", "50");                               // credit -> PAID
        assertEquals("PAID", saleColumn(credit, "status"));
        assertEquals(paidCompleted, saleColumn(ticket, "completed_at"), "a refund never moves it");
        assertEquals(creditCompleted, saleColumn(credit, "completed_at"), "clearing the credit never moves it");
    }

    // ── 23. credit return ────────────────────────────────────────────────────────────────────────────────────────

    @Test
    void test23_creditReturn_isADatedEvent_andTheSaleKeepsItsOriginalAmountOnItsDay() throws Exception {
        long sale = creditSale(john, "100", at(D1, 10, 0, 0));
        String day1Before = daily(D1);
        act(at(D2, 9, 0, 0), () -> refund(john, null, sale, "CASH", "30").andExpect(status().isOk()));
        assertEquals(70, new BigDecimal(saleColumn(sale, "grand_total")).doubleValue(), 0.001, "the in-place rewrite still happens");
        assertEquals(ledgersOnly(day1Before), ledgersOnly(daily(D1)), "but the day of the sale is not rewritten");
        JsonNode g1 = grand(day1Before);
        assertEquals(100, n(g1, "sales.totalSales"), 0.001);       // the ORIGINAL amount (70 + 30 returned)
        assertEquals(0, n(g1, "creditReturns.returnedAmount"), 0.001);
        JsonNode g2 = grand(daily(D2));
        assertEquals(0, n(g2, "sales.totalSales"), 0.001);
        assertEquals(1, n(g2, "creditReturns.count"), 0);
        assertEquals(30, n(g2, "creditReturns.returnedAmount"), 0.001);
        assertEquals(0, n(g2, "refunds.total"), 0.001);            // nothing was paid, so no money moved
        assertEquals(0, n(g2, "cashMovement.netMovement"), 0.001);
        // the event belongs to the shift that processed it
        assertEquals(30, n(shiftNode(daily(D2), storeA, regA, shiftA), "totals.creditReturns.returnedAmount"), 0.001);
    }

    // ── 24-26. manual cash events ────────────────────────────────────────────────────────────────────────────────

    @Test
    void test24_to_26_manualCashEvents_moveTheDrawerOnly() throws Exception {
        act(at(D1, 10, 0, 0), () -> {
            cashEvent(john, shiftA, "CASH_IN", "10");
            cashEvent(john, shiftA, "PAID_IN", "5");
            cashEvent(john, shiftA, "CASH_OUT", "3");
            cashEvent(john, shiftA, "PAID_OUT", "2");
        });
        JsonNode g = grand(daily(D1));
        assertEquals(10, n(g, "cashMovement.cashIn"), 0.001);
        assertEquals(5, n(g, "cashMovement.paidIn"), 0.001);
        assertEquals(-3, n(g, "cashMovement.cashOut"), 0.001);
        assertEquals(-2, n(g, "cashMovement.paidOut"), 0.001);
        assertEquals(10, n(g, "cashMovement.netMovement"), 0.001);
        assertEquals(0, n(g, "sales.salesCount"), 0);
        assertEquals(0, n(g, "payments.total"), 0.001);
        assertEquals(0, n(g, "refunds.total"), 0.001);
        assertEquals(0, n(g, "repayments.total"), 0.001);
    }

    @Test
    void test_theSignedLedgerFormula_matchesTheShiftReports() throws Exception {
        // opening 100 + 50 sale + 25 repayment - 20 refund + 10 + 5 - 3 - 2 = 165, and the movement alone is +65
        long credit = creditSale(john, "25", at(D1, 8, 0, 0));
        long cash = paidSale(john, null, "50", part("CASH", "50"), at(D1, 9, 0, 0));
        act(at(D1, 10, 0, 0), () -> {
            repay(john, null, credit, "CASH", "25");
            refund(john, null, cash, "CASH", "20").andExpect(status().isOk());
            cashEvent(john, shiftA, "CASH_IN", "10");
            cashEvent(john, shiftA, "PAID_IN", "5");
            cashEvent(john, shiftA, "CASH_OUT", "3");
            cashEvent(john, shiftA, "PAID_OUT", "2");
        });
        JsonNode m = grand(daily(D1)).get("cashMovement");
        assertEquals(65, m.get("netMovement").asDouble(), 0.001);
        String x = mockMvc.perform(get("/api/shifts/{id}/x-report", shiftA).with(boss)).andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        assertEquals(165, ((Number) JsonPath.read(x, "$.cashDrawer.expectedCash")).doubleValue(), 0.001);
        assertEquals(100 + m.get("netMovement").asDouble(), ((Number) JsonPath.read(x, "$.cashDrawer.expectedCash")).doubleValue(), 0.001);
    }

    // ── 27-28. no double counting; method breakdown ─────────────────────────────────────────────────────────────

    @Test
    void test27_cashIsTakenFromTheLedgerOnce_changeIsNotCounted() throws Exception {
        // 150 handed over for a 100 sale: the payment row says 150, the drawer kept 100
        paidSale(john, null, "100", part("CASH", "150"), at(D1, 10, 0, 0));
        JsonNode g = grand(daily(D1));
        assertEquals(100, n(g, "payments.cash"), 0.001);
        assertEquals(100, n(g, "cashMovement.saleCash"), 0.001);
        assertEquals(100, n(g, "cashMovement.netMovement"), 0.001); // not 200: Payment + CashEvent are not added
        assertEquals(100, n(g, "sales.totalSales"), 0.001);
    }

    @Test
    void test28_splitPaymentMethods_reconcileWithTheLedger() throws Exception {
        paidSale(john, null, "100", part("CASH", "40") + "," + part("KHQR", "35") + "," + part("CARD", "25"), at(D1, 10, 0, 0));
        JsonNode p = grand(daily(D1)).get("payments");
        assertEquals(40, n(method(p, "CASH"), "total"), 0.001);
        assertEquals(35, n(method(p, "KHQR"), "total"), 0.001);
        assertEquals(25, n(method(p, "CARD"), "total"), 0.001);
        assertEquals(100, p.get("total").asDouble(), 0.001);
        assertEquals(40, p.get("cash").asDouble(), 0.001);
        assertEquals(60, p.get("nonCash").asDouble(), 0.001);
        assertEquals(40, n(grand(daily(D1)), "cashMovement.saleCash"), 0.001);
        assertEquals(3, p.get("byMethod").size()); // data-driven: exactly the methods that were used
    }

    // ── store / register / method filters (prepared, internal) ───────────────────────────────────────────────────

    @Autowired private com.kaknnea.pos.service.DailyFinancialReportService dailyService;

    @Test
    void filters_followTheRightOwnership() throws Exception {
        paidSale(john, null, "100", part("CASH", "100"), at(D1, 10, 0, 0));
        paidSale(mary, regB, "50", part("KHQR", "50"), at(D1, 11, 0, 0));
        paidSale(boss, regC, "70", part("CASH", "70"), at(D1, 12, 0, 0));
        em.flush();
        em.clear();
        var all = dailyService.build(D1);
        assertEquals(220, all.getTotals().getSales().getTotalSales().doubleValue(), 0.001);
        var storeOnly = dailyService.build(D1, new com.kaknnea.pos.service.DailyFinancialReportService.Filter(storeB, null, null, null));
        assertEquals(70, storeOnly.getTotals().getSales().getTotalSales().doubleValue(), 0.001);
        var regOnly = dailyService.build(D1, new com.kaknnea.pos.service.DailyFinancialReportService.Filter(null, regB, null, null));
        assertEquals(50, regOnly.getTotals().getPayments().getTotal().doubleValue(), 0.001);
        var shiftOnly = dailyService.build(D1, new com.kaknnea.pos.service.DailyFinancialReportService.Filter(null, null, shiftA, null));
        assertEquals(100, shiftOnly.getTotals().getPayments().getTotal().doubleValue(), 0.001);
        var khqr = dailyService.build(D1, new com.kaknnea.pos.service.DailyFinancialReportService.Filter(null, null, null, "khqr"));
        assertEquals(50, khqr.getTotals().getPayments().getTotal().doubleValue(), 0.001);
        assertEquals(0, khqr.getTotals().getPayments().getCash().doubleValue(), 0.001);
    }

    // ── compatibility and security ───────────────────────────────────────────────────────────────────────────────

    @Test
    void theLegacyFieldsAreStillThere_andAgreeWithTheNewOnes() throws Exception {
        paidSale(john, null, "100", part("CASH", "60") + "," + part("KHQR", "40"), at(D1, 10, 0, 0));
        JsonNode root = tree(daily(D1));
        for (String key : new String[] {"summary", "topProducts", "cashiers", "payments", "shifts", "financials"}) {
            assertTrue(root.has(key), key);
        }
        assertEquals(1, root.get("summary").get("salesCount").asLong());
        assertEquals(100, root.get("summary").get("grossSales").asDouble(), 0.001);
        assertEquals(2, root.get("payments").size());
        assertEquals(1, root.get("topProducts").size());
        assertEquals(1, root.get("cashiers").size());
        assertEquals("Asia/Phnom_Penh", root.get("financials").get("timezone").asText());
        assertEquals(D1.toString(), root.get("financials").get("date").asText());
        // shifts: the day slice, with register and store
        boolean sawA = false;
        for (JsonNode s : root.get("shifts")) {
            if (s.get("shiftId").asLong() == shiftA) {
                sawA = true;
                assertEquals(100, s.get("salesTotal").asDouble(), 0.001);
                assertEquals(regA, s.get("registerId").asLong());
                assertEquals(storeA, s.get("storeId").asLong());
            }
        }
        assertTrue(sawA);
    }

    @Test
    void shiftSalesAreScopedToTheReportDate_notAllTime() throws Exception {
        paidSale(john, null, "100", part("CASH", "100"), at(D1, 10, 0, 0));
        paidSale(john, null, "30", part("CASH", "30"), at(D2, 10, 0, 0));
        JsonNode s1 = shiftNode(daily(D1), storeA, regA, shiftA);
        JsonNode s2 = shiftNode(daily(D2), storeA, regA, shiftA);
        assertEquals(100, n(s1, "totals.sales.totalSales"), 0.001);
        assertEquals(30, n(s2, "totals.sales.totalSales"), 0.001);
    }

    @Test
    void whoMayReadTheDailyReport() throws Exception {
        paidSale(john, null, "10", part("CASH", "10"), at(D1, 10, 0, 0));
        String url = "/api/reports/daily";
        mockMvc.perform(get(url).with(as("cashier@kaknnea.local", "ROLE_CASHIER", "PERM_POS_SALE")).param("date", D1.toString()))
                .andExpect(status().isForbidden());
        for (RequestPostProcessor who : new RequestPostProcessor[] {
                boss,
                as("manager@kaknnea.local", "ROLE_MANAGER"),
                as("owner@kaknnea.local", "ROLE_OWNER"),
                as("owner@kaknnea.local", "ROLE_OWNER"),                       // ADMIN without any report permission
                as("accountant@kaknnea.local", "ROLE_ACCOUNTANT", "PERM_REPORTS_VIEW")}) {
            mockMvc.perform(get(url).with(who).param("date", D1.toString())).andExpect(status().isOk());
            mockMvc.perform(get("/api/reports/daily.csv").with(who).param("date", D1.toString())).andExpect(status().isOk());
        }
        mockMvc.perform(get(url).param("date", D1.toString())).andExpect(status().is4xxClientError());
        mockMvc.perform(get(url).with(as("accountant@kaknnea.local", "ROLE_CLERK", "PERM_SETTINGS_MANAGE"))
                .param("date", D1.toString())).andExpect(status().isForbidden());
    }

    @Test
    void theDailyPdfAndCsv_useTheCorrectedFigures() throws Exception {
        paidSale(john, null, "100", part("CASH", "100"), at(D1, 10, 0, 0));
        String csv = mockMvc.perform(get("/api/reports/daily.csv").with(boss).param("date", D1.toString()))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        assertTrue(csv.contains(D1 + ",100.00,100.00,1"), csv);
        byte[] pdf = mockMvc.perform(get("/api/reports/daily-z-report.pdf").with(boss).param("date", D1.toString()))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsByteArray();
        assertEquals("%PDF-", new String(pdf, 0, 5));
    }

    // ═══════════════════════════════════════════════════════════════════════════════════════════════════════════════
    // Phase 2G-3: filters, validation, unassigned scope, shift rows, reconciliation, late completion
    // ═══════════════════════════════════════════════════════════════════════════════════════════════════════════════

    private ResultActions dailyGet(LocalDate day, String... keyValues) throws Exception {
        em.flush();
        em.clear();
        var req = get("/api/reports/daily").with(boss).param("date", day.toString());
        for (int i = 0; i < keyValues.length; i += 2) {
            req = req.param(keyValues[i], keyValues[i + 1]);
        }
        return mockMvc.perform(req);
    }

    private String dailyOk(LocalDate day, String... keyValues) throws Exception {
        return dailyGet(day, keyValues).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
    }

    private String z(long shift) throws Exception {
        em.flush();
        em.clear();
        return mockMvc.perform(get("/api/shifts/{id}/z-report", shift).with(boss)).andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
    }

    private String x(long shift) throws Exception {
        em.flush();
        em.clear();
        return mockMvc.perform(get("/api/shifts/{id}/x-report", shift).with(boss)).andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
    }

    private static double jp(String json, String path) {
        return ((Number) JsonPath.read(json, path)).doubleValue();
    }

    private static JsonNode shiftAnywhere(String json, long shiftId) throws Exception {
        JsonNode fin = tree(json).get("financials");
        for (JsonNode st : fin.get("stores")) {
            for (JsonNode r : st.get("registers")) {
                for (JsonNode sh : r.get("shifts")) {
                    if (sh.get("shiftId").asLong() == shiftId) {
                        return sh;
                    }
                }
            }
            for (JsonNode sh : st.get("shiftsWithoutRegister")) {
                if (sh.get("shiftId").asLong() == shiftId) {
                    return sh;
                }
            }
        }
        for (JsonNode sh : fin.get("unassigned").get("shifts")) {
            if (sh.get("shiftId").asLong() == shiftId) {
                return sh;
            }
        }
        return null;
    }

    /** Three registers in two stores, one sale each, so every filter has something different to select. */
    private void threeRegisterDay() throws Exception {
        paidSale(john, null, "100", part("CASH", "100"), at(D1, 10, 0, 0));       // store A / register A / shift A
        paidSale(mary, regB, "50", part("KHQR", "50"), at(D1, 11, 0, 0));        // store A / register B / shift B
        paidSale(boss, regC, "70", part("CASH", "70"), at(D1, 12, 0, 0));        // store B / register C / shift C
    }

    // ── endpoint filters ─────────────────────────────────────────────────────────────────────────────────────────

    @Test
    void filters_dateOnly_echoesNoFilters() throws Exception {
        threeRegisterDay();
        String json = dailyOk(D1);
        assertEquals(220, jp(json, "$.financials.totals.sales.totalSales"), 0.001);
        assertEquals(D1.toString(), JsonPath.read(json, "$.filters.date"));
        assertEquals("Asia/Phnom_Penh", JsonPath.read(json, "$.filters.timezone"));
        for (String f : new String[] {"storeId", "registerId", "shiftId", "paymentMethod"}) {
            assertNull(JsonPath.read(json, "$.filters." + f), f + " is null when not given");
        }
        assertNull(JsonPath.read(json, "$.filterSemantics")); // no method filter: nothing to explain
        assertEquals("INCLUDED", JsonPath.read(json, "$.financials.unassigned.scope"));
    }

    @Test
    void filters_dateAndStore() throws Exception {
        threeRegisterDay();
        String a = dailyOk(D1, "storeId", String.valueOf(storeA));
        assertEquals(150, jp(a, "$.financials.totals.sales.totalSales"), 0.001);
        assertEquals(150, jp(a, "$.financials.totals.payments.total"), 0.001);
        assertEquals(1, JsonPath.<java.util.List<?>>read(a, "$.financials.stores").size());
        assertEquals(storeA, ((Number) JsonPath.read(a, "$.filters.storeId")).longValue());
        String b = dailyOk(D1, "storeId", String.valueOf(storeB));
        assertEquals(70, jp(b, "$.financials.totals.sales.totalSales"), 0.001);
        assertEquals(70, jp(b, "$.financials.totals.cashMovement.netMovement"), 0.001);
        // the legacy sections follow the same scope
        assertEquals(1, JsonPath.<java.util.List<?>>read(b, "$.cashiers").size());
        assertEquals(70, jp(b, "$.cashiers[0].salesTotal"), 0.001);
        assertEquals(1, JsonPath.<java.util.List<?>>read(b, "$.topProducts").size());
    }

    @Test
    void filters_dateAndRegister_and_storePlusRegister() throws Exception {
        threeRegisterDay();
        String r = dailyOk(D1, "registerId", String.valueOf(regB));
        assertEquals(50, jp(r, "$.financials.totals.sales.totalSales"), 0.001);
        assertEquals(50, jp(r, "$.financials.totals.payments.total"), 0.001);
        String both = dailyOk(D1, "storeId", String.valueOf(storeA), "registerId", String.valueOf(regA));
        assertEquals(100, jp(both, "$.financials.totals.sales.totalSales"), 0.001);
        assertEquals(regA, ((Number) JsonPath.read(both, "$.filters.registerId")).longValue());
    }

    @Test
    void filters_dateAndShift_meansActivityOwnedByThatShift_notMoneyForItsSales() throws Exception {
        long sale = newSale(john, "100");                                        // sale owned by shift A
        act(at(D1, 10, 0, 0), () -> pay(mary, regB, sale, part("CASH", "60") + "," + part("KHQR", "40")).andExpect(status().isOk()));
        completedAt(sale, at(D1, 10, 0, 0));
        String a = dailyOk(D1, "shiftId", String.valueOf(shiftA));
        assertEquals(100, jp(a, "$.financials.totals.sales.totalSales"), 0.001);   // the sale it created ...
        assertEquals(0, jp(a, "$.financials.totals.payments.total"), 0.001);       // ... but none of the money it did not take
        assertEquals(0, jp(a, "$.financials.totals.cashMovement.netMovement"), 0.001);
        String b = dailyOk(D1, "shiftId", String.valueOf(shiftB));
        assertEquals(0, jp(b, "$.financials.totals.sales.totalSales"), 0.001);
        assertEquals(100, jp(b, "$.financials.totals.payments.total"), 0.001);
        assertEquals(60, jp(b, "$.financials.totals.cashMovement.netMovement"), 0.001);
        // and a register filter splits them the same way (each ledger by ITS OWN shift's register)
        assertEquals(0, jp(dailyOk(D1, "registerId", String.valueOf(regA)), "$.financials.totals.payments.total"), 0.001);
        assertEquals(100, jp(dailyOk(D1, "registerId", String.valueOf(regB)), "$.financials.totals.payments.total"), 0.001);
    }

    @Test
    void filters_dateAndPaymentMethod_and_storePlusMethod() throws Exception {
        paidSale(john, null, "100", part("CASH", "40") + "," + part("KHQR", "60"), at(D1, 10, 0, 0));
        paidSale(boss, regC, "70", part("KHQR", "70"), at(D1, 11, 0, 0));
        String k = dailyOk(D1, "paymentMethod", "KHQR");
        assertEquals(130, jp(k, "$.financials.totals.payments.total"), 0.001);
        assertEquals(0, jp(k, "$.financials.totals.payments.cash"), 0.001);
        assertEquals(170, jp(k, "$.financials.totals.sales.totalSales"), 0.001); // sales are NOT filtered by method
        assertEquals("KHQR", JsonPath.read(k, "$.filters.paymentMethod"));
        String both = dailyOk(D1, "storeId", String.valueOf(storeA), "paymentMethod", "KHQR");
        assertEquals(60, jp(both, "$.financials.totals.payments.total"), 0.001);
        // the lower-case form and the alias SaleService itself would store are accepted and normalised
        assertEquals("KHQR", JsonPath.read(dailyOk(D1, "paymentMethod", "khqr"), "$.filters.paymentMethod"));
        assertEquals("CARD", JsonPath.read(dailyOk(D1, "paymentMethod", "credit_card"), "$.filters.paymentMethod"));
    }

    @Test
    void extendedPosMethods_acledaCheckOther_succeedAndStayNonCash() throws Exception {
        paidSale(john, null, "15", part("ACLEDA", "15"), at(D1, 10, 0, 0));
        paidSale(john, null, "25", part("CHECK", "25"), at(D1, 10, 5, 0));
        paidSale(john, null, "10", part("OTHER", "10"), at(D1, 10, 10, 0));

        String report = dailyOk(D1, "shiftId", String.valueOf(shiftA));
        assertEquals(50, jp(report, "$.financials.totals.payments.total"), 0.001);
        assertEquals(0, jp(report, "$.financials.totals.payments.cash"), 0.001);
        assertEquals(50, jp(report, "$.financials.totals.payments.nonCash"), 0.001);
        assertEquals(15, jp(dailyOk(D1, "paymentMethod", "ACLEDA"), "$.financials.totals.payments.total"), 0.001);
        assertEquals(25, jp(dailyOk(D1, "paymentMethod", "CHECK"), "$.financials.totals.payments.total"), 0.001);
        assertEquals(10, jp(dailyOk(D1, "paymentMethod", "OTHER"), "$.financials.totals.payments.total"), 0.001);
    }

    // ── validation ──────────────────────────────────────────────────────────────────────────────────────────────

    @Test
    void validation_unknownIdsAre404_inconsistentCombinationsAndUnknownMethodsAre400() throws Exception {
        threeRegisterDay();
        dailyGet(D1, "storeId", "999999").andExpect(status().isNotFound());
        dailyGet(D1, "registerId", "999999").andExpect(status().isNotFound());
        dailyGet(D1, "shiftId", "999999").andExpect(status().isNotFound());
        // register B belongs to store A, not store B
        dailyGet(D1, "storeId", String.valueOf(storeB), "registerId", String.valueOf(regB)).andExpect(status().isBadRequest());
        // shift A is on register A, not register B / not store B
        dailyGet(D1, "registerId", String.valueOf(regB), "shiftId", String.valueOf(shiftA)).andExpect(status().isBadRequest());
        dailyGet(D1, "storeId", String.valueOf(storeB), "shiftId", String.valueOf(shiftA)).andExpect(status().isBadRequest());
        dailyGet(D1, "paymentMethod", "BITCOIN").andExpect(status().isBadRequest());
        // the consistent versions of the same combinations are fine
        dailyGet(D1, "storeId", String.valueOf(storeA), "registerId", String.valueOf(regB), "shiftId", String.valueOf(shiftB))
                .andExpect(status().isOk());
        // the message is the project's usual {"message": ...}
        String msg = dailyGet(D1, "paymentMethod", "BITCOIN").andReturn().getResponse().getContentAsString();
        assertTrue(msg.contains("Unsupported payment method"), msg);
    }

    @Test
    void validation_neverBypassesAuthorization() throws Exception {
        threeRegisterDay();
        RequestPostProcessor cashier = as("cashier@kaknnea.local", "ROLE_CASHIER", "PERM_POS_SALE");
        mockMvc.perform(get("/api/reports/daily").with(cashier).param("date", D1.toString()).param("storeId", String.valueOf(storeB)))
                .andExpect(status().isForbidden());
        mockMvc.perform(get("/api/reports/daily").with(cashier).param("date", D1.toString()).param("storeId", "999999"))
                .andExpect(status().isForbidden()); // not even a 404 that would reveal which stores exist
        mockMvc.perform(get("/api/reports/daily").param("date", D1.toString()).param("shiftId", String.valueOf(shiftA)))
                .andExpect(status().is4xxClientError());
    }

    @Test
    void existingEndpoints_ignoreTheNewParameters_andStillWork() throws Exception {
        threeRegisterDay();
        mockMvc.perform(get("/api/reports/daily.csv").with(boss).param("date", D1.toString()).param("storeId", "999999"))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/reports/daily-z-report.pdf").with(boss).param("date", D1.toString()).param("paymentMethod", "x"))
                .andExpect(status().isOk());
    }

    // ── payment-method filter semantics ──────────────────────────────────────────────────────────────────────────

    @Test
    void methodFilter_money_followsTheMethod_salesAndCreditReturnsAreExplicitlyNotAttributable() throws Exception {
        long split = paidSale(john, null, "100", part("CASH", "40") + "," + part("KHQR", "60"), at(D1, 10, 0, 0));
        long credit = creditSale(john, "50", at(D1, 11, 0, 0));
        act(at(D1, 12, 0, 0), () -> {
            repay(john, null, credit, "CASH", "20");
            repay(john, null, credit, "KHQR", "15");
            refund(john, null, split, "CASH", "5").andExpect(status().isOk());
            refund(john, null, split, "KHQR", "10").andExpect(status().isOk());
            cashEvent(john, shiftA, "CASH_IN", "10");
        });
        String all = dailyOk(D1);
        assertEquals(150, jp(all, "$.financials.totals.sales.totalSales"), 0.001);
        assertEquals(10, jp(all, "$.financials.totals.cashMovement.cashIn"), 0.001);

        String khqr = dailyOk(D1, "paymentMethod", "KHQR");
        assertEquals(60, jp(khqr, "$.financials.totals.payments.total"), 0.001);
        assertEquals(-10, jp(khqr, "$.financials.totals.refunds.total"), 0.001);
        assertEquals(15, jp(khqr, "$.financials.totals.repayments.total"), 0.001);
        assertEquals(0, jp(khqr, "$.financials.totals.cashMovement.netMovement"), 0.001); // no cash event is a KHQR event
        assertEquals(150, jp(khqr, "$.financials.totals.sales.totalSales"), 0.001);        // sales are shown in full
        assertEquals("NOT_ATTRIBUTABLE", JsonPath.read(khqr, "$.filterSemantics.sales"));
        assertEquals("FILTERED", JsonPath.read(khqr, "$.filterSemantics.payments"));
        assertEquals("FILTERED", JsonPath.read(khqr, "$.filterSemantics.refunds"));
        assertEquals("FILTERED", JsonPath.read(khqr, "$.filterSemantics.repayments"));
        assertEquals("NOT_ATTRIBUTABLE", JsonPath.read(khqr, "$.filterSemantics.creditReturns"));
        assertEquals("EMPTY_FOR_METHOD", JsonPath.read(khqr, "$.filterSemantics.cashMovement"));

        String cash = dailyOk(D1, "paymentMethod", "CASH");
        assertEquals(40, jp(cash, "$.financials.totals.payments.total"), 0.001);
        assertEquals(-5, jp(cash, "$.financials.totals.refunds.total"), 0.001);
        assertEquals(20, jp(cash, "$.financials.totals.repayments.total"), 0.001);
        // only the ledger events that ARE payments: 40 sale + 20 repayment - 5 refund; the manual CASH_IN is not a payment
        assertEquals(55, jp(cash, "$.financials.totals.cashMovement.netMovement"), 0.001);
        assertEquals(0, jp(cash, "$.financials.totals.cashMovement.cashIn"), 0.001);
        assertEquals("PAYMENT_EVENTS_ONLY", JsonPath.read(cash, "$.filterSemantics.cashMovement"));
        assertEquals(150, jp(cash, "$.financials.totals.sales.totalSales"), 0.001);
    }

    // ── unassigned under filters ─────────────────────────────────────────────────────────────────────────────────

    private void legacyUnassignedDay() throws Exception {
        paidSale(john, null, "100", part("CASH", "100"), at(D1, 9, 0, 0));                   // a normal store-A sale
        long legacySale = paidSale(john, null, "30", part("KHQR", "30"), at(D1, 10, 0, 0));
        em.createNativeQuery("update sales set shift_id = null where id = ?1").setParameter(1, legacySale).executeUpdate();
        em.createNativeQuery("update payments set shift_id = null where sale_id = ?1").setParameter(1, legacySale).executeUpdate();
        long credit = creditSale(john, "40", at(D1, 11, 0, 0));
        act(at(D1, 12, 0, 0), () -> refund(john, null, credit, "CASH", "10").andExpect(status().isOk())); // a credit return
        em.createNativeQuery("update sale_credit_returns set shift_id = null where sale_id = ?1").setParameter(1, credit).executeUpdate();
    }

    @Test
    void unassigned_withNoFilter_isIncludedInTheTotals() throws Exception {
        legacyUnassignedDay();
        String json = dailyOk(D1);
        assertEquals("INCLUDED", JsonPath.read(json, "$.financials.unassigned.scope"));
        assertEquals(true, JsonPath.read(json, "$.financials.unassigned.includedInTotals"));
        assertEquals(1, jp(json, "$.financials.unassigned.totals.sales.salesCount"), 0);
        assertEquals(30, jp(json, "$.financials.unassigned.totals.sales.totalSales"), 0.001);
        assertEquals(30, jp(json, "$.financials.unassigned.totals.payments.total"), 0.001);
        assertEquals(1, jp(json, "$.financials.unassigned.totals.creditReturns.count"), 0);
        // 100 + 30 + 40 = 170 in the grand total, 140 of it under store A
        assertEquals(170, jp(json, "$.financials.totals.sales.totalSales"), 0.001);
        assertEquals(140, jp(json, "$.financials.stores[0].totals.sales.totalSales"), 0.001);
    }

    @Test
    void unassigned_underAScopeFilter_isShownButOutsideTheSelectedScope() throws Exception {
        legacyUnassignedDay();
        for (String[] filter : new String[][] {
                {"storeId", String.valueOf(storeA)}, {"registerId", String.valueOf(regA)}, {"shiftId", String.valueOf(shiftA)}}) {
            String json = dailyOk(D1, filter);
            assertEquals("OUTSIDE_SELECTED_SCOPE", JsonPath.read(json, "$.financials.unassigned.scope"), filter[0]);
            assertEquals(false, JsonPath.read(json, "$.financials.unassigned.includedInTotals"), filter[0]);
            // still visible, never silently dropped and never given an owner ...
            assertEquals(30, jp(json, "$.financials.unassigned.totals.sales.totalSales"), 0.001, filter[0]);
            assertEquals(30, jp(json, "$.financials.unassigned.totals.payments.total"), 0.001, filter[0]);
            assertEquals(1, jp(json, "$.financials.unassigned.totals.creditReturns.count"), 0, filter[0]);
            // ... and not added to the selected scope's total
            assertEquals(140, jp(json, "$.financials.totals.sales.totalSales"), 0.001, filter[0]);
        }
    }

    @Test
    void unassigned_underAMethodFilter_isFilteredByMethodButStillIncluded() throws Exception {
        legacyUnassignedDay();
        String json = dailyOk(D1, "paymentMethod", "KHQR");
        assertEquals("INCLUDED", JsonPath.read(json, "$.financials.unassigned.scope"));
        assertEquals(30, jp(json, "$.financials.unassigned.totals.payments.total"), 0.001);
        String cash = dailyOk(D1, "paymentMethod", "CASH");
        assertEquals(0, jp(cash, "$.financials.unassigned.totals.payments.total"), 0.001); // the legacy payment was KHQR
        assertEquals("INCLUDED", JsonPath.read(cash, "$.financials.unassigned.scope"));
    }

    // ── shifts without a register / without a store ─────────────────────────────────────────────────────────────

    @Test
    void shiftWithoutRegister_staysUnderItsStore_withoutAnInventedRegister() throws Exception {
        long sale = paidSale(john, null, "100", part("CASH", "100"), at(D1, 10, 0, 0));
        act(at(D1, 11, 0, 0), () -> refund(john, null, sale, "CASH", "10").andExpect(status().isOk()));
        em.flush();
        em.createNativeQuery("update shifts set register_id = null where id = ?1").setParameter(1, shiftA).executeUpdate();
        String json = daily(D1);
        JsonNode store = storeNode(json, storeA);
        assertNotNull(store);
        assertEquals(1, store.get("shiftsWithoutRegister").size());
        JsonNode row = store.get("shiftsWithoutRegister").get(0);
        assertEquals(shiftA, row.get("shiftId").asLong());
        assertEquals(100, n(row, "totals.sales.totalSales"), 0.001);
        assertEquals(100, n(row, "totals.payments.cash"), 0.001);
        assertEquals(-10, n(row, "totals.refunds.total"), 0.001);
        assertEquals(90, n(row, "totals.cashMovement.netMovement"), 0.001);
        assertNull(registerNode(json, storeA, regA), "no register may be invented for it");
        assertEquals(90, n(store, "totals.cashMovement.netMovement"), 0.001); // still counted in the store
        // a store filter keeps it; a register filter cannot match it
        assertEquals(100, jp(dailyOk(D1, "storeId", String.valueOf(storeA)), "$.financials.totals.sales.totalSales"), 0.001);
        assertEquals(0, jp(dailyOk(D1, "registerId", String.valueOf(regB)), "$.financials.totals.sales.totalSales"), 0.001);
    }

    @Test
    void storelessShift_goesToUnassigned_andOnlyAShiftFilterCanSelectIt() throws Exception {
        paidSale(john, null, "100", part("CASH", "100"), at(D1, 10, 0, 0));
        paidSale(mary, regB, "50", part("CASH", "50"), at(D1, 11, 0, 0));
        em.flush();
        em.createNativeQuery("update shifts set register_id = null, store_id = null where id = ?1").setParameter(1, shiftA).executeUpdate();
        String json = daily(D1);
        JsonNode row = shiftAnywhere(json, shiftA);
        assertNotNull(row);
        assertEquals(1, tree(json).get("financials").get("unassigned").get("shifts").size());
        assertEquals(100, n(row, "totals.sales.totalSales"), 0.001);
        assertEquals(50, n(storeNode(json, storeA), "totals.sales.totalSales"), 0.001); // store A holds only register B's sale
        assertEquals(150, n(grand(json), "sales.totalSales"), 0.001);                   // nothing lost from the grand total
        // no store / register filter can match a shift that has neither; a shift filter can
        assertEquals(50, jp(dailyOk(D1, "storeId", String.valueOf(storeA)), "$.financials.totals.sales.totalSales"), 0.001);
        String byShift = dailyOk(D1, "shiftId", String.valueOf(shiftA));
        assertEquals(100, jp(byShift, "$.financials.totals.sales.totalSales"), 0.001);
        assertEquals(1, JsonPath.<java.util.List<?>>read(byShift, "$.financials.unassigned.shifts").size());
    }

    // ── several shifts on one register; cross-shift refund / repayment / credit return ───────────────────────────

    @Test
    void twoShiftsOneRegister_everyLedgerStaysWithItsOwnShift_andTheRegisterAddsThemOnce() throws Exception {
        creditSale(john, "100", at(D1, 8, 0, 0));
        long cashSale = paidSale(john, null, "50", part("CASH", "50"), at(D1, 9, 0, 0));
        mockMvc.perform(post("/api/shifts/{id}/close", shiftA).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"closingCash\":150}")).andExpect(status().isOk());          // morning: 100 opening + 50 sale
        long afternoon = openShift(john, regA);
        long credit2 = creditSale(john, "100", at(D1, 13, 30, 0));
        long earlierCredit = creditSale(john, "10", at(D1, 13, 40, 0));
        em.flush();
        act(at(D1, 14, 0, 0), () -> {
            repay(john, null, earlierCredit, "CASH", "10");
            refund(john, null, cashSale, "CASH", "20").andExpect(status().isOk());
            cashEvent(john, afternoon, "CASH_IN", "10");
        });
        act(at(D1, 16, 0, 0), () -> refund(john, null, credit2, "CASH", "30").andExpect(status().isOk())); // credit return
        String json = daily(D1);
        JsonNode m = shiftNode(json, storeA, regA, shiftA);
        JsonNode a = shiftNode(json, storeA, regA, afternoon);
        assertEquals(2, n(m, "totals.sales.salesCount"), 0);           // morning: credit 100 + cash 50
        assertEquals(150, n(m, "totals.sales.totalSales"), 0.001);
        assertEquals(50, n(m, "totals.payments.total"), 0.001);
        assertEquals(0, n(m, "totals.refunds.total"), 0.001);
        assertEquals(0, n(m, "totals.repayments.total"), 0.001);
        assertEquals(0, n(m, "totals.creditReturns.returnedAmount"), 0.001);
        assertEquals(50, n(m, "totals.cashMovement.netMovement"), 0.001);
        assertEquals(2, n(a, "totals.sales.salesCount"), 0);           // afternoon: two credit sales
        assertEquals(110, n(a, "totals.sales.totalSales"), 0.001);
        assertEquals(10, n(a, "totals.repayments.cash"), 0.001);
        assertEquals(-20, n(a, "totals.refunds.cash"), 0.001);
        assertEquals(30, n(a, "totals.creditReturns.returnedAmount"), 0.001);
        assertEquals(10 - 20 + 10, n(a, "totals.cashMovement.netMovement"), 0.001);
        JsonNode reg = registerNode(json, storeA, regA);
        assertEquals(4, n(reg, "totals.sales.salesCount"), 0);          // each counted once
        assertEquals(260, n(reg, "totals.sales.totalSales"), 0.001);
        assertEquals(50, n(reg, "totals.payments.total"), 0.001);
        assertEquals(10, n(reg, "totals.repayments.total"), 0.001);
        assertEquals(-20, n(reg, "totals.refunds.total"), 0.001);
        assertEquals(30, n(reg, "totals.creditReturns.returnedAmount"), 0.001);
        assertEquals(50, n(reg, "totals.cashMovement.netMovement"), 0.001);
    }

    @Test
    void crossShiftRefund_saleToA_refundToB_andREFUND_CASHinB() throws Exception {
        long sale = paidSale(john, null, "100", part("CASH", "100"), at(D1, 10, 0, 0));
        act(at(D1, 11, 0, 0), () -> refund(mary, regB, sale, "CASH", "20").andExpect(status().isOk()));
        String json = daily(D1);
        JsonNode a = shiftNode(json, storeA, regA, shiftA);
        JsonNode b = shiftNode(json, storeA, regB, shiftB);
        assertEquals(100, n(a, "totals.sales.totalSales"), 0.001);
        assertEquals(0, n(a, "totals.refunds.total"), 0.001);
        assertEquals(0, n(a, "totals.cashMovement.cashRefunds"), 0.001);
        assertEquals(0, n(b, "totals.sales.totalSales"), 0.001);
        assertEquals(-20, n(b, "totals.refunds.cash"), 0.001);
        assertEquals(-20, n(b, "totals.cashMovement.cashRefunds"), 0.001);
    }

    @Test
    void crossShiftRepayment_saleToA_repaymentAndCashRepaymentToB() throws Exception {
        long sale = creditSale(john, "100", at(D1, 10, 0, 0));
        act(at(D1, 11, 0, 0), () -> repay(mary, regB, sale, "CASH", "60"));
        String json = daily(D1);
        JsonNode a = shiftNode(json, storeA, regA, shiftA);
        JsonNode b = shiftNode(json, storeA, regB, shiftB);
        assertEquals(100, n(a, "totals.sales.totalSales"), 0.001);
        assertEquals(0, n(a, "totals.repayments.total"), 0.001);
        assertEquals(0, n(a, "totals.cashMovement.cashRepayments"), 0.001);
        assertEquals(0, n(b, "totals.sales.totalSales"), 0.001);
        assertEquals(60, n(b, "totals.repayments.cash"), 0.001);
        assertEquals(60, n(b, "totals.cashMovement.cashRepayments"), 0.001);
    }

    @Test
    void crossShiftCreditReturn_originalSaleToA_returnToB() throws Exception {
        long sale = creditSale(john, "100", at(D1, 10, 0, 0));
        act(at(D1, 11, 0, 0), () -> refund(mary, regB, sale, "CASH", "30").andExpect(status().isOk()));
        String json = daily(D1);
        JsonNode a = shiftNode(json, storeA, regA, shiftA);
        JsonNode b = shiftNode(json, storeA, regB, shiftB);
        assertEquals(100, n(a, "totals.sales.totalSales"), 0.001);        // the original amount, on A
        assertEquals(0, n(a, "totals.creditReturns.returnedAmount"), 0.001);
        assertEquals(0, n(b, "totals.sales.totalSales"), 0.001);
        assertEquals(30, n(b, "totals.creditReturns.returnedAmount"), 0.001); // the return, on B
    }

    // ── overnight and shift listing ─────────────────────────────────────────────────────────────────────────────

    @Test
    void overnightShift_isListedOnItsClosingDay_withNoFinancialActivityThere() throws Exception {
        paidSale(john, null, "50", part("CASH", "50"), at(D1, 20, 30, 0));
        mockMvc.perform(post("/api/shifts/{id}/close", shiftA).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"closingCash\":150}")).andExpect(status().isOk());
        em.flush();
        em.createNativeQuery("update shifts set opened_at = ?1, closed_at = ?2 where id = ?3")
                .setParameter(1, at(D1, 20, 0, 0)).setParameter(2, at(D2, 2, 0, 0)).setParameter(3, shiftA).executeUpdate();
        String d1 = daily(D1);
        JsonNode day1 = shiftNode(d1, storeA, regA, shiftA);
        assertEquals(50, n(day1, "totals.sales.totalSales"), 0.001);
        assertTrue(day1.get("appearsBecause").toString().contains("OPENED") && day1.get("appearsBecause").toString().contains("ACTIVITY"));
        assertTrue(day1.get("spansDates").asBoolean() && day1.get("dateSlice").asBoolean(), "closes on the next day");

        String d2 = daily(D2);
        JsonNode day2 = shiftNode(d2, storeA, regA, shiftA);
        assertNotNull(day2, "its count / close happened on Oct 8, so Oct 8 lists it");
        assertTrue(day2.get("appearsBecause").toString().contains("CLOSED"), day2.get("appearsBecause").toString());
        assertFalse(day2.get("appearsBecause").toString().contains("ACTIVITY"));
        assertTrue(day2.get("spansDates").asBoolean() && day2.get("dateSlice").asBoolean(), "opened the day before");
        // the reconciliation event is not a sale, a payment or a cash movement
        assertEquals(0, n(day2, "totals.sales.salesCount"), 0);
        assertEquals(0, n(day2, "totals.payments.total"), 0.001);
        assertEquals(0, n(day2, "totals.cashMovement.netMovement"), 0.001);
        assertEquals(0, n(grand(d2), "sales.totalSales"), 0.001);
        // one row per day: never a duplicate on either date
        assertEquals(1, registerNode(d1, storeA, regA).get("shifts").size());
        assertEquals(1, registerNode(d2, storeA, regA).get("shifts").size());
        // the reconciliation is the shift's own, and identical on both days (so a client must not add it up)
        assertEquals(day1.get("reconciliation"), day2.get("reconciliation"));
        assertEquals("Z_FINAL", day2.get("reconciliation").get("source").asText());
        // a day the shift neither touched nor opened/closed on does not list it
        assertNull(shiftNode(daily(D2.plusDays(1)), storeA, regA, shiftA));
    }

    @Test
    void aShiftThatNeitherOpenedClosedNorMovedMoneyOnTheDateIsNotListed() throws Exception {
        String json = daily(D1);
        for (long id : new long[] {shiftA, shiftB, shiftC}) {
            assertNull(shiftAnywhere(json, id));
        }
    }

    // ── reconciliation sources ───────────────────────────────────────────────────────────────────────────────────

    @Test
    void reconciliation_openShift_isLive_andEqualsTheXReportsExpectedCash() throws Exception {
        paidSale(john, null, "100", part("CASH", "100"), at(D1, 10, 0, 0));
        act(at(D1, 11, 0, 0), () -> cashEvent(john, shiftA, "CASH_IN", "10"));
        JsonNode rec = shiftNode(daily(D1), storeA, regA, shiftA).get("reconciliation");
        assertEquals("LIVE", rec.get("source").asText());
        assertEquals(100, rec.get("openingCash").asDouble(), 0.001);
        assertEquals(210, rec.get("expectedCash").asDouble(), 0.001);
        assertEquals(jp(x(shiftA), "$.cashDrawer.expectedCash"), rec.get("expectedCash").asDouble(), 0.001);
        assertTrue(none(rec, "countedCash") && none(rec, "variance") && none(rec, "countedAt"));
        assertTrue(none(rec, "zReportNumber"));
    }

    @Test
    void reconciliation_pendingShift_usesTheFrozenCount() throws Exception {
        long ticket = newSale(john, "100"); // an open ticket: closing over it needs a manager's override
        assertTrue(ticket > 0);
        mockMvc.perform(post("/api/shifts/{id}/close", shiftA).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"closingCash\":400,\"forceClose\":true," + MGR + ",\"overrideReason\":\"ticket left open\"}"))
                .andExpect(status().isOk());
        assertEquals("PENDING_APPROVAL", saleColumnOfShift(shiftA, "status"));
        JsonNode rec = shiftAnywhere(daily(BusinessTime.today()), shiftA).get("reconciliation");
        assertEquals("PENDING_SNAPSHOT", rec.get("source").asText());
        assertEquals(400, rec.get("countedCash").asDouble(), 0.001);
        assertEquals(100, rec.get("expectedCash").asDouble(), 0.001);
        assertEquals(300, rec.get("variance").asDouble(), 0.001);
        assertFalse(none(rec, "countedAt"), "the instant the cashier counted");
        assertTrue(none(rec, "zReportNumber"), "not final: no Z Report exists yet");
    }

    @Test
    void reconciliation_closedShift_isTheImmutableZ_andLegacyClosedShiftFallsBackToItsStoredValues() throws Exception {
        paidSale(john, null, "50", part("CASH", "50"), at(D1, 10, 0, 0));
        mockMvc.perform(post("/api/shifts/{id}/close", shiftA).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"closingCash\":150}")).andExpect(status().isOk());
        String zr = z(shiftA);
        JsonNode rec = shiftNode(daily(D1), storeA, regA, shiftA).get("reconciliation");
        assertEquals("Z_FINAL", rec.get("source").asText());
        assertEquals(JsonPath.<String>read(zr, "$.reportNumber"), rec.get("zReportNumber").asText());
        assertEquals(jp(zr, "$.shift.closingCash"), rec.get("countedCash").asDouble(), 0.001);
        assertEquals(jp(zr, "$.shift.expectedCash"), rec.get("expectedCash").asDouble(), 0.001);
        assertEquals(jp(zr, "$.shift.variance"), rec.get("variance").asDouble(), 0.001);
        assertEquals(JsonPath.<String>read(zr, "$.shift.countedAt"), rec.get("countedAt").asText());
        // a shift closed before Z Reports existed has no Z: its own stored values are used and the source says so
        em.createNativeQuery("delete from shift_z_reports where shift_id = ?1").setParameter(1, shiftA).executeUpdate();
        JsonNode legacy = shiftNode(daily(D1), storeA, regA, shiftA).get("reconciliation");
        assertEquals("STORED_SHIFT", legacy.get("source").asText());
        assertEquals(150, legacy.get("countedCash").asDouble(), 0.001);
        assertTrue(none(legacy, "zReportNumber"));
    }

    /** Null fields are omitted from the JSON altogether, so "no value" is a missing OR a null node. */
    private static boolean none(JsonNode parent, String field) {
        JsonNode n = parent.path(field);
        return n.isMissingNode() || n.isNull();
    }

    private String saleColumnOfShift(long shift, String column) {
        em.flush();
        return em.createNativeQuery("select " + column + " from shifts where id = ?1").setParameter(1, shift).getSingleResult().toString();
    }

    @Test
    void reconciliation_neverAppearsInStoreRegisterOrGrandTotals() throws Exception {
        threeRegisterDay();
        String json = daily(D1);
        JsonNode fin = tree(json).get("financials");
        java.util.List<JsonNode> totals = new java.util.ArrayList<>();
        totals.add(fin.get("totals"));
        totals.add(fin.get("unassigned").get("totals"));
        for (JsonNode st : fin.get("stores")) {
            totals.add(st.get("totals"));
            st.get("registers").forEach(r -> totals.add(r.get("totals")));
            assertFalse(st.has("reconciliation"));
            st.get("registers").forEach(r -> assertFalse(r.has("reconciliation")));
        }
        for (JsonNode t : totals) {
            String text = t.toString();
            for (String banned : new String[] {"openingCash", "closingCash", "countedCash", "expectedCash", "variance"}) {
                assertFalse(text.contains(banned), "totals must not carry " + banned);
            }
        }
    }

    // ── late completion ──────────────────────────────────────────────────────────────────────────────────────────

    @Test
    void lateCompletion_isFlagged_andTheZReportIsUntouched() throws Exception {
        long ticket = newSale(john, "100");                                         // an open ticket on shift A
        paidSale(john, null, "40", part("CASH", "40"), at(D1, 10, 0, 0));
        mockMvc.perform(post("/api/shifts/{id}/close", shiftA).with(boss).contentType(MediaType.APPLICATION_JSON)
                .content("{\"closingCash\":140,\"forceClose\":true," + MGR + ",\"overrideReason\":\"ticket left open\"}"))
                .andExpect(status().isOk());
        em.flush();
        em.createNativeQuery("update shifts set closed_at = ?1 where id = ?2").setParameter(1, at(D1, 18, 0, 0)).setParameter(2, shiftA).executeUpdate();
        String zBefore = z(shiftA);
        assertEquals(1, jp(zBefore, "$.sales.salesCount"), 0);

        act(at(D2, 10, 0, 0), () -> pay(mary, regB, ticket, part("CASH", "100")).andExpect(status().isOk()));
        completedAt(ticket, at(D2, 10, 0, 0));

        JsonNode day2A = shiftNode(daily(D2), storeA, regA, shiftA);
        assertEquals(1, n(day2A, "totals.sales.salesCount"), 0);               // the sale is in the report ...
        assertEquals(100, n(day2A, "totals.sales.totalSales"), 0.001);         // ... still owned by shift A
        assertTrue(day2A.get("totals").get("sales").get("completedAfterShiftClose").asBoolean());
        assertEquals(1, n(day2A, "totals.sales.lateCompletionCount"), 0);
        assertEquals(100, n(day2A, "totals.sales.lateCompletionTotal"), 0.001);
        assertEquals(100, n(shiftNode(daily(D2), storeA, regB, shiftB), "totals.payments.total"), 0.001); // money on B
        JsonNode day1A = shiftNode(daily(D1), storeA, regA, shiftA);
        assertFalse(day1A.get("totals").get("sales").get("completedAfterShiftClose").asBoolean(), "the paid sale was before the close");
        assertTrue(n(grand(daily(D2)), "sales.lateCompletionCount") >= 1, "the flag rolls up");

        assertEquals(zBefore, z(shiftA), "the Z Report is frozen: the late sale is not in it");
        assertEquals(1, jp(z(shiftA), "$.sales.salesCount"), 0);
    }

    @Test
    void lateCompletion_afterThePendingCount_isFlaggedEvenThoughItPrecedesTheApproval() throws Exception {
        long ticket = newSale(john, "100");
        mockMvc.perform(post("/api/shifts/{id}/close", shiftA).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"closingCash\":400,\"forceClose\":true," + MGR + ",\"overrideReason\":\"ticket left open\"}"))
                .andExpect(status().isOk());
        assertEquals("PENDING_APPROVAL", saleColumnOfShift(shiftA, "status"));
        pay(mary, regB, ticket, part("CASH", "100")).andExpect(status().isOk());    // after the count, before the approval
        em.flush();
        mockMvc.perform(post("/api/shifts/{id}/approve-variance", shiftA).with(boss).contentType(MediaType.APPLICATION_JSON)
                .content("{\"managerEmail\":\"manager@kaknnea.local\",\"password\":\"Password123!\",\"note\":\"late ticket\"}"))
                .andExpect(status().isOk());
        String zr = z(shiftA);
        assertEquals(0, jp(zr, "$.sales.salesCount"), 0); // the count froze before the ticket was paid
        JsonNode row = shiftAnywhere(daily(BusinessTime.today()), shiftA);
        assertTrue(row.get("totals").get("sales").get("completedAfterShiftClose").asBoolean(),
                "completed after the CASHIER'S COUNT, although before the approval");
        assertEquals(zr, z(shiftA));
    }

    // ── Daily against X and Z ────────────────────────────────────────────────────────────────────────────────────

    private void fullShiftDay() throws Exception {
        paidSale(john, null, "100", part("CASH", "100"), at(D1, 9, 0, 0));
        long khqr = paidSale(john, null, "50", part("KHQR", "50"), at(D1, 9, 30, 0));
        long credit = creditSale(john, "40", at(D1, 10, 0, 0));
        act(at(D1, 11, 0, 0), () -> {
            repay(john, null, credit, "CASH", "25");
            refund(john, null, khqr, "KHQR", "10").andExpect(status().isOk());
            cashEvent(john, shiftA, "CASH_IN", "10");
            cashEvent(john, shiftA, "PAID_OUT", "5");
        });
    }

    private void assertShiftEquals(JsonNode d, String ref, boolean isZ) {
        assertEquals(jp(ref, "$.sales.salesCount"), n(d, "totals.sales.salesCount"), 0);
        assertEquals(jp(ref, "$.sales.grossSales"), n(d, "totals.sales.subtotal"), 0.001);
        assertEquals(jp(ref, "$.sales.discounts"), n(d, "totals.sales.discounts"), 0.001);
        assertEquals(jp(ref, "$.sales.tax"), n(d, "totals.sales.tax"), 0.001);
        assertEquals(jp(ref, "$.sales.netSales"), n(d, "totals.sales.totalSales"), 0.001);
        assertEquals(jp(ref, "$.payments.cash"), n(d, "totals.payments.cash"), 0.001);
        assertEquals(jp(ref, "$.payments.nonCash"), n(d, "totals.payments.nonCash"), 0.001);
        assertEquals(jp(ref, "$.payments.total"), n(d, "totals.payments.total"), 0.001);
        assertEquals(jp(ref, "$.refunds.cashRefunds"), n(d, "totals.refunds.cash"), 0.001);
        assertEquals(jp(ref, "$.refunds.nonCashRefunds"), n(d, "totals.refunds.nonCash"), 0.001);
        assertEquals(jp(ref, "$.refunds.totalRefunds"), n(d, "totals.refunds.total"), 0.001);
        assertEquals(jp(ref, "$.repayments.cashRepayments"), n(d, "totals.repayments.cash"), 0.001);
        assertEquals(jp(ref, "$.repayments.totalRepayments"), n(d, "totals.repayments.total"), 0.001);
        assertEquals(jp(ref, "$.cashDrawer.cashSales"), n(d, "totals.cashMovement.saleCash"), 0.001);
        assertEquals(jp(ref, "$.cashDrawer.cashRepayments"), n(d, "totals.cashMovement.cashRepayments"), 0.001);
        assertEquals(jp(ref, "$.cashDrawer.cashRefunds"), n(d, "totals.cashMovement.cashRefunds"), 0.001);
        assertEquals(jp(ref, "$.cashDrawer.cashIn"), n(d, "totals.cashMovement.cashIn"), 0.001);
        assertEquals(jp(ref, "$.cashDrawer.paidOut"), n(d, "totals.cashMovement.paidOut"), 0.001);
        // net movement is expected cash without the opening float
        assertEquals(jp(ref, "$.cashDrawer.expectedCash") - jp(ref, "$.cashDrawer.openingCash"),
                n(d, "totals.cashMovement.netMovement"), 0.001);
        assertEquals(jp(ref, "$.cashDrawer.expectedCash"), d.get("reconciliation").get("expectedCash").asDouble(), 0.001);
    }

    @Test
    void dailyVsX_forAnOpenShiftInsideOneDay() throws Exception {
        fullShiftDay();
        JsonNode d = shiftNode(daily(D1), storeA, regA, shiftA);
        assertShiftEquals(d, x(shiftA), false);
    }

    @Test
    void dailyVsZ_forAFinalizedShiftInsideOneDay() throws Exception {
        fullShiftDay();
        // opening 100 + cash 100 + repayment 25 + cash in 10 - paid out 5 = 230 (the KHQR refund moves no cash)
        mockMvc.perform(post("/api/shifts/{id}/close", shiftA).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"closingCash\":230}")).andExpect(status().isOk());
        JsonNode d = shiftNode(daily(D1), storeA, regA, shiftA);
        String zr = z(shiftA);
        assertShiftEquals(d, zr, true);
        assertEquals("Z_FINAL", d.get("reconciliation").get("source").asText());
        assertEquals(0, jp(zr, "$.shift.variance"), 0.001);
    }

    // ── queries ──────────────────────────────────────────────────────────────────────────────────────────────────

    @Test
    void theQueryCountDoesNotGrowWithTheNumberOfShiftOpeners() throws Exception {
        paidSale(john, null, "10", part("CASH", "10"), at(D1, 10, 0, 0));          // day 1: one shift, one opener
        paidSale(john, null, "10", part("CASH", "10"), at(D2, 10, 0, 0));          // day 2: three shifts, three openers
        paidSale(mary, regB, "10", part("CASH", "10"), at(D2, 11, 0, 0));
        paidSale(boss, regC, "10", part("CASH", "10"), at(D2, 12, 0, 0));
        Statistics stats = em.getEntityManagerFactory().unwrap(SessionFactory.class).getStatistics();
        daily(D2); // warm anything lazily initialised once per context
        stats.clear();
        daily(D1);
        long oneOpener = stats.getPrepareStatementCount();
        stats.clear();
        daily(D2);
        long threeOpeners = stats.getPrepareStatementCount();
        System.out.println("DAILY QUERY COUNT: 1 opener=" + oneOpener + " 3 openers=" + threeOpeners);
        assertEquals(oneOpener, threeOpeners, "no per-opener (roles) queries any more");
        assertTrue(threeOpeners <= 14, "a constant, small number of grouped statements: " + threeOpeners);
        // and none of them loads a User's roles
    }

    // ── Phase 2G-4C: credit-return metadata and cash-refund accounting clarity ──────────────────────────────────────

    @Test
    void test31_normalCreditReturn_isMarkedLiveAndExact_amountsUnchanged() throws Exception {
        long sale = creditSale(john, "100", at(D1, 10, 0, 0));
        act(at(D2, 9, 0, 0), () -> refund(john, null, sale, "CASH", "30").andExpect(status().isOk()));
        JsonNode cr = grand(daily(D2)).get("creditReturns");
        assertEquals(30, cr.get("returnedAmount").asDouble(), 0.001);
        assertEquals(1, cr.get("count").asInt());
        assertEquals(1, cr.get("bySource").size());
        JsonNode src = cr.get("bySource").get(0);
        assertEquals("LIVE", src.get("source").asText());
        assertEquals("EXACT", src.get("datePrecision").asText());
        assertEquals(30, src.get("returnedAmount").asDouble(), 0.001);
        // still owned by the processing shift, on its real day
        JsonNode shiftCr = shiftNode(daily(D2), storeA, regA, shiftA).get("totals").get("creditReturns");
        assertEquals(30, shiftCr.get("returnedAmount").asDouble(), 0.001);
        assertEquals("LIVE", shiftCr.get("bySource").get(0).get("source").asText());
        assertEquals(0, grand(daily(D1)).get("creditReturns").get("bySource").size(), "no returns on the sale's own day");
    }

    @Test
    void test32_cashRefundOfACreditReturn_isInRefundsAndNeverAnAdditionalOutflow() throws Exception {
        long sale = creditSale(john, "100", at(D1, 10, 0, 0));
        act(at(D1, 11, 0, 0), () -> repay(john, null, sale, "CASH", "60"));
        // returning 50 of the 100: the debt falls to 50 and the 60 already paid exceeds it, so 10 goes back as cash
        act(at(D2, 9, 0, 0), () -> refund(john, null, sale, "CASH", "50").andExpect(status().isOk()));
        String json = daily(D2);
        JsonNode g = grand(json);
        assertEquals(50, g.get("creditReturns").get("returnedAmount").asDouble(), 0.001);
        assertEquals(10, g.get("creditReturns").get("cashRefunded").asDouble(), 0.001);
        assertEquals(-10, g.get("refunds").get("cash").asDouble(), 0.001);
        assertEquals(-10, g.get("cashMovement").get("cashRefunds").asDouble(), 0.001);
        assertEquals(-10, g.get("cashMovement").get("netMovement").asDouble(), 0.001, "the drawer lost 10, not 20");
        JsonNode acc = g.get("creditReturns").get("cashRefundAccounting");
        assertTrue(acc.get("includedInRefunds").asBoolean());
        assertFalse(acc.get("additionalCashOutflow").asBoolean());
        // the per-source split adds up to the section totals
        assertEquals(10, g.get("creditReturns").get("bySource").get(0).get("cashRefunded").asDouble(), 0.001);
        // a payment-method filter does not change the credit-return section (NOT_ATTRIBUTABLE), only the money sections
        String khqr = mockMvc.perform(get("/api/reports/daily").with(boss).param("date", D2.toString()).param("paymentMethod", "KHQR"))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        assertEquals("NOT_ATTRIBUTABLE", JsonPath.read(khqr, "$.filterSemantics.creditReturns"));
        assertEquals(50, grand(khqr).get("creditReturns").get("returnedAmount").asDouble(), 0.001);
        assertEquals(0, grand(khqr).get("refunds").get("total").asDouble(), 0.001);
    }

    @Test
    void test33_backfillUndatedCreditReturn_isFlaggedAndNeverClaimsAnExactDate() throws Exception {
        long sale = creditSale(john, "100", at(D1, 10, 0, 0));
        // what V154 writes for a legacy return whose date was lost: no shift, dated at the sale's own completion
        em.flush();
        em.createNativeQuery("update sales set credit_return_amount = 25, grand_total = 75, total_amount = 75 where id = ?1")
                .setParameter(1, sale).executeUpdate();
        em.createNativeQuery("insert into sale_credit_returns (sale_id, customer_id, shift_id, returned_amount, returned_tax, cash_refunded, "
                + "created_by, created_at, source) values (?1, ?2, null, 25, 0, 0, null, ?3, 'BACKFILL_UNDATED')")
                .setParameter(1, sale).setParameter(2, customer.getId()).setParameter(3, at(D1, 10, 0, 0)).executeUpdate();
        em.clear();
        JsonNode day = tree(daily(D1));
        JsonNode cr = day.get("financials").get("unassigned").get("totals").get("creditReturns");
        assertEquals(25, cr.get("returnedAmount").asDouble(), 0.001);
        JsonNode src = cr.get("bySource").get(0);
        assertEquals("BACKFILL_UNDATED", src.get("source").asText());
        assertEquals("SALE_DAY_FALLBACK", src.get("datePrecision").asText());
        assertNull(src.get("createdAt"));
        assertNull(src.get("returnedAt"));
        // the grand total carries it exactly as before (the unassigned bucket is included without a scope filter)
        assertEquals(25, day.get("financials").get("totals").get("creditReturns").get("returnedAmount").asDouble(), 0.001);
        assertEquals("BACKFILL_UNDATED", day.get("financials").get("totals").get("creditReturns").get("bySource").get(0).get("source").asText());
        assertEquals(100, day.get("financials").get("totals").get("sales").get("totalSales").asDouble(), 0.001, "the sale keeps its original amount");
        assertEquals(0, grand(daily(D2)).get("creditReturns").get("bySource").size(), "it stays on the sale's day");
    }
}
