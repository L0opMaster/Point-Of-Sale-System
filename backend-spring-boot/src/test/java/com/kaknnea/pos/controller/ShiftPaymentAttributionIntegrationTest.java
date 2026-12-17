package com.kaknnea.pos.controller;

import org.junit.jupiter.api.extension.ExtendWith;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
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
 * Phase 2F-2a: payments belong to the shift that received them, and once that shift is no longer OPEN its payments
 * are history: they can be neither edited nor deleted. (The lock-versus-close races are in
 * ShiftPaymentAttributionConcurrencyIntegrationTest.)
 */
@SpringBootTest
@ExtendWith(SeededUsersStoreAccess.class)
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class ShiftPaymentAttributionIntegrationTest {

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
            settings.setBusinessName("Attribution Shop");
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
        regA = register(store, "PG-" + sfx);
        regB = register(store, "PH-" + sfx);
        category = new Category();
        category.setNameEn("Attribution");
        category.setNameKm("Attribution");
        category.setActive(true);
        category = categoryRepository.save(category);
        customer = new Customer();
        customer.setCustomerCode("PR-" + sfx);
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
        p.setSku("PR-" + sfx);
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

    // -- editing / deleting a payment of a shift that is no longer open ---------------------------------

    @Test
    void anOpenShiftsCapturedPaymentCanNoLongerBeEditedOrDeleted() throws Exception {
        long pay = cartPayment("CARD");
        edit(pay, "4").andExpect(status().is5xxServerError()); // Phase 2G-4B: a financial payment is immutable
        remove(pay).andExpect(status().is5xxServerError());
        assertEquals(5.0, reload(pay).getAmount().doubleValue(), 0.001);
        assertEquals(com.kaknnea.pos.domain.Payment.PaymentStatus.COMPLETED, reload(pay).getStatus());
    }

    @Test
    void aClosedShiftsPaymentCannotBeEditedOrDeleted() throws Exception {
        long pay = cartPayment("CARD");
        closeA("100");
        edit(pay, "4").andExpect(status().is5xxServerError());
        remove(pay).andExpect(status().is5xxServerError());
        var p = reload(pay);
        assertEquals(5.0, p.getAmount().doubleValue(), 0.001);                       // untouched
        assertEquals(com.kaknnea.pos.domain.Payment.PaymentStatus.COMPLETED, p.getStatus());
        assertEquals("CLOSED", shiftRepository.findById(shiftA).orElseThrow().getStatus());
    }

    @Test
    void aPaymentOfAShiftWaitingForApprovalIsFrozenToo() throws Exception {
        long pay = cartPayment("CARD");
        closeA("400"); // +300 -> PENDING_APPROVAL: the count was taken, nothing may move under it
        assertEquals("PENDING_APPROVAL", shiftRepository.findById(shiftA).orElseThrow().getStatus());
        edit(pay, "4").andExpect(status().is5xxServerError());
        remove(pay).andExpect(status().is5xxServerError());
        assertEquals(5.0, reload(pay).getAmount().doubleValue(), 0.001);
    }

    @Test
    void theRefusalNamesTheShiftAndItsState() throws Exception {
        long pay = cartPayment("CARD");
        closeA("100");
        String message = edit(pay, "4").andReturn().getResponse().getContentAsString();
        assertTrue(message.contains("can no longer be edited or deleted") && message.contains("CLOSED"), message);
    }

    // -- partial and combined payments ---------------------------------------------------------------

    @Test
    void aSalePaidPartlyInTwoShiftsKeepsEachPartWithTheShiftThatReceivedIt() throws Exception {
        Product p = product("100", false);
        String sale = mockMvc.perform(post("/api/pos/sales").with(john).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"lines\":[{\"productId\":%d,\"quantity\":1}]}".formatted(p.getId())))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        long saleId = ((Number) JsonPath.read(sale, "$.id")).longValue();
        mockMvc.perform(post("/api/pos/sales/{id}/pay", saleId).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"payments\":[{\"method\":\"CASH\",\"amount\":40}]}")).andExpect(status().isOk());
        mockMvc.perform(post("/api/pos/sales/{id}/pay", saleId).with(mary).header("X-Register-Id", regB)
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"payments\":[{\"method\":\"KHQR\",\"amount\":60}]}")).andExpect(status().isOk());
        entityManager.flush();
        entityManager.clear();
        var rows = paymentRepository.findAll().stream().filter(x -> x.getSale() != null && x.getSale().getId().equals(saleId)).toList();
        assertEquals(2, rows.size());
        assertEquals(shiftA, rows.stream().filter(x -> "CASH".equals(x.getMethod())).findFirst().orElseThrow().getShift().getId());
        assertEquals(shiftB, rows.stream().filter(x -> "KHQR".equals(x.getMethod())).findFirst().orElseThrow().getShift().getId());
        assertEquals(1, eventCount(shiftA, "SALE_CASH"));
        assertEquals(0, eventCount(shiftB, "SALE_CASH")); // KHQR makes no drawer event
    }

    @Test
    void aCombinedCashAndKhqrPaymentBelongsToTheReceivingShiftWithOnlyTheCashInItsDrawer() throws Exception {
        Product p = product("100", false);
        String sale = mockMvc.perform(post("/api/pos/sales").with(john).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"lines\":[{\"productId\":%d,\"quantity\":1}]}".formatted(p.getId())))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        long saleId = ((Number) JsonPath.read(sale, "$.id")).longValue();
        mockMvc.perform(post("/api/pos/sales/{id}/pay", saleId).with(mary).header("X-Register-Id", regB)
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"payments\":[{\"method\":\"CASH\",\"amount\":40},{\"method\":\"KHQR\",\"amount\":60}]}"))
                .andExpect(status().isOk());
        entityManager.flush();
        entityManager.clear();
        var rows = paymentRepository.findAll().stream().filter(x -> x.getSale() != null && x.getSale().getId().equals(saleId)).toList();
        assertEquals(2, rows.size());
        assertTrue(rows.stream().allMatch(x -> x.getShift().getId().equals(shiftB))); // both received by B
        assertEquals(1, eventCount(shiftB, "SALE_CASH"));
        assertEquals(0, eventCount(shiftA, "SALE_CASH"));
    }

    private int eventCount(long shift, String type) throws Exception {
        entityManager.flush();
        entityManager.clear();
        String events = mockMvc.perform(get("/api/shifts/{id}/cash-events", shift).with(boss))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        java.util.List<String> types = JsonPath.read(events, "$[?(@.type=='" + type + "')].type");
        return types.size();
    }
}
