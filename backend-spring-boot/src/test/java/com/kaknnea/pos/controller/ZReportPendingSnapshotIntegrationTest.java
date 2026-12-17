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
 * Phase 2F-2b.2: the Z Report of a shift that waited for manager approval is built from the figures frozen at the
 * cashier's count - activity in other shifts between the count and the approval cannot change it.
 */
@SpringBootTest
@ExtendWith(SeededUsersStoreAccess.class)
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class ZReportPendingSnapshotIntegrationTest {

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
            settings.setBusinessName("ZPending Shop");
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
        regA = register(store, "ZPA-" + sfx);
        regB = register(store, "ZPB-" + sfx);
        category = new Category();
        category.setNameEn("ZPending");
        category.setNameKm("ZPending");
        category.setActive(true);
        category = categoryRepository.save(category);
        customer = new Customer();
        customer.setCustomerCode("ZPR-" + sfx);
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
        p.setSku("ZPR-" + sfx);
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

    @Autowired private com.fasterxml.jackson.databind.ObjectMapper objectMapper;

    // -- helpers ------------------------------------------------------------------------------------------------

    private String pendingColumn(long shift) {
        entityManager.flush();
        entityManager.clear();
        Object v = entityManager.createNativeQuery("select pending_z_figures from shifts where id = " + shift).getSingleResult();
        return v == null ? null : v.toString();
    }

    private com.fasterxml.jackson.databind.JsonNode tree(String json) throws Exception {
        return objectMapper.readTree(json);
    }

    /** Shift A (John): a paid cash sale (50), a credit sale (40) and an unpaid sale (50, in progress). */
    private long[] aWithThreeSales() throws Exception {
        long paid = newSale(john, "50", false);
        payOn(john, null, paid, "CASH", "50").andExpect(status().isOk());
        long credit = newSale(john, "40", true);
        mockMvc.perform(post("/api/pos/sales/{id}/credit", credit).with(john).contentType(MediaType.APPLICATION_JSON).content("{}"))
                .andExpect(status().isOk());
        long unpaid = newSale(john, "50", false);
        return new long[] {paid, credit, unpaid};
    }

    /** The cashier counts 400 against an expected 150 (+250): over the threshold, so PENDING_APPROVAL. A cashier may close
     *  over an in-progress ticket only with a manager's credentials and a reason. */
    private void cashierCountsPending(String count) throws Exception {
        closeJson(john, shiftA, "{\"closingCash\":" + count + ",\"forceClose\":true," + MGR + ",\"overrideReason\":\"ticket left open\"}")
                .andExpect(status().isOk());
        assertEquals("PENDING_APPROVAL", shiftRepository.findById(shiftA).orElseThrow().getStatus());
    }

    /** Shift B (Mary, register B) settles things that belong to shift A. */
    private void shiftBActsOnA(long[] ids) throws Exception {
        payOn(mary, regB, ids[2], "CASH", "50").andExpect(status().isOk());                  // pays A's unpaid sale
        mockMvc.perform(post("/api/pos/sales/{id}/refund", ids[0]).with(mary).header("X-Register-Id", regB)
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"amount\":20,\"method\":\"CASH\",\"reason\":\"x\",\"approvalReason\":\"ok\",\"forceApproval\":true," + MGR + "}"))
                .andExpect(status().isOk());                                                       // refunds part of A's sale
        mockMvc.perform(post("/api/pos/sales/{id}/repayments", ids[1]).with(mary).header("X-Register-Id", regB)
                .contentType(MediaType.APPLICATION_JSON).content("{\"method\":\"CASH\",\"amount\":25}"))
                .andExpect(status().isOk());                                                       // repays part of A's credit
        mockMvc.perform(post("/api/shifts/{id}/cash-events", shiftB).with(mary).contentType(MediaType.APPLICATION_JSON)
                .content("{\"type\":\"CASH_IN\",\"amount\":10,\"reason\":\"float\"}")).andExpect(status().isOk());
    }

    private long liveSalesCountOfA() throws Exception {
        entityManager.flush();
        entityManager.clear();
        String x = mockMvc.perform(get("/api/shifts/{id}/x-report", shiftA).with(boss)).andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(x, "$.sales.salesCount")).longValue();
    }

    // -- the snapshot is taken at the count ---------------------------------------------------------------------------

    @Test
    void theCountFreezesTheFiguresInTheSameTransactionThatMakesTheShiftPending() throws Exception {
        aWithThreeSales();
        assertNull(pendingColumn(shiftA)); // an open shift has none
        cashierCountsPending("400");

        String pending = pendingColumn(shiftA);
        assertNotNull(pending, "pending without a snapshot must be impossible");
        var p = tree(pending);
        assertEquals("CASHIER_COUNT", p.get("figuresBasis").asText());
        assertNotNull(p.get("shift").get("countedAt"));
        assertEquals(400.0, p.get("shift").get("closingCash").asDouble(), 0.001);
        assertEquals(150.0, p.get("shift").get("expectedCash").asDouble(), 0.001);
        assertEquals(250.0, p.get("shift").get("variance").asDouble(), 0.001);
        // B: the sales as they stood at the count - the paid sale and the credit sale; the unpaid one is not a sale yet
        assertEquals(2, p.get("sales").get("salesCount").asInt());
        assertEquals(90.0, p.get("sales").get("netSales").asDouble(), 0.001);
        assertEquals(1, p.get("sales").get("creditSalesCount").asInt());
        // C: what was open at the count
        assertEquals(1, p.get("openItemsAtClose").get("inProgressTickets").asInt());
        assertEquals(40.0, p.get("openItemsAtClose").get("outstandingCredit").asDouble(), 0.001);
        assertEquals(50.0, p.get("payments").get("cash").asDouble(), 0.001);
        assertEquals(150.0, p.get("cashDrawer").get("expectedCash").asDouble(), 0.001);
        // no approval or finalization data yet
        assertTrue(p.get("approval") == null || p.get("approval").isNull());
        assertTrue(p.get("reportNumber") == null || p.get("reportNumber").isNull());
        assertEquals(0, zRows(shiftA)); // and no Z Report until the approval
    }

    @Test
    void approvalBuildsTheZReportFromTheFrozenFiguresWhateverShiftBDidInBetween() throws Exception {
        long[] ids = aWithThreeSales();
        cashierCountsPending("400");
        String pending = pendingColumn(shiftA);
        assertEquals(2, liveSalesCountOfA()); // live == the count, so far

        shiftBActsOnA(ids);
        // B really did change A's live data: the unpaid sale is now a paid sale of A, the other is partly refunded
        assertEquals(3, liveSalesCountOfA());

        approve(shiftA).andExpect(status().isOk());
        assertEquals(1, zRows(shiftA));
        String zr = zBody(shiftA);
        var z = tree(zr);
        var p = tree(pending);

        // the exact figures of the count - not of the approval
        for (String section : new String[] {"sales", "payments", "refunds", "repayments", "cashDrawer", "openItemsAtClose"}) {
            assertEquals(p.get(section), z.get(section), "section " + section + " must be the cashier's count");
        }
        for (String field : new String[] {"closingCash", "expectedCash", "variance", "openingCash", "openedAt", "countedAt",
                "storeName", "registerName", "registerCode", "openedBy", "closedBy"}) {
            assertEquals(p.get("shift").get(field), z.get("shift").get(field), "shift." + field);
        }
        assertEquals(p.get("currency"), z.get("currency"));
        assertEquals(p.get("cashReconciled"), z.get("cashReconciled"));
        assertEquals("CASHIER_COUNT", z.get("figuresBasis").asText());

        // spelled out: shift B's activity is nowhere in A's report
        assertEquals(2, n(zr, "$.sales.salesCount"), 0);
        assertEquals(90.0, n(zr, "$.sales.netSales"), 0.001);
        assertEquals(0, n(zr, "$.sales.refundedSalesCount"), 0);
        assertEquals(50.0, n(zr, "$.payments.cash"), 0.001);
        assertEquals(0.0, n(zr, "$.refunds.totalRefunds"), 0.001);
        assertEquals(0.0, n(zr, "$.repayments.cashRepayments"), 0.001);
        assertEquals(0.0, n(zr, "$.cashDrawer.cashIn"), 0.001);
        assertEquals(150.0, n(zr, "$.cashDrawer.expectedCash"), 0.001);
        assertEquals(1, n(zr, "$.openItemsAtClose.inProgressTickets"), 0);
        assertEquals(40.0, n(zr, "$.openItemsAtClose.outstandingCredit"), 0.001);
        assertEquals(400.0, n(zr, "$.shift.closingCash"), 0.001);
        assertEquals(250.0, n(zr, "$.shift.variance"), 0.001);

        // what IS added at approval
        assertEquals("CLOSED", JsonPath.read(zr, "$.shift.status"));
        assertNotNull(JsonPath.read(zr, "$.shift.closedAt"));
        assertEquals("APPROVED_AFTER_PENDING", JsonPath.read(zr, "$.approval.closePath"));
        assertNotNull(JsonPath.read(zr, "$.approval.approvedBy"));
        assertNotNull(JsonPath.read(zr, "$.approval.approvedAt"));
        assertEquals("counted twice", JsonPath.read(zr, "$.approval.approvalNote"));
        assertTrue(((String) JsonPath.read(zr, "$.reportNumber")).matches("Z-\\d{4}-\\d{6}"));
        assertNotNull(JsonPath.read(zr, "$.finalizedAt"));
        assertNull(pendingColumn(shiftA)); // consumed by the final report
        // and it is shift B's own report that carries B's activity
        closeJson(mary, shiftB, "{\"closingCash\":165}").andExpect(status().isOk());
        String zb = zBody(shiftB);
        assertEquals(50.0 + 25.0, n(zb, "$.payments.cash") + n(zb, "$.repayments.cashRepayments"), 0.001);
        assertEquals(-20.0, n(zb, "$.refunds.cashRefunds"), 0.001);
    }

    @Test
    void aSecondApprovalIsRefusedAndNoSecondReportExists() throws Exception {
        aWithThreeSales();
        cashierCountsPending("400");
        approve(shiftA).andExpect(status().isOk());
        approve(shiftA).andExpect(status().isBadRequest());
        assertEquals(1, zRows(shiftA));
    }

    // -- rejection ---------------------------------------------------------------------------------------------------

    @Test
    void rejectionDiscardsTheSnapshotAndTheNextCloseTakesAFreshOne() throws Exception {
        long[] ids = aWithThreeSales();
        cashierCountsPending("400");
        var first = tree(pendingColumn(shiftA));

        shiftBActsOnA(ids); // the unpaid sale is paid in B meanwhile
        mockMvc.perform(post("/api/shifts/{id}/reject-variance", shiftA).with(boss).contentType(MediaType.APPLICATION_JSON)
                .content("{" + MGR.replace("managerPassword", "password") + ",\"reason\":\"recount\"}")).andExpect(status().isOk());
        assertEquals("OPEN", shiftRepository.findById(shiftA).orElseThrow().getStatus());
        assertNull(pendingColumn(shiftA), "no stale snapshot on a reopened shift");
        assertEquals(0, zRows(shiftA));

        // A is a normal open shift again: it takes a sale and a cash event ...
        payOn(john, null, newSale(john, "30", false), "CASH", "30").andExpect(status().isOk());
        mockMvc.perform(post("/api/shifts/{id}/cash-events", shiftA).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"type\":\"CASH_IN\",\"amount\":5,\"reason\":\"x\"}")).andExpect(status().isOk());
        // ... and its second count is a NEW snapshot of the current state
        closeJson(john, shiftA, "{\"closingCash\":500}").andExpect(status().isOk());
        assertEquals("PENDING_APPROVAL", shiftRepository.findById(shiftA).orElseThrow().getStatus());
        var second = tree(pendingColumn(shiftA));
        assertTrue(second.get("shift").get("countedAt").asText().compareTo(first.get("shift").get("countedAt").asText()) > 0);
        assertEquals(500.0, second.get("shift").get("closingCash").asDouble(), 0.001);
        assertEquals(4, second.get("sales").get("salesCount").asInt()); // now includes the sale B paid and the new one
        assertEquals(5.0, second.get("cashDrawer").get("cashIn").asDouble(), 0.001);
        assertEquals(0, second.get("openItemsAtClose").get("inProgressTickets").asInt());
    }

    // -- compatibility -------------------------------------------------------------------------------------------------

    @Test
    void aDirectCloseStillBuildsItsReportAtTheCloseAndStoresNoPendingSnapshot() throws Exception {
        payOn(john, null, newSale(john, "50", false), "CASH", "50").andExpect(status().isOk());
        closeJson(john, shiftA, "{\"closingCash\":150}").andExpect(status().isOk());
        assertNull(pendingColumn(shiftA));
        String zr = zBody(shiftA);
        assertEquals("CLOSE", JsonPath.read(zr, "$.figuresBasis"));
        assertEquals("CASHIER_CLOSE", JsonPath.read(zr, "$.approval.closePath"));
        assertEquals(1, zRows(shiftA));
        assertEquals(50.0, n(zr, "$.payments.cash"), 0.001);
    }

    @Test
    void aShiftThatWasAlreadyPendingBeforeSnapshotsExistedFallsBackAndTheReportSaysSo() throws Exception {
        aWithThreeSales();
        cashierCountsPending("400");
        entityManager.flush();
        entityManager.createNativeQuery("update shifts set pending_z_figures = null where id = " + shiftA).executeUpdate();
        entityManager.clear(); // the test shares one persistence context with the requests: drop the cached shift
        approve(shiftA).andExpect(status().isOk());
        String zr = zBody(shiftA);
        assertEquals("APPROVAL_FALLBACK", JsonPath.read(zr, "$.figuresBasis")); // honest: only approval-time figures exist
        assertEquals(400.0, n(zr, "$.shift.closingCash"), 0.001);
    }

    @Test
    void theFrozenCopyIsNeverExposedByAnyShiftEndpoint() throws Exception {
        aWithThreeSales();
        String closed = closeJson(john, shiftA, "{\"closingCash\":400,\"forceClose\":true," + MGR + ",\"overrideReason\":\"x\"}")
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        assertFalse(closed.contains("ZFigures") || closed.contains("pending_z"), closed);
        for (String url : new String[] {"/api/shifts/pending-approval", "/api/shifts/history", "/api/shifts/active"}) {
            String body = mockMvc.perform(get(url).with(boss).header("X-Register-Id", regA)).andReturn().getResponse().getContentAsString();
            assertFalse(body.contains("ZFigures") || body.contains("pending_z") || body.contains("figuresBasis"), url);
        }
    }

    @Test
    void everyPendingShiftHasItsSnapshot() throws Exception {
        aWithThreeSales();
        cashierCountsPending("400");
        closeJson(mary, shiftB, "{\"closingCash\":500}").andExpect(status().isOk()); // B too: +400 -> pending
        entityManager.flush();
        assertEquals(0, jdbcCount("select count(*) from shifts where status = 'PENDING_APPROVAL' and pending_z_figures is null"));
        assertEquals(2, jdbcCount("select count(*) from shifts where status = 'PENDING_APPROVAL' and pending_z_figures is not null"));
    }
}
