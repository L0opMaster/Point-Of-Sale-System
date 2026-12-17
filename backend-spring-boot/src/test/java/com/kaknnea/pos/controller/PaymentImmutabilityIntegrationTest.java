package com.kaknnea.pos.controller;

import org.junit.jupiter.api.extension.ExtendWith;
import static org.junit.jupiter.api.Assertions.assertEquals;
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
@TestPropertySource(locations = "classpath:application-test.properties",
        properties = "spring.jpa.properties.hibernate.generate_statistics=true")
class PaymentImmutabilityIntegrationTest {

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
            node.forEach(PaymentImmutabilityIntegrationTest::strip);
        } else if (node.isArray()) {
            node.forEach(PaymentImmutabilityIntegrationTest::strip);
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



    // ── 3-4. credit and its repayment ────────────────────────────────────────────────────────────────────────────




    // ── 5-6, 20. refunds never rewrite the sale's day ───────────────────────────────────────────────────────────



    // ── 7. delayed payment ──────────────────────────────────────────────────────────────────────────────────────



    // ── 8-11. who owns what ─────────────────────────────────────────────────────────────────────────────────────



    // ── 12. several shifts on one register ───────────────────────────────────────────────────────────────────────


    // ── 13, 29. midnight ────────────────────────────────────────────────────────────────────────────────────────


    // ── 14-16. frozen tax / discount ─────────────────────────────────────────────────────────────────────────────



    // ── 17-19. legacy / unassigned ──────────────────────────────────────────────────────────────────────────────





    // ── 21-22, 30. what is not a sale; completed_at ─────────────────────────────────────────────────────────────




    // ── 23. credit return ────────────────────────────────────────────────────────────────────────────────────────


    // ── 24-26. manual cash events ────────────────────────────────────────────────────────────────────────────────



    // ── 27-28. no double counting; method breakdown ─────────────────────────────────────────────────────────────



    // ── store / register / method filters (prepared, internal) ───────────────────────────────────────────────────

    @Autowired private com.kaknnea.pos.service.DailyFinancialReportService dailyService;


    // ── compatibility and security ───────────────────────────────────────────────────────────────────────────────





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






    // ── validation ──────────────────────────────────────────────────────────────────────────────────────────────




    // ── payment-method filter semantics ──────────────────────────────────────────────────────────────────────────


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




    // ── shifts without a register / without a store ─────────────────────────────────────────────────────────────



    // ── several shifts on one register; cross-shift refund / repayment / credit return ───────────────────────────





    // ── overnight and shift listing ─────────────────────────────────────────────────────────────────────────────



    // ── reconciliation sources ───────────────────────────────────────────────────────────────────────────────────




    /** Null fields are omitted from the JSON altogether, so "no value" is a missing OR a null node. */
    private static boolean none(JsonNode parent, String field) {
        JsonNode n = parent.path(field);
        return n.isMissingNode() || n.isNull();
    }

    private String saleColumnOfShift(long shift, String column) {
        em.flush();
        return em.createNativeQuery("select " + column + " from shifts where id = ?1").setParameter(1, shift).getSingleResult().toString();
    }


    // ── late completion ──────────────────────────────────────────────────────────────────────────────────────────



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



    // ── queries ──────────────────────────────────────────────────────────────────────────────────────────────────


    // ── Phase 2G-4B: a financial payment is never rewritten or removed ──────────────────────────────────────────────

    @Autowired private com.kaknnea.pos.service.PaymentService paymentService;

    private static String noClock(String json) {
        return json.replaceAll("\"generatedAt\":\"[^\"]*\"", "");
    }

    private ResultActions putPay(RequestPostProcessor who, long payment, String body) throws Exception {
        return mockMvc.perform(put("/api/payments/{id}", payment).with(who).contentType(MediaType.APPLICATION_JSON).content(body));
    }

    private ResultActions del(RequestPostProcessor who, long payment) throws Exception {
        return mockMvc.perform(org.springframework.test.web.servlet.request.MockMvcRequestBuilders
                .delete("/api/payments/{id}", payment).with(who).param("reason", "probe"));
    }

    private static String edit(String amount, String method) {
        return "{\"amount\":%s,\"paymentMethod\":\"%s\",\"reason\":\"probe\"}".formatted(amount, method);
    }

    private long paymentOf(long sale, String sign) {
        em.flush();
        em.clear();
        return ((Number) em.createNativeQuery("select id from payments where sale_id = ?1 and amount " + sign + " 0 order by id limit 1")
                .setParameter(1, sale).getSingleResult()).longValue();
    }

    /** Every financial fact a rejected call must leave untouched, for one sale and the shifts involved. */
    private String books(long sale) {
        em.flush();
        em.clear();
        StringBuilder sb = new StringBuilder();
        for (Object r : em.createNativeQuery("select id, status, amount, method, payment_method, shift_id, store_id, cast(created_at as char), sale_id, customer_id from payments where sale_id = ?1 order by id")
                .setParameter(1, sale).getResultList()) {
            sb.append(Arrays.toString((Object[]) r)).append('\n');
        }
        sb.append(Arrays.toString((Object[]) em.createNativeQuery("select status, grand_total, total_amount, tax_amount, paid_amount, cast(completed_at as char), credit_return_amount, stock_applied, shift_id from sales where id = ?1")
                .setParameter(1, sale).getSingleResult())).append('\n');
        for (Object r : em.createNativeQuery("select id, shift_id, type, amount, cast(created_at as char) from cash_events order by id").getResultList()) {
            sb.append(Arrays.toString((Object[]) r)).append('\n');
        }
        sb.append(em.createNativeQuery("select count(*) from customer_credit_allocations").getSingleResult()).append('|')
                .append(em.createNativeQuery("select count(*) from sale_credit_returns").getSingleResult()).append('|')
                .append(customerRepository.findById(customer.getId()).orElseThrow().getCreditBalance());
        return sb.toString();
    }

    private void assertRejected(RequestPostProcessor who, long sale, long payment, String putBody) throws Exception {
        String before = books(sale);
        putPay(who, payment, putBody).andExpect(status().is5xxServerError()); // the Payment controller maps business errors to 500
        del(who, payment).andExpect(status().is5xxServerError());
        assertEquals(before, books(sale), "a rejected payment mutation must change nothing");
        // the service enforces it itself, not only the controller
        var req = new com.kaknnea.pos.dto.PaymentDtos.UpdatePaymentRequest();
        req.setAmount(new BigDecimal("1"));
        req.setPaymentMethod("CASH");
        org.springframework.security.core.context.SecurityContextHolder.getContext().setAuthentication(
                new org.springframework.security.authentication.UsernamePasswordAuthenticationToken("owner@kaknnea.local", "x"));
        try {
            org.junit.jupiter.api.Assertions.assertThrows(com.kaknnea.pos.exception.ApiException.class,
                    () -> paymentService.updatePayment(payment, req));
            org.junit.jupiter.api.Assertions.assertThrows(com.kaknnea.pos.exception.ApiException.class,
                    () -> paymentService.deletePayment(payment, "x"));
        } finally {
            org.springframework.security.core.context.SecurityContextHolder.clearContext();
        }
        assertEquals(before, books(sale));
    }

    @Test
    void cashSalePayment_amountMethodAndShiftCannotBeRewritten_openShiftToo() throws Exception {
        long sale = paidSale(john, null, "10", part("CASH", "10"), at(D1, 10, 0, 0));
        long pay = paymentOf(sale, ">");
        String before = books(sale);
        putPay(boss, pay, edit("5", "CASH")).andExpect(status().is5xxServerError());
        putPay(boss, pay, edit("10", "KHQR")).andExpect(status().is5xxServerError());
        putPay(boss, pay, "{\"amount\":10,\"paymentMethod\":\"CASH\",\"shiftId\":" + shiftB + ",\"shift\":{\"id\":" + shiftB + "}}")
                .andExpect(status().is5xxServerError());
        assertEquals(before, books(sale));
        assertRejected(boss, sale, pay, edit("5", "KHQR"));
        assertEquals("CASH", em.createNativeQuery("select method from payments where id = ?1").setParameter(1, pay).getSingleResult());
    }

    @Test
    void refundPayment_cannotBecomeASalePayment_orChangeSign_orBeDeleted() throws Exception {
        long sale = paidSale(john, null, "50", part("CASH", "50"), at(D1, 10, 0, 0));
        refund(john, null, sale, "CASH", "20").andExpect(status().isOk());
        long refundRow = paymentOf(sale, "<");
        assertRejected(boss, sale, refundRow, edit("20", "CASH"));
        assertRejected(boss, sale, refundRow, edit("-20", "KHQR"));
        assertEquals("REFUNDED", em.createNativeQuery("select status from payments where id = ?1").setParameter(1, refundRow).getSingleResult());
    }

    @Test
    void paidSalePayment_cannotTurnTheSaleIntoCredit() throws Exception {
        long sale = paidSale(john, null, "50", part("CASH", "50"), at(D1, 10, 0, 0));
        long pay = paymentOf(sale, ">");
        assertRejected(boss, sale, pay, edit("1", "CASH"));
        assertEquals("PAID", saleColumn(sale, "status"));
    }

    @Test
    void repaymentPayment_cannotBeEditedOrDeleted_andNewRepaymentsStillWork() throws Exception {
        long sale = creditSale(john, "100", at(D1, 10, 0, 0));
        repay(john, null, sale, "CASH", "40");
        repay(john, null, sale, "KHQR", "10"); // creating more financial events stays possible
        long repayment = paymentOf(sale, ">");
        assertRejected(boss, sale, repayment, edit("40", "KHQR"));
        assertEquals(2, ((Number) em.createNativeQuery("select count(*) from payments where sale_id = ?1").setParameter(1, sale).getSingleResult()).intValue());
    }

    @Test
    void multiplePaymentsAndRefunds_stillCreatedNormally() throws Exception {
        long sale = newSale(john, "30");
        pay(john, null, sale, part("CASH", "10") + "," + part("KHQR", "20")).andExpect(status().isOk());
        assertEquals("PAID", saleColumn(sale, "status"));
        refund(john, null, sale, "KHQR", "5").andExpect(status().isOk());
        assertEquals("PARTIALLY_REFUNDED", saleColumn(sale, "status"));
        assertEquals(3, ((Number) em.createNativeQuery("select count(*) from payments where sale_id = ?1").setParameter(1, sale).getSingleResult()).intValue());
    }

    @Test
    void closedShift_stillProtected_andRejectionLeavesZXAndDailyIdentical() throws Exception {
        long sale = newSale(john, "100");
        pay(john, null, sale, part("CASH", "100")).andExpect(status().isOk());
        long pay = paymentOf(sale, ">");
        LocalDate today = BusinessTime.today();
        String xBefore = noClock(mockMvc.perform(get("/api/shifts/{id}/x-report", shiftA).with(boss)).andReturn().getResponse().getContentAsString());
        String dailyBefore = ledgersOnly(daily(today));
        assertRejected(boss, sale, pay, edit("50", "CASH"));
        assertEquals(xBefore, noClock(mockMvc.perform(get("/api/shifts/{id}/x-report", shiftA).with(boss)).andReturn().getResponse().getContentAsString()), "X unchanged");
        assertEquals(dailyBefore, ledgersOnly(daily(today)), "Daily unchanged");

        mockMvc.perform(post("/api/shifts/{id}/close", shiftA).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"closingCash\":200}")).andExpect(status().isOk());
        String zBefore = mockMvc.perform(get("/api/shifts/{id}/z-report", shiftA).with(boss)).andReturn().getResponse().getContentAsString();
        String dailyClosed = ledgersOnly(daily(today));
        assertRejected(boss, sale, pay, edit("50", "CASH"));
        assertEquals(zBefore, mockMvc.perform(get("/api/shifts/{id}/z-report", shiftA).with(boss)).andReturn().getResponse().getContentAsString(), "Z unchanged");
        assertEquals(dailyClosed, ledgersOnly(daily(today)), "Daily unchanged after Z");
        String msg = putPay(boss, pay, edit("50", "CASH")).andReturn().getResponse().getContentAsString();
        assertTrue(msg.contains("can no longer be edited or deleted"), msg); // the shift protection keeps its own message
    }

    @Test
    void authorisation_isUnchanged_cashierAndAnonymousStillRefused() throws Exception {
        long sale = paidSale(john, null, "10", part("CASH", "10"), at(D1, 10, 0, 0));
        long pay = paymentOf(sale, ">");
        String before = books(sale);
        putPay(john, pay, edit("5", "CASH")).andExpect(status().isForbidden());
        del(john, pay).andExpect(status().isForbidden());
        mockMvc.perform(put("/api/payments/{id}", pay).contentType(MediaType.APPLICATION_JSON).content(edit("5", "CASH")))
                .andExpect(status().is4xxClientError());
        assertEquals(before, books(sale));
    }
}
