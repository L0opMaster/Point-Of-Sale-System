package com.kaknnea.pos.controller;

import org.junit.jupiter.api.extension.ExtendWith;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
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
 * Phase 2E-1: the X Report - a read-only snapshot of one shift on one register.
 *
 * Money received follows Payment.shift (the receiving shift); sales activity follows Sale.shift; the drawer follows
 * the cash-event ledger. Every test below reconciles the report against what the endpoints that moved the money say.
 */
@SpringBootTest
@ExtendWith(SeededUsersStoreAccess.class)
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class XReportIntegrationTest {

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
            settings.setBusinessName("XReport Shop");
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
        regA = register(store, "XA-" + sfx);
        regB = register(store, "XB-" + sfx);
        category = new Category();
        category.setNameEn("XReport");
        category.setNameKm("XReport");
        category.setActive(true);
        category = categoryRepository.save(category);
        customer = new Customer();
        customer.setCustomerCode("XR-" + sfx);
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
        p.setSku("XR-" + sfx);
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

    // ── current shift ────────────────────────────────────────────────────

    @Test
    void theCurrentReportIsTheCallersRegistersShift() throws Exception {
        String x = xCurrent(john, null);
        assertEquals(shiftA, ((Number) JsonPath.read(x, "$.shift.shiftId")).longValue());
        assertEquals(regA, ((Number) JsonPath.read(x, "$.shift.registerId")).longValue());
        assertEquals("OPEN", JsonPath.read(x, "$.shift.status"));
        assertTrue((Boolean) JsonPath.read(x, "$.readOnly"));
        assertTrue((Boolean) JsonPath.read(x, "$.activeShift"));
        assertEquals(100.0, n(x, "$.cashDrawer.expectedCash"), 0.001);
        assertEquals(shiftB, ((Number) JsonPath.read(xCurrent(mary, null), "$.shift.shiftId")).longValue());
    }

    @Test
    void withNoActiveShiftThereIsNoCurrentReport() throws Exception {
        mockMvc.perform(post("/api/shifts/{id}/close", shiftA).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"closingCash\":100}")).andExpect(status().isOk());
        mockMvc.perform(get("/api/shifts/x-report/current").with(john)).andExpect(status().isBadRequest());
    }

    @Test
    void aBoundDeviceCannotReachAnotherRegistersShift() throws Exception {
        // a device bound to register A that names register B is refused outright
        mockMvc.perform(get("/api/shifts/x-report/current").with(john)
                        .requestAttr(DeviceContextFilter.BOUND_REGISTER_ATTRIBUTE, regA).header("X-Register-Id", regB))
                .andExpect(status().isBadRequest());
        // and a cashier who names another cashier's register gets no report at all
        mockMvc.perform(get("/api/shifts/x-report/current").with(mary).header("X-Register-Id", regA))
                .andExpect(status().isBadRequest());
        // the bound device's own register is what it gets
        String x = mockMvc.perform(get("/api/shifts/x-report/current").with(john)
                        .requestAttr(DeviceContextFilter.BOUND_REGISTER_ATTRIBUTE, regA))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        assertEquals(regA, ((Number) JsonPath.read(x, "$.shift.registerId")).longValue());
    }

    // ── payment ownership ────────────────────────────────────────────────

    @Test
    void aSaleCreatedInAAndPaidInBPutsTheMoneyInB() throws Exception {
        Product p = product("50", false);
        long sale = id(createSale(john, p, false));              // Sale.shift = A
        payOk(mary, regB, sale, "CASH", "50");                   // Payment.shift = B
        String a = xOk(shiftA);
        String b = xOk(shiftB);

        // A: the order is A's sales activity, but A received nothing
        assertEquals(1, n(a, "$.sales.salesCount"), 0);
        assertEquals(50.0, n(a, "$.sales.netSales"), 0.001);
        assertEquals(0.0, n(a, "$.payments.total"), 0.001);
        assertEquals(0.0, n(a, "$.payments.cash"), 0.001);
        assertEquals(100.0, n(a, "$.cashDrawer.expectedCash"), 0.001);
        // B: no sales activity of its own, but all the money
        assertEquals(0, n(b, "$.sales.salesCount"), 0);
        assertEquals(50.0, n(b, "$.payments.cash"), 0.001);
        assertEquals(150.0, n(b, "$.cashDrawer.expectedCash"), 0.001);
        assertDrawerIdentity(a);
        assertDrawerIdentity(b);
    }

    @Test
    void aPartialPaymentSplitAcrossTwoShiftsGivesEachShiftItsOwnPart() throws Exception {
        Product p = product("100", false);
        long sale = id(createSale(john, p, false));
        payOk(john, null, sale, "CASH", "40");
        payOk(mary, regB, sale, "KHQR", "60");
        String a = xOk(shiftA);
        String b = xOk(shiftB);
        assertEquals(40.0, n(a, "$.payments.cash"), 0.001);
        assertEquals(0.0, n(a, "$.payments.nonCash"), 0.001);
        assertEquals(60.0, n(b, "$.payments.nonCash"), 0.001);
        assertEquals(0.0, n(b, "$.payments.cash"), 0.001);
        assertEquals("KHQR", JsonPath.read(b, "$.payments.byMethod[0].method"));
        assertEquals(140.0, n(a, "$.cashDrawer.expectedCash"), 0.001);
        assertEquals(100.0, n(b, "$.cashDrawer.expectedCash"), 0.001); // non-cash: drawer untouched
    }

    @Test
    void cashChangeIsNotCountedAsMoneyReceived() throws Exception {
        Product p = product("30", false);
        long sale = id(createSale(john, p, false));
        payOk(john, null, sale, "CASH", "50"); // customer hands over 50, 20 change comes back
        String a = xOk(shiftA);
        assertEquals(30.0, n(a, "$.payments.cash"), 0.001);
        assertEquals(130.0, n(a, "$.cashDrawer.expectedCash"), 0.001);
    }

    @Test
    void aCartPaymentWithNoSaleStillAppearsInItsShift() throws Exception {
        Product p = product("5", false);
        for (String method : new String[] {"CARD", "CASH"}) {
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
        }
        String a = xOk(shiftA);
        assertEquals(0, n(a, "$.sales.salesCount"), 0); // no Sale involved
        assertEquals(5.0, n(a, "$.payments.cash"), 0.001);
        assertEquals(5.0, n(a, "$.payments.nonCash"), 0.001);
        assertEquals(10.0, n(a, "$.payments.total"), 0.001);
        assertEquals(105.0, n(a, "$.cashDrawer.expectedCash"), 0.001); // only the cash one
    }

    // ── refunds ──────────────────────────────────────────────────────────

    @Test
    void aCashRefundLowersExpectedCashOnceAndTheSaleStaysInSales() throws Exception {
        Product p = product("50", false);
        long sale = id(createSale(john, p, false));
        payOk(john, null, sale, "CASH", "50");
        refund(john, null, sale, "CASH", "20", true).andExpect(status().isOk()); // partial
        String a = xOk(shiftA);
        assertEquals(-20.0, n(a, "$.refunds.cashRefunds"), 0.001);
        assertEquals(-20.0, n(a, "$.refunds.totalRefunds"), 0.001);
        assertEquals(0.0, n(a, "$.refunds.nonCashRefunds"), 0.001);
        assertEquals(130.0, n(a, "$.cashDrawer.expectedCash"), 0.001); // 100 + 50 - 20, not -40
        assertEquals(50.0, n(a, "$.payments.cash"), 0.001);            // the original receipt is not rewritten
        assertEquals(1, n(a, "$.sales.salesCount"), 0);
        assertEquals(50.0, n(a, "$.sales.netSales"), 0.001);           // sale NOT erased from sales
        assertEquals(1, n(a, "$.sales.refundedSalesCount"), 0);
        assertDrawerIdentity(a);
    }

    @Test
    void aFullRefundIsRepresentedAndNotCountedTwice() throws Exception {
        Product p = product("50", false);
        long sale = id(createSale(john, p, false));
        payOk(john, null, sale, "CASH", "50");
        refund(john, null, sale, "CASH", "50", true).andExpect(status().isOk());
        String a = xOk(shiftA);
        assertEquals(-50.0, n(a, "$.refunds.cashRefunds"), 0.001);
        assertEquals(100.0, n(a, "$.cashDrawer.expectedCash"), 0.001);
        assertEquals(1, n(a, "$.sales.salesCount"), 0);
        assertEquals(1, n(a, "$.sales.refundedSalesCount"), 0);
        assertEquals(50.0, n(a, "$.sales.netSales"), 0.001);
        assertDrawerIdentity(a);
    }

    @Test
    void aNonCashRefundDoesNotTouchTheDrawer() throws Exception {
        Product p = product("10", false);
        long sale = id(createSale(john, p, false));
        payOk(john, null, sale, "KHQR", "10");
        refund(john, null, sale, "KHQR", "10", true).andExpect(status().isOk());
        String a = xOk(shiftA);
        assertEquals(-10.0, n(a, "$.refunds.nonCashRefunds"), 0.001);
        assertEquals(0.0, n(a, "$.refunds.cashRefunds"), 0.001);
        assertEquals(10.0, n(a, "$.payments.nonCash"), 0.001);
        assertEquals(100.0, n(a, "$.cashDrawer.expectedCash"), 0.001);
    }

    @Test
    void aCashRefundOfACardPaidSaleIsStillACashRefund() throws Exception {
        Product p = product("30", false);
        long sale = id(createSale(john, p, false));
        payOk(john, null, sale, "KHQR", "30");
        refund(john, null, sale, "CASH", "30", true).andExpect(status().isOk());
        String a = xOk(shiftA);
        assertEquals(-30.0, n(a, "$.refunds.cashRefunds"), 0.001);
        assertEquals(0.0, n(a, "$.refunds.nonCashRefunds"), 0.001);
        assertEquals(70.0, n(a, "$.cashDrawer.expectedCash"), 0.001);
        assertDrawerIdentity(a);
    }

    @Test
    void aRefundBelongsToTheShiftThatPaidItOut() throws Exception {
        Product p = product("50", false);
        long sale = id(createSale(john, p, false));
        payOk(john, null, sale, "CASH", "50");
        refund(mary, regB, sale, "CASH", "20", true).andExpect(status().isOk());
        assertEquals(-20.0, n(xOk(shiftB), "$.refunds.cashRefunds"), 0.001);
        assertEquals(0.0, n(xOk(shiftA), "$.refunds.cashRefunds"), 0.001);
    }

    // ── credit and repayments ────────────────────────────────────────────

    @Test
    void aCreditSaleIsSalesActivityNotMoneyReceived() throws Exception {
        Product p = product("40", false);
        long sale = id(createSale(john, p, true));
        mockMvc.perform(post("/api/pos/sales/{id}/credit", sale).with(john).contentType(MediaType.APPLICATION_JSON).content("{}"))
                .andExpect(status().isOk());
        String a = xOk(shiftA);
        assertEquals(1, n(a, "$.sales.salesCount"), 0);
        assertEquals(1, n(a, "$.sales.creditSalesCount"), 0);
        assertEquals(40.0, n(a, "$.sales.creditSales"), 0.001);
        assertEquals(0.0, n(a, "$.payments.total"), 0.001);
        assertEquals(100.0, n(a, "$.cashDrawer.expectedCash"), 0.001);
    }

    @Test
    void repaymentsAreReportedApartAndBelongToTheShiftThatReceivedThem() throws Exception {
        Product p = product("40", false);
        long sale = id(createSale(john, p, true));
        mockMvc.perform(post("/api/pos/sales/{id}/credit", sale).with(john).contentType(MediaType.APPLICATION_JSON).content("{}"))
                .andExpect(status().isOk());
        // cash repayment received by B, non-cash repayment received by A
        mockMvc.perform(post("/api/pos/sales/{id}/repayments", sale).with(mary).header("X-Register-Id", regB)
                .contentType(MediaType.APPLICATION_JSON).content("{\"method\":\"CASH\",\"amount\":25}")).andExpect(status().isOk());
        mockMvc.perform(post("/api/pos/sales/{id}/repayments", sale).with(john)
                .contentType(MediaType.APPLICATION_JSON).content("{\"method\":\"KHQR\",\"amount\":10}")).andExpect(status().isOk());
        String a = xOk(shiftA);
        String b = xOk(shiftB);

        assertEquals(10.0, n(a, "$.repayments.nonCashRepayments"), 0.001);
        assertEquals(0.0, n(a, "$.repayments.cashRepayments"), 0.001);
        assertEquals(100.0, n(a, "$.cashDrawer.expectedCash"), 0.001);   // non-cash repayment: drawer unchanged
        assertEquals(25.0, n(b, "$.repayments.cashRepayments"), 0.001);
        assertEquals(125.0, n(b, "$.cashDrawer.expectedCash"), 0.001);   // cash repayment: drawer up
        // never counted as ordinary sale payments as well
        assertEquals(0.0, n(a, "$.payments.total"), 0.001);
        assertEquals(0.0, n(b, "$.payments.total"), 0.001);
        assertDrawerIdentity(a);
        assertDrawerIdentity(b);
    }

    // ── cash events ──────────────────────────────────────────────────────

    @Test
    void cashInPaidInCashOutPaidOutAreSeparateAndSigned() throws Exception {
        cashEvent(john, shiftA, "CASH_IN", "10");
        cashEvent(john, shiftA, "PAID_IN", "5");
        cashEvent(john, shiftA, "CASH_OUT", "3");
        cashEvent(john, shiftA, "PAID_OUT", "2");
        String a = xOk(shiftA);
        assertEquals(10.0, n(a, "$.cashDrawer.cashIn"), 0.001);
        assertEquals(5.0, n(a, "$.cashDrawer.paidIn"), 0.001);
        assertEquals(-3.0, n(a, "$.cashDrawer.cashOut"), 0.001);
        assertEquals(-2.0, n(a, "$.cashDrawer.paidOut"), 0.001);
        assertEquals(110.0, n(a, "$.cashDrawer.expectedCash"), 0.001); // 100 + 10 + 5 - 3 - 2
        assertDrawerIdentity(a);
    }

    @Test
    void theReportUsesTheSameExpectedCashAsTheLedgerService() throws Exception {
        Product p = product("50", false);
        payOk(john, null, id(createSale(john, p, false)), "CASH", "50");
        cashEvent(john, shiftA, "CASH_OUT", "7");
        entityManager.flush();
        entityManager.clear();
        BigDecimal ledger = shiftCashService.expectedCash(shiftRepository.findById(shiftA).orElseThrow());
        assertEquals(ledger.doubleValue(), n(xOk(shiftA), "$.cashDrawer.expectedCash"), 0.001);
    }

    @Test
    void closeShiftNeverChangesExpectedCashAndAClosedShiftIsHistorical() throws Exception {
        Product p = product("50", false);
        payOk(john, null, id(createSale(john, p, false)), "CASH", "50");
        double before = n(xOk(shiftA), "$.cashDrawer.expectedCash");
        mockMvc.perform(post("/api/shifts/{id}/close", shiftA).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"closingCash\":150}")).andExpect(status().isOk());
        String x = xOk(shiftA);
        assertEquals(before, n(x, "$.cashDrawer.expectedCash"), 0.001);
        assertEquals(150.0, n(x, "$.cashDrawer.closingCash"), 0.001);
        assertEquals(0.0, n(x, "$.cashDrawer.variance"), 0.001);
        assertEquals("CLOSED", JsonPath.read(x, "$.shift.status"));
        assertFalse((Boolean) JsonPath.read(x, "$.activeShift"));
        assertDrawerIdentity(x);
    }

    @Test
    void aPendingShiftHasAReadOnlySnapshotAndStaysLocked() throws Exception {
        mockMvc.perform(post("/api/shifts/{id}/close", shiftA).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"closingCash\":400}")).andExpect(status().isOk()); // +300 -> pending
        String x = xCurrent(john, null);
        assertEquals("PENDING_APPROVAL", JsonPath.read(x, "$.shift.status"));
        assertTrue((Boolean) JsonPath.read(x, "$.activeShift"));
        SeededUsersStoreAccess.grantAll();
        mockMvc.perform(post("/api/shifts/open").with(mary).contentType(MediaType.APPLICATION_JSON)
                .content("{\"openingCash\":1,\"registerId\":%d}".formatted(regA))).andExpect(status().isBadRequest()); // still locked
        assertEquals("PENDING_APPROVAL", JsonPath.read(xOk(shiftA), "$.shift.status")); // reading did not reopen it
    }

    // ── sales values ─────────────────────────────────────────────────────

    @Test
    void salesUseTheValuesFrozenOnTheSaleAndGrossMinusDiscountPlusTaxIsNet() throws Exception {
        Product p = product("100", true);
        String saleJson = createSale(john, p, false);
        double subtotal = n(saleJson, "$.subtotal");
        double discount = n(saleJson, "$.discountAmount");
        double tax = n(saleJson, "$.taxAmount");
        double grand = n(saleJson, "$.grandTotal");
        payOk(john, null, id(saleJson), "CASH", String.valueOf(grand));

        String before = xOk(shiftA);
        assertEquals(subtotal, n(before, "$.sales.grossSales"), 0.001);
        assertEquals(discount, n(before, "$.sales.discounts"), 0.001);
        assertEquals(tax, n(before, "$.sales.tax"), 0.001);
        assertEquals(grand, n(before, "$.sales.netSales"), 0.001);
        assertEquals(n(before, "$.sales.grossSales") - n(before, "$.sales.discounts") + n(before, "$.sales.tax"),
                n(before, "$.sales.netSales"), 0.001);

        // later price and tax changes do not rewrite history
        p.setPrice(new BigDecimal("999"));
        p.setTaxRate(0);
        p.setTaxEnabled(false);
        productRepository.saveAndFlush(p);
        String after = xOk(shiftA);
        assertEquals(n(before, "$.sales.grossSales"), n(after, "$.sales.grossSales"), 0.0001);
        assertEquals(n(before, "$.sales.tax"), n(after, "$.sales.tax"), 0.0001);
        assertEquals(n(before, "$.sales.netSales"), n(after, "$.sales.netSales"), 0.0001);
    }

    // ── security ─────────────────────────────────────────────────────────

    @Test
    void knowingAShiftIdIsNotEnough() throws Exception {
        xShift(mary, shiftA).andExpect(status().isForbidden());                 // another cashier's shift
        xShift(john, shiftA).andExpect(status().isOk());                         // their own
        xShift(boss, shiftA).andExpect(status().isOk());                         // owner
        xShift(as("manager@kaknnea.local", "ROLE_MANAGER", "PERM_POS_SALE"), shiftA).andExpect(status().isOk());
        xShift(as("accountant@kaknnea.local", "ROLE_ACCOUNTANT", "PERM_REPORTS_VIEW"), shiftA).andExpect(status().isOk());
        xShift(as("accountant@kaknnea.local", "ROLE_CLERK", "PERM_SETTINGS_MANAGE"), shiftA).andExpect(status().isForbidden());
        mockMvc.perform(get("/api/shifts/{id}/x-report", 987654321L).with(boss)).andExpect(status().isBadRequest());
    }

    @Test
    void anExplicitShiftMustBeOnTheRegisterNamedWithIt() throws Exception {
        mockMvc.perform(get("/api/shifts/{id}/x-report", shiftA).with(boss).param("registerId", regA.toString()))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/shifts/{id}/x-report", shiftA).with(boss).param("registerId", regB.toString()))
                .andExpect(status().isBadRequest());
    }

    // ── read-only ────────────────────────────────────────────────────────

    @Test
    void requestingTheReportChangesNothingAndRepeatsTheSameSnapshot() throws Exception {
        Product p = product("50", false);
        payOk(john, null, id(createSale(john, p, false)), "CASH", "50");
        entityManager.flush();
        long events = cashEventRepository.count();
        long payments = paymentRepository.count();
        long sales = saleRepository.count();
        long shifts = shiftRepository.count();

        String first = xCurrent(john, null);
        String second = xCurrent(john, null);
        String byId = xOk(shiftA);
        entityManager.flush();

        assertEquals(events, cashEventRepository.count());
        assertEquals(payments, paymentRepository.count());
        assertEquals(sales, saleRepository.count());
        assertEquals(shifts, shiftRepository.count());
        String[] figures = {"$.sales.salesCount", "$.sales.grossSales", "$.sales.discounts", "$.sales.tax",
                "$.sales.netSales", "$.payments.cash", "$.payments.nonCash", "$.payments.total",
                "$.refunds.totalRefunds", "$.repayments.totalRepayments", "$.cashDrawer.openingCash",
                "$.cashDrawer.cashSales", "$.cashDrawer.cashRefunds", "$.cashDrawer.cashIn", "$.cashDrawer.cashOut",
                "$.cashDrawer.expectedCash"};
        for (String path : figures) {
            assertEquals(n(first, path), n(second, path), 0.0001, path);
            assertEquals(n(first, path), n(byId, path), 0.0001, path);
        }
    }
}
