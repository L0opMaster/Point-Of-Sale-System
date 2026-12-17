package com.kaknnea.pos.controller;

import org.junit.jupiter.api.extension.ExtendWith;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Customer;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CashEventRepository;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.PaymentRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.security.DeviceContextFilter;
import com.kaknnea.pos.service.ShiftCashService;
import jakarta.persistence.EntityManager;
import java.math.BigDecimal;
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
 * Phase 2F-2b: the immutable Z Report. One snapshot per shift, written in the transaction that makes the shift
 * CLOSED, read back exactly as stored. (Duplicate / concurrent finalization is in ZReportConcurrencyIntegrationTest.)
 */
@SpringBootTest
@ExtendWith(SeededUsersStoreAccess.class)
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class ZReportIntegrationTest {

    private static final String MGR = "\"managerEmail\":\"manager@kaknnea.local\",\"managerPassword\":\"Password123!\"";

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager entityManager;
    @Autowired private StoreRepository storeRepository;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private CustomerRepository customerRepository;
    @Autowired private BusinessSettingsRepository businessSettingsRepository;
    @Autowired private CashEventRepository cashEventRepository;
    @Autowired private PaymentRepository paymentRepository;
    @Autowired private SaleRepository saleRepository;
    @Autowired private ShiftRepository shiftRepository;
    @Autowired private ShiftCashService shiftCashService;

    private RequestPostProcessor john;   // cashier on register A
    private RequestPostProcessor mary;   // cashier on register B
    private RequestPostProcessor boss;   // owner
    private Long regA;
    private Long regB;
    private long shiftA;
    private long shiftB;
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
            settings.setBusinessName("ZReport Shop");
            settings.setCurrency("USD");
            settings.setTaxRate(0);
        }
        settings.setRequireShiftForSales(true);
        settings.setTaxEnabled(true);
        settings.setLoyaltyEnabled(false);
        businessSettingsRepository.saveAndFlush(settings);
        Store store = storeRepository.findAll().stream().findFirst().orElseGet(() -> {
            Store s = new Store();
            s.setName("Store A");
            return storeRepository.save(s);
        });
        String sfx = UUID.randomUUID().toString().substring(0, 6);
        regA = register(store, "ZA-" + sfx);
        regB = register(store, "ZB-" + sfx);
        category = new Category();
        category.setNameEn("ZReport");
        category.setNameKm("ZReport");
        category.setActive(true);
        category = categoryRepository.save(category);
        customer = new Customer();
        customer.setCustomerCode("ZR-" + sfx);
        customer.setNameEn("X Customer");
        customer.setNameKm("X Customer");
        customer.setType("REGULAR");
        customer = customerRepository.save(customer);
        shiftA = openShift(john, regA);
        shiftB = openShift(mary, regB);
    }

    // ── helpers ──────────────────────────────────────────────────────────

    private Long register(Store store, String code) throws Exception {
        String body = mockMvc.perform(post("/api/registers").with(com.kaknnea.pos.testsupport.SystemAdminCaller.systemAdmin()).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"storeId\":%d,\"code\":\"%s\",\"name\":\"%s\"}".formatted(store.getId(), code, code)))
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
        p.setSku("ZR-" + sfx);
        p.setBarcode("XRBC-" + sfx);
        p.setNameEn("Item " + sfx);
        p.setNameKm("Item");
        p.setPrice(new BigDecimal(price));
        p.setCost(new BigDecimal("1"));
        p.setTaxEnabled(taxed);
        p.setTaxRate(taxed ? 10 : 0);
        p.setActive(true);
        p.setSellable(true);
        p.setTrackInventory(false);
        p.setCategory(category);
        return productRepository.saveAndFlush(p);
    }

    /** A sale created by {@code who} (so Sale.shift = who's shift); returns the sale JSON. */
    private String createSale(RequestPostProcessor who, Product p, boolean withCustomer) throws Exception {
        String cust = withCustomer ? ",\"customerId\":" + customer.getId() : "";
        return mockMvc.perform(post("/api/pos/sales").with(who).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"lines\":[{\"productId\":%d,\"quantity\":1}]%s}".formatted(p.getId(), cust)))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
    }

    private long id(String json) {
        return ((Number) JsonPath.read(json, "$.id")).longValue();
    }

    private ResultActions pay(RequestPostProcessor who, Long regHeader, long sale, String method, String amount) throws Exception {
        var req = post("/api/pos/sales/{id}/pay", sale).with(who).contentType(MediaType.APPLICATION_JSON)
                .content("{\"payments\":[{\"method\":\"%s\",\"amount\":%s}]}".formatted(method, amount));
        return mockMvc.perform(regHeader == null ? req : req.header("X-Register-Id", regHeader));
    }

    private void payOk(RequestPostProcessor who, Long regHeader, long sale, String method, String amount) throws Exception {
        pay(who, regHeader, sale, method, amount).andExpect(status().isOk());
    }

    private ResultActions refund(RequestPostProcessor who, Long regHeader, long sale, String method, String amount, boolean approved)
            throws Exception {
        String approval = approved ? ",\"approvalReason\":\"approved\",\"forceApproval\":true," + MGR : "";
        var req = post("/api/pos/sales/{id}/refund", sale).with(who).contentType(MediaType.APPLICATION_JSON)
                .content("{\"amount\":%s,\"method\":\"%s\",\"reason\":\"test\"%s}".formatted(amount, method, approval));
        return mockMvc.perform(regHeader == null ? req : req.header("X-Register-Id", regHeader));
    }

    private void cashEvent(RequestPostProcessor who, long shift, String type, String amount) throws Exception {
        mockMvc.perform(post("/api/shifts/{id}/cash-events", shift).with(who).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"type\":\"%s\",\"amount\":%s,\"reason\":\"x\"}".formatted(type, amount)))
                .andExpect(status().isOk());
    }

    private String xCurrent(RequestPostProcessor who, Long regHeader) throws Exception {
        var req = get("/api/shifts/x-report/current").with(who);
        return mockMvc.perform(regHeader == null ? req : req.header("X-Register-Id", regHeader))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
    }

    private ResultActions xShift(RequestPostProcessor who, long shift) throws Exception {
        entityManager.flush();
        entityManager.clear();
        return mockMvc.perform(get("/api/shifts/{id}/x-report", shift).with(who));
    }

    private String xOk(long shift) throws Exception {
        return xShift(boss, shift).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
    }

    private static double n(String json, String path) {
        Object v = JsonPath.read(json, path);
        return ((Number) v).doubleValue();
    }

    /** opening + every signed drawer line must equal expected cash, exactly. */
    private static void assertDrawerIdentity(String x) {
        double sum = n(x, "$.cashDrawer.openingCash") + n(x, "$.cashDrawer.cashSales") + n(x, "$.cashDrawer.cashRepayments")
                + n(x, "$.cashDrawer.cashRefunds") + n(x, "$.cashDrawer.cashIn") + n(x, "$.cashDrawer.paidIn")
                + n(x, "$.cashDrawer.cashOut") + n(x, "$.cashDrawer.paidOut");
        assertEquals(n(x, "$.cashDrawer.expectedCash"), sum, 0.001, "drawer lines must add up to expected cash");
    }

    /** A cart worth 5.00 paid by {@code method} on register A by John. Returns the payment id. */
    private long cartPayment(String method) throws Exception {
        Product p = product("5", false);
        String cart = mockMvc.perform(post("/api/carts").with(john).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"customerId\":%d,\"storeId\":%d}".formatted(customer.getId(),
                                storeRepository.findAll().get(0).getId())))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        long cartId = ((Number) JsonPath.read(cart, "$.id")).longValue();
        mockMvc.perform(post("/api/carts/{id}/items", cartId).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"productId\":%d,\"quantity\":1}".formatted(p.getId()))).andExpect(status().isCreated());
        String payment = mockMvc.perform(post("/api/payments").with(john).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"cartId\":%d,\"paymentMethod\":\"%s\"}".formatted(cartId, method)))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        long paymentId = ((Number) JsonPath.read(payment, "$.id")).longValue();
        mockMvc.perform(post("/api/payments/{id}/process", paymentId).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"cardToken\":\"4532123456789010\"}")).andExpect(status().isOk());
        return paymentId;
    }

    private ResultActions edit(long paymentId, String amount) throws Exception {
        return mockMvc.perform(put("/api/payments/{id}", paymentId).with(boss).contentType(MediaType.APPLICATION_JSON)
                .content("{\"amount\":%s,\"paymentMethod\":\"CARD\",\"reason\":\"fix\"}".formatted(amount)));
    }

    private ResultActions remove(long paymentId) throws Exception {
        return mockMvc.perform(delete("/api/payments/{id}", paymentId).with(boss).param("reason", "oops"));
    }

    private com.kaknnea.pos.domain.Payment reload(long paymentId) {
        entityManager.flush();
        entityManager.clear();
        return paymentRepository.findById(paymentId).orElseThrow();
    }

    private void closeA(String count) throws Exception {
        mockMvc.perform(post("/api/shifts/{id}/close", shiftA).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"closingCash\":" + count + "}")).andExpect(status().isOk());
    }

    @Autowired private com.kaknnea.pos.repository.RegisterRepository registerRepository;
    @Autowired private com.kaknnea.pos.repository.UserRepository userRepository;
    @Autowired private com.kaknnea.pos.repository.ShiftZReportRepository zReportRepository;

    // -- helpers ------------------------------------------------------------------------------------------

    private ResultActions z(RequestPostProcessor who, long shift) throws Exception {
        entityManager.flush();
        entityManager.clear();
        return mockMvc.perform(get("/api/shifts/{id}/z-report", shift).with(who));
    }

    private String zBody(long shift) throws Exception {
        return z(boss, shift).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
    }

    private long zRows(long shift) {
        entityManager.flush();
        return jdbcCount("select count(*) from shift_z_reports where shift_id = " + shift);
    }

    private long jdbcCount(String sql) {
        return ((Number) entityManager.createNativeQuery(sql).getSingleResult()).longValue();
    }

    private long newSale(RequestPostProcessor who, String price, boolean customerAttached) throws Exception {
        Product p = product(price, false);
        String cust = customerAttached ? ",\"customerId\":" + customer.getId() : "";
        String sale = mockMvc.perform(post("/api/pos/sales").with(who).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"lines\":[{\"productId\":%d,\"quantity\":1}]%s}".formatted(p.getId(), cust)))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(sale, "$.id")).longValue();
    }

    private ResultActions payOn(RequestPostProcessor who, Long regHeader, long sale, String method, String amount) throws Exception {
        var req = post("/api/pos/sales/{id}/pay", sale).with(who).contentType(MediaType.APPLICATION_JSON)
                .content("{\"payments\":[{\"method\":\"%s\",\"amount\":%s}]}".formatted(method, amount));
        return mockMvc.perform(regHeader == null ? req : req.header("X-Register-Id", regHeader));
    }

    private ResultActions closeJson(RequestPostProcessor who, long shift, String json) throws Exception {
        return mockMvc.perform(post("/api/shifts/{id}/close", shift).with(who)
                .contentType(MediaType.APPLICATION_JSON).content(json));
    }

    private ResultActions managerClose(long shift, String count, String reason) throws Exception {
        return closeJson(boss, shift, "{\"closingCash\":" + count + ",\"forceClose\":true," + MGR
                + ",\"overrideReason\":\"" + reason + "\"}");
    }

    private ResultActions approve(long shift) throws Exception {
        return mockMvc.perform(post("/api/shifts/{id}/approve-variance", shift).with(boss)
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"managerEmail\":\"manager@kaknnea.local\",\"password\":\"Password123!\",\"note\":\"counted twice\"}"));
    }

    // -- when a Z Report is created -----------------------------------------------------------------------

    @Test
    void aCashiersCloseWithinToleranceCreatesTheZReportInTheSameTransaction() throws Exception {
        long sale = newSale(john, "50", false);
        payOn(john, null, sale, "CASH", "50").andExpect(status().isOk());
        assertEquals(0, zRows(shiftA)); // an open shift has none
        closeJson(john, shiftA, "{\"closingCash\":150}").andExpect(status().isOk());
        assertEquals(1, zRows(shiftA));

        String zr = zBody(shiftA);
        assertTrue(((String) JsonPath.read(zr, "$.reportNumber")).matches("Z-\\d{4}-\\d{6}"), zr);
        assertEquals(1, ((Number) JsonPath.read(zr, "$.schemaVersion")).intValue());
        assertEquals("CLOSED", JsonPath.read(zr, "$.shift.status"));
        assertEquals(shiftA, ((Number) JsonPath.read(zr, "$.shift.shiftId")).longValue());
        assertEquals(regA, ((Number) JsonPath.read(zr, "$.shift.registerId")).longValue());
        assertNotNull(JsonPath.read(zr, "$.shift.storeName"));
        assertNotNull(JsonPath.read(zr, "$.shift.registerCode"));
        assertNotNull(JsonPath.read(zr, "$.shift.openedBy"));
        assertNotNull(JsonPath.read(zr, "$.shift.closedBy"));
        assertNotNull(JsonPath.read(zr, "$.shift.closedAt"));
        assertNotNull(JsonPath.read(zr, "$.finalizedAt"));
        assertEquals(100.0, n(zr, "$.shift.openingCash"), 0.001);
        assertEquals(150.0, n(zr, "$.shift.closingCash"), 0.001);
        assertEquals(150.0, n(zr, "$.shift.expectedCash"), 0.001);
        assertEquals(0.0, n(zr, "$.shift.variance"), 0.001);
        assertEquals("CASHIER_CLOSE", JsonPath.read(zr, "$.approval.closePath"));
        assertFalse((Boolean) JsonPath.read(zr, "$.approval.varianceOverThreshold"));
        assertNull(JsonPath.read(zr, "$.forceClose"));
        assertEquals(50.0, n(zr, "$.payments.cash"), 0.001);
        assertEquals(1, n(zr, "$.sales.salesCount"), 0);
        assertEquals(50.0, n(zr, "$.sales.netSales"), 0.001);
        assertEquals(150.0, n(zr, "$.cashDrawer.expectedCash"), 0.001);
        assertTrue((Boolean) JsonPath.read(zr, "$.cashReconciled"));
        assertTrue((Boolean) JsonPath.read(zr, "$.readOnly"));
    }

    @Test
    void aPendingCountCreatesNothingAndApprovalCreatesTheZReport() throws Exception {
        closeJson(john, shiftA, "{\"closingCash\":400}").andExpect(status().isOk()); // +300 -> PENDING_APPROVAL
        assertEquals("PENDING_APPROVAL", shiftRepository.findById(shiftA).orElseThrow().getStatus());
        assertEquals(0, zRows(shiftA));
        z(boss, shiftA).andExpect(status().isBadRequest()); // not generated on demand

        approve(shiftA).andExpect(status().isOk());
        assertEquals(1, zRows(shiftA));
        String zr = zBody(shiftA);
        assertEquals("APPROVED_AFTER_PENDING", JsonPath.read(zr, "$.approval.closePath"));
        assertTrue((Boolean) JsonPath.read(zr, "$.approval.varianceOverThreshold"));
        assertNotNull(JsonPath.read(zr, "$.approval.approvedBy"));
        assertNotNull(JsonPath.read(zr, "$.approval.approvedAt"));
        assertEquals("counted twice", JsonPath.read(zr, "$.approval.approvalNote"));
        assertEquals(400.0, n(zr, "$.shift.closingCash"), 0.001); // the cashier's count, as counted
        assertEquals(300.0, n(zr, "$.shift.variance"), 0.001);
        assertEquals("CLOSED", JsonPath.read(zr, "$.shift.status"));
        assertNotNull(JsonPath.read(zr, "$.finalizedAt"));
    }

    @Test
    void aRejectedCountReopensTheShiftAndCreatesNoZReport() throws Exception {
        closeJson(john, shiftA, "{\"closingCash\":400}").andExpect(status().isOk());
        mockMvc.perform(post("/api/shifts/{id}/reject-variance", shiftA).with(boss).contentType(MediaType.APPLICATION_JSON)
                .content("{\"managerEmail\":\"manager@kaknnea.local\",\"password\":\"Password123!\",\"reason\":\"recount\"}"))
                .andExpect(status().isOk());
        assertEquals("OPEN", shiftRepository.findById(shiftA).orElseThrow().getStatus());
        assertEquals(0, zRows(shiftA));
    }

    @Test
    void aManagerForceCloseCreatesTheZReportWithWhoAndWhy() throws Exception {
        managerClose(shiftA, "104", "Cashier went home").andExpect(status().isOk());
        String zr = zBody(shiftA);
        assertEquals("FORCE_CLOSE", JsonPath.read(zr, "$.approval.closePath"));
        assertNotNull(JsonPath.read(zr, "$.forceClose.forceClosedBy"));
        assertNotNull(JsonPath.read(zr, "$.forceClose.authorisedBy"));
        assertEquals("Cashier went home", JsonPath.read(zr, "$.forceClose.reason"));
        assertEquals(4.0, n(zr, "$.shift.variance"), 0.001);
    }

    @Test
    void aManagerClosingTheirOwnShiftOverTheThresholdIsRecordedAsSuch() throws Exception {
        SeededUsersStoreAccess.grantAll();
        String mine = mockMvc.perform(post("/api/shifts/open").with(boss).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"openingCash\":100,\"registerId\":%d}".formatted(createRegisterFor())))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        long id = ((Number) JsonPath.read(mine, "$.id")).longValue();
        closeJson(boss, id, "{\"closingCash\":300}").andExpect(status().isOk());
        String zr = zBody(id);
        assertEquals("MANAGER_CLOSE", JsonPath.read(zr, "$.approval.closePath"));
        assertTrue((Boolean) JsonPath.read(zr, "$.approval.varianceOverThreshold"));
        assertNull(JsonPath.read(zr, "$.forceClose"));
    }

    private long createRegisterFor() throws Exception {
        String body = mockMvc.perform(post("/api/registers").with(com.kaknnea.pos.testsupport.SystemAdminCaller.systemAdmin()).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"storeId\":%d,\"code\":\"ZO-%s\",\"name\":\"own\"}".formatted(
                                storeRepository.findAll().get(0).getId(), java.util.UUID.randomUUID().toString().substring(0, 6))))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(body, "$.id")).longValue();
    }

    @Test
    void everyReportGetsItsOwnNumberInSequence() throws Exception {
        closeJson(john, shiftA, "{\"closingCash\":100}").andExpect(status().isOk());
        closeJson(mary, shiftB, "{\"closingCash\":100}").andExpect(status().isOk());
        String first = JsonPath.read(zBody(shiftA), "$.reportNumber");
        String second = JsonPath.read(zBody(shiftB), "$.reportNumber");
        assertFalse(first.equals(second));
        assertEquals(Long.parseLong(first.substring(first.lastIndexOf('-') + 1)) + 1,
                Long.parseLong(second.substring(second.lastIndexOf('-') + 1))); // gapless: B follows A
        assertEquals(first, JsonPath.read(zBody(shiftA), "$.reportNumber")); // reading never renumbers
    }

    @Test
    void allSectionsAreFrozenIncludingRepaymentsRefundsAndOpenItems() throws Exception {
        long cash = newSale(john, "50", false);
        payOn(john, null, cash, "CASH", "50").andExpect(status().isOk());
        long qr = newSale(john, "30", false);
        payOn(john, null, qr, "KHQR", "30").andExpect(status().isOk());
        long credit = newSale(john, "40", true);
        mockMvc.perform(post("/api/pos/sales/{id}/credit", credit).with(john).contentType(MediaType.APPLICATION_JSON).content("{}"))
                .andExpect(status().isOk());
        mockMvc.perform(post("/api/pos/sales/{id}/repayments", credit).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"method\":\"CASH\",\"amount\":25}")).andExpect(status().isOk());
        mockMvc.perform(post("/api/pos/sales/{id}/refund", cash).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"amount\":10,\"method\":\"CASH\",\"reason\":\"x\",\"approvalReason\":\"ok\",\"forceApproval\":true,"
                        + MGR + "}")).andExpect(status().isOk());
        // 100 + 50 + 25 - 10 = 165
        closeJson(john, shiftA, "{\"closingCash\":165}").andExpect(status().isOk());
        String zr = zBody(shiftA);
        assertEquals(165.0, n(zr, "$.cashDrawer.expectedCash"), 0.001);
        assertEquals(50.0, n(zr, "$.cashDrawer.cashSales"), 0.001);
        assertEquals(25.0, n(zr, "$.cashDrawer.cashRepayments"), 0.001);
        assertEquals(-10.0, n(zr, "$.cashDrawer.cashRefunds"), 0.001);
        assertEquals(30.0, n(zr, "$.payments.nonCash"), 0.001);
        assertEquals(25.0, n(zr, "$.repayments.cashRepayments"), 0.001);
        assertEquals(-10.0, n(zr, "$.refunds.cashRefunds"), 0.001);
        assertEquals(3, n(zr, "$.sales.salesCount"), 0);
        assertEquals(1, n(zr, "$.sales.creditSalesCount"), 0);
        assertEquals(15.0, n(zr, "$.openItemsAtClose.outstandingCredit"), 0.001); // 40 - 25 owed at close
    }

    // -- the report never changes afterwards ----------------------------------------------------------------

    @Test
    void laterActivityInAnotherShiftNeverChangesTheFinalizedReport() throws Exception {
        long sale = newSale(john, "50", false);                       // created in A, left unpaid
        managerClose(shiftA, "100", "end of day").andExpect(status().isOk()); // an unpaid ticket needs a manager's override
        String before = zBody(shiftA);
        assertEquals(0, n(before, "$.sales.salesCount"), 0);          // the unpaid sale was not A's money or A's paid sales
        assertEquals(0.0, n(before, "$.payments.total"), 0.001);

        // shift B on the SAME register takes the payment, a cash-in and a refund
        SeededUsersStoreAccess.grantAll();
        long b2 = ((Number) JsonPath.read(mockMvc.perform(post("/api/shifts/open").with(mary).contentType(MediaType.APPLICATION_JSON)
                .content("{\"openingCash\":100,\"registerId\":%d}".formatted(regA))).andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString(), "$.id")).longValue();
        payOn(mary, regA, sale, "CASH", "50").andExpect(status().isOk());
        mockMvc.perform(post("/api/shifts/{id}/cash-events", b2).with(mary).contentType(MediaType.APPLICATION_JSON)
                .content("{\"type\":\"CASH_IN\",\"amount\":10,\"reason\":\"float\"}")).andExpect(status().isOk());
        mockMvc.perform(post("/api/pos/sales/{id}/refund", sale).with(mary).header("X-Register-Id", regA)
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"amount\":20,\"method\":\"CASH\",\"reason\":\"x\",\"approvalReason\":\"ok\",\"forceApproval\":true," + MGR + "}"))
                .andExpect(status().isOk());

        assertEquals(before, zBody(shiftA)); // identical to the byte: every figure, name and timestamp

        // ... and B's own figures are the receiving-shift activity, in B's own Z Report once it closes
        closeJson(mary, b2, "{\"closingCash\":140}").andExpect(status().isOk());
        String zb = zBody(b2);
        assertEquals(50.0, n(zb, "$.payments.cash"), 0.001);
        assertEquals(-20.0, n(zb, "$.refunds.cashRefunds"), 0.001);
        assertEquals(10.0, n(zb, "$.cashDrawer.cashIn"), 0.001);
        assertEquals(140.0, n(zb, "$.cashDrawer.expectedCash"), 0.001); // 100 + 50 + 10 - 20
        assertEquals(before, zBody(shiftA));
    }

    @Test
    void aClosedShiftsPaymentCannotBeEditedOrDeletedAndItsZReportStaysTheSame() throws Exception {
        long pay = cartPayment("CARD");
        closeJson(john, shiftA, "{\"closingCash\":100}").andExpect(status().isOk());
        String before = zBody(shiftA);
        edit(pay, "4").andExpect(status().is5xxServerError());
        remove(pay).andExpect(status().is5xxServerError());
        assertEquals(before, zBody(shiftA));
        assertEquals(5.0, n(before, "$.payments.nonCash"), 0.001);
    }

    @Test
    void editingAPaymentOfAnotherOpenShiftCannotTouchAFinalizedReport() throws Exception {
        long pay = cartPayment("CARD");
        closeJson(john, shiftA, "{\"closingCash\":100}").andExpect(status().isOk());
        String before = zBody(shiftA);
        // an unrelated payment on shift B (open): edit it, delete it - A's report does not move
        long other = cartPaymentBy(mary, regB, "CARD");
        edit(other, "3").andExpect(status().is5xxServerError()); // immutable since Phase 2G-4B, open shift or not
        remove(other).andExpect(status().is5xxServerError());
        assertEquals(before, zBody(shiftA));
        assertEquals(5.0, reload(pay).getAmount().doubleValue(), 0.001);
    }

    private long cartPaymentBy(RequestPostProcessor who, Long reg, String method) throws Exception {
        Product p = product("5", false);
        String cart = mockMvc.perform(post("/api/carts").with(who).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"customerId\":%d,\"storeId\":%d}".formatted(customer.getId(), storeRepository.findAll().get(0).getId())))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        long cartId = ((Number) JsonPath.read(cart, "$.id")).longValue();
        mockMvc.perform(post("/api/carts/{id}/items", cartId).with(who).contentType(MediaType.APPLICATION_JSON)
                .content("{\"productId\":%d,\"quantity\":1}".formatted(p.getId()))).andExpect(status().isCreated());
        String payment = mockMvc.perform(post("/api/payments").with(who).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"cartId\":%d,\"paymentMethod\":\"%s\"}".formatted(cartId, method)))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        long paymentId = ((Number) JsonPath.read(payment, "$.id")).longValue();
        mockMvc.perform(post("/api/payments/{id}/process", paymentId).with(who).header("X-Register-Id", reg)
                .contentType(MediaType.APPLICATION_JSON).content("{\"cardToken\":\"4532123456789010\"}")).andExpect(status().isOk());
        return paymentId;
    }

    @Test
    void renamingTheStoreRegisterOrEmployeeDoesNotChangeAFinalizedReport() throws Exception {
        closeJson(john, shiftA, "{\"closingCash\":100}").andExpect(status().isOk());
        String before = zBody(shiftA);
        String storeName = JsonPath.read(before, "$.shift.storeName");
        String registerName = JsonPath.read(before, "$.shift.registerName");
        String cashierName = JsonPath.read(before, "$.shift.openedBy");

        var register = registerRepository.findById(regA).orElseThrow();
        register.setName("Renamed register");
        register.setCode("RENAMED");
        var store = storeRepository.findById(((Number) JsonPath.read(before, "$.shift.storeId")).longValue()).orElseThrow();
        store.setName("Renamed store");
        var cashier = userRepository.findByEmail("cashier@kaknnea.local").orElseThrow();
        cashier.setFullName("Renamed Cashier");
        entityManager.flush();
        // the live data really did change ...
        assertEquals("Renamed register", registerRepository.findById(regA).orElseThrow().getName());
        assertEquals("Renamed store", storeRepository.findById(store.getId()).orElseThrow().getName());
        // ... and the finalized report did not
        String after = zBody(shiftA);
        assertEquals(before, after);
        assertEquals(storeName, JsonPath.read(after, "$.shift.storeName"));
        assertEquals(registerName, JsonPath.read(after, "$.shift.registerName"));
        assertEquals(cashierName, JsonPath.read(after, "$.shift.openedBy"));
    }

    @Test
    void changingTheCurrencySettingDoesNotChangeAFinalizedReport() throws Exception {
        var settings = businessSettingsRepository.findFirstByOrderByIdAsc().orElseThrow();
        settings.setCurrency("USD");
        businessSettingsRepository.saveAndFlush(settings);
        closeJson(john, shiftA, "{\"closingCash\":100}").andExpect(status().isOk());
        String before = zBody(shiftA);
        assertEquals("USD", JsonPath.read(before, "$.currency"));
        settings.setCurrency("KHR");
        businessSettingsRepository.saveAndFlush(settings);
        String after = zBody(shiftA);
        assertEquals(before, after);
        assertEquals("USD", JsonPath.read(after, "$.currency")); // as finalized, not as configured now
    }

    @Test
    void readingAReportRepeatedlyReturnsTheSameBytesAndCreatesNothing() throws Exception {
        closeJson(john, shiftA, "{\"closingCash\":100}").andExpect(status().isOk());
        long rows = jdbcCount("select count(*) from shift_z_reports");
        String first = zBody(shiftA);
        for (int i = 0; i < 3; i++) {
            assertEquals(first, zBody(shiftA));
        }
        assertEquals(rows, jdbcCount("select count(*) from shift_z_reports"));
    }

    /**
     * Phase 2G-4B closed the former known gap: editing a CASH payment while its shift is OPEN used to change the
     * Payment row without a ledger event. A captured payment can no longer be edited at all, so the row, the ledger
     * and the Z Report cannot disagree.
     */
    @Test
    void aCashPaymentCannotBeEditedWhileOpen_soTheRowAndTheLedgerStayTogether() throws Exception {
        long pay = cartPayment("CASH"); // 5.00 received into the drawer: SALE_CASH 5
        mockMvc.perform(put("/api/payments/{id}", pay).with(boss).contentType(MediaType.APPLICATION_JSON)
                .content("{\"amount\":4,\"paymentMethod\":\"CASH\",\"reason\":\"typo\"}")).andExpect(status().is5xxServerError());
        assertEquals(5.0, reload(pay).getAmount().doubleValue(), 0.001);
        closeJson(john, shiftA, "{\"closingCash\":105}").andExpect(status().isOk());
        String zr = zBody(shiftA);
        assertEquals(5.0, n(zr, "$.cashDrawer.cashSales"), 0.001);
        assertEquals(5.0, n(zr, "$.payments.cash"), 0.001);
        assertEquals(105.0, n(zr, "$.cashDrawer.expectedCash"), 0.001);
        assertTrue((Boolean) JsonPath.read(zr, "$.cashReconciled"));
    }

    // -- the API ----------------------------------------------------------------------------------------------

    @Test
    void thereIsNoWayToUpdateOrDeleteAZReport() throws Exception {
        closeJson(john, shiftA, "{\"closingCash\":100}").andExpect(status().isOk());
        String before = zBody(shiftA);
        for (var req : new org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder[] {
                put("/api/shifts/{id}/z-report", shiftA), delete("/api/shifts/{id}/z-report", shiftA),
                post("/api/shifts/{id}/z-report", shiftA)}) {
            // not accepted (the project's global handler reports an unsupported method as an error status)
            int code = mockMvc.perform(req.with(boss).contentType(MediaType.APPLICATION_JSON).content("{}"))
                    .andReturn().getResponse().getStatus();
            assertTrue(code >= 400, "a Z Report must have no update/delete/create endpoint, got " + code);
        }
        assertEquals(before, zBody(shiftA));
    }

    @Test
    void aShiftWithoutAFinalizedReportGetsABusinessErrorAndNoReportIsGenerated() throws Exception {
        long rows = jdbcCount("select count(*) from shift_z_reports");
        z(boss, shiftA).andExpect(status().isBadRequest()); // still open
        z(boss, 987654321L).andExpect(status().isBadRequest()); // unknown shift
        assertEquals(rows, jdbcCount("select count(*) from shift_z_reports"));
    }

    @Test
    void whoMayReadAFinalizedReport() throws Exception {
        closeJson(john, shiftA, "{\"closingCash\":100}").andExpect(status().isOk());
        z(john, shiftA).andExpect(status().isOk());                                  // the shift's own cashier
        z(boss, shiftA).andExpect(status().isOk());                                  // owner
        z(as("manager@kaknnea.local", "ROLE_MANAGER", "PERM_POS_SALE"), shiftA).andExpect(status().isOk());
        z(as("accountant@kaknnea.local", "ROLE_ACCOUNTANT", "PERM_REPORTS_VIEW"), shiftA).andExpect(status().isOk());
        z(mary, shiftA).andExpect(status().isForbidden());                           // another cashier
        z(as("accountant@kaknnea.local", "ROLE_CLERK", "PERM_SETTINGS_MANAGE"), shiftA).andExpect(status().isForbidden());
    }

    // -- Phase 2F-3.1: which Z Reports can I pick? (GET /api/shifts/z-report/history) ------------------------------

    private ResultActions zList(RequestPostProcessor who) throws Exception {
        entityManager.flush();
        entityManager.clear();
        return mockMvc.perform(get("/api/shifts/z-report/history").with(who));
    }

    private java.util.List<Number> zListIds(RequestPostProcessor who) throws Exception {
        String body = zList(who).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return JsonPath.read(body, "$[*].shiftId");
    }

    private boolean listed(java.util.List<Number> ids, long shift) {
        return ids.stream().anyMatch(i -> i.longValue() == shift);
    }

    @Test
    void aCashierListsTheirOwnFinalizedShiftsAndOpensThem_withoutShiftManage() throws Exception {
        closeJson(john, shiftA, "{\"closingCash\":100}").andExpect(status().isOk());
        closeJson(mary, shiftB, "{\"closingCash\":100}").andExpect(status().isOk());

        var johns = zListIds(john);
        assertTrue(listed(johns, shiftA));
        assertFalse(listed(johns, shiftB)); // another cashier's finalized shift is not enumerable
        var marys = zListIds(mary);
        assertTrue(listed(marys, shiftB));
        assertFalse(listed(marys, shiftA));

        // the listed entry opens through the unchanged read endpoint
        z(john, shiftA).andExpect(status().isOk());
        // and the other cashier's report stays closed to them
        z(john, shiftB).andExpect(status().isForbidden());
        z(mary, shiftA).andExpect(status().isForbidden());
    }

    @Test
    void theListCarriesTheReportNumberAndEnoughToPickAShift() throws Exception {
        closeJson(john, shiftA, "{\"closingCash\":100}").andExpect(status().isOk());
        String zr = zBody(shiftA);
        String body = zList(john).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        assertEquals(1, ((java.util.List<?>) JsonPath.read(body, "$[*]")).size());
        assertEquals((String) JsonPath.read(zr, "$.reportNumber"), (String) JsonPath.read(body, "$[0].reportNumber"));
        assertEquals(shiftA, ((Number) JsonPath.read(body, "$[0].shiftId")).longValue());
        assertFalse(((String) JsonPath.read(body, "$[0].openedBy")).isEmpty());
        assertNotNull(JsonPath.read(body, "$[0].finalizedAt"));
        assertNotNull(JsonPath.read(body, "$[0].registerCode"));
        assertEquals(100.0, ((Number) JsonPath.read(body, "$[0].closingCash")).doubleValue(), 0.001);
    }

    @Test
    void anOpenOrPendingShiftIsNeverListedAsAFinalizedReport() throws Exception {
        // shiftB stays OPEN; shiftA is counted over the threshold -> PENDING_APPROVAL
        closeJson(john, shiftA, "{\"closingCash\":400}").andExpect(status().isOk());
        assertEquals("PENDING_APPROVAL", shiftRepository.findById(shiftA).orElseThrow().getStatus());

        for (RequestPostProcessor who : new RequestPostProcessor[] {john, mary, boss}) {
            var ids = zListIds(who);
            assertFalse(listed(ids, shiftA));
            assertFalse(listed(ids, shiftB));
        }

        approve(shiftA).andExpect(status().isOk());
        assertTrue(listed(zListIds(john), shiftA)); // listed once it is finalized
        assertTrue(listed(zListIds(boss), shiftA));
    }

    @Test
    void theListIsExactlyTheStoredReports_nothingIsGenerated() throws Exception {
        long rowsBefore = jdbcCount("select count(*) from shift_z_reports");
        closeJson(john, shiftA, "{\"closingCash\":100}").andExpect(status().isOk());
        assertEquals(rowsBefore + 1, jdbcCount("select count(*) from shift_z_reports"));
        String body = zList(boss).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        assertEquals((int) (rowsBefore + 1), ((java.util.List<?>) JsonPath.read(body, "$[*]")).size());
        assertEquals(rowsBefore + 1, jdbcCount("select count(*) from shift_z_reports")); // listing created nothing
    }

    @Test
    void managersOwnersAndReportViewersKeepTheirReach_everyoneElseIsRefused() throws Exception {
        closeJson(john, shiftA, "{\"closingCash\":100}").andExpect(status().isOk());
        closeJson(mary, shiftB, "{\"closingCash\":100}").andExpect(status().isOk());

        for (RequestPostProcessor who : new RequestPostProcessor[] {
                boss,
                as("manager@kaknnea.local", "ROLE_MANAGER", "PERM_POS_SALE"),
                as("manager@kaknnea.local", "ROLE_SUPERVISOR", "PERM_SHIFT_MANAGE"),
                as("accountant@kaknnea.local", "ROLE_ACCOUNTANT", "PERM_REPORTS_VIEW")}) {
            var ids = zListIds(who);
            assertTrue(listed(ids, shiftA));
            assertTrue(listed(ids, shiftB));
            z(who, shiftA).andExpect(status().isOk()); // everything listed opens
            z(who, shiftB).andExpect(status().isOk());
        }
        // no relevant permission at all: refused, no enumeration
        zList(as("accountant@kaknnea.local", "ROLE_CLERK", "PERM_SETTINGS_MANAGE")).andExpect(status().isForbidden());
        mockMvc.perform(get("/api/shifts/z-report/history")).andExpect(status().is4xxClientError()); // anonymous
    }

    @Test
    void shiftManagementsOwnListKeepsItsStricterPermission() throws Exception {
        mockMvc.perform(get("/api/shifts/history").with(john)).andExpect(status().isForbidden());
        mockMvc.perform(get("/api/shifts/history").with(mary)).andExpect(status().isForbidden());
        mockMvc.perform(get("/api/shifts/history").with(boss)).andExpect(status().isOk());
        mockMvc.perform(get("/api/shifts").with(john)).andExpect(status().isForbidden());
    }
}
