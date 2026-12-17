package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Customer;
import com.kaknnea.pos.domain.Payment;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.PaymentRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.StoreRepository;
import jakarta.persistence.EntityManager;
import java.math.BigDecimal;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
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
 * The cart payment API (POST /api/payments, then POST /api/payments/{id}/process) follows the same rule as
 * every other cashier payment: the shift that RECEIVES the money owns it, cash makes exactly one SALE_CASH.
 */
@SpringBootTest
@ExtendWith(SeededUsersStoreAccess.class)
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class CartPaymentShiftIntegrationTest {

    private static final String JOHN = "cashier@kaknnea.local";

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager entityManager;
    @Autowired private StoreRepository storeRepository;
    @Autowired private ShiftRepository shiftRepository;
    @Autowired private PaymentRepository paymentRepository;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private CustomerRepository customerRepository;
    @Autowired private BusinessSettingsRepository businessSettingsRepository;

    private RequestPostProcessor john;
    private RequestPostProcessor boss;
    private Store storeA;
    private Store storeB;
    private Long regA;
    private Long regB;
    private Product product;
    private Customer customer;
    private BusinessSettings settings;

    private static RequestPostProcessor as(String email, String... authorities) {
        return user(email).authorities(Arrays.stream(com.kaknnea.pos.testsupport.TestAuthorities.expand(authorities)).map(SimpleGrantedAuthority::new).toList());
    }

    @BeforeEach
    void setUp() throws Exception {
        john = as(JOHN, "ROLE_CASHIER", "PERM_POS_SALE");
        boss = as("owner@kaknnea.local", "ROLE_OWNER", "PERM_SHIFT_MANAGE", "PERM_POS_SALE", "PERM_SETTINGS_MANAGE");

        settings = businessSettingsRepository.findFirstByOrderByIdAsc().orElseGet(BusinessSettings::new);
        if (settings.getId() == null) {
            settings.setBusinessName("Cart Payment Shop");
            settings.setCurrency("USD");
            settings.setTaxRate(0);
        }
        settings.setRequireShiftForSales(true);
        businessSettingsRepository.saveAndFlush(settings);

        storeA = storeRepository.findAll().stream().findFirst().orElseGet(() -> {
            Store s = new Store();
            s.setName("Store A");
            return storeRepository.save(s);
        });
        Store b = new Store();
        b.setName("Store B " + UUID.randomUUID().toString().substring(0, 6));
        storeB = storeRepository.save(b);
        String suffix = UUID.randomUUID().toString().substring(0, 6);
        regA = createRegister(storeA.getId(), "CP-A-" + suffix);
        regB = createRegister(storeB.getId(), "CP-B-" + suffix);

        Category category = new Category();
        category.setNameEn("Cart Pay");
        category.setNameKm("Cart Pay");
        category.setActive(true);
        category = categoryRepository.save(category);
        product = new Product();
        product.setSku("CP-" + suffix);
        product.setBarcode("CPBC-" + suffix);
        product.setNameEn("Cart item");
        product.setNameKm("Cart item");
        product.setPrice(new BigDecimal("5.00"));
        product.setCost(new BigDecimal("2.00"));
        product.setActive(true);
        product.setTrackInventory(false);
        product.setCategory(category);
        product = productRepository.save(product);
        customer = new Customer();
        customer.setCustomerCode("CP-" + suffix);
        customer.setNameEn("Cart Customer");
        customer.setNameKm("Cart Customer");
        customer.setType("REGULAR");
        customer = customerRepository.save(customer);
    }

    private Long createRegister(Long storeId, String code) throws Exception {
        String body = mockMvc.perform(post("/api/registers").with(com.kaknnea.pos.testsupport.SystemAdminCaller.systemAdmin()).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"storeId\":%d,\"code\":\"%s\",\"name\":\"%s\"}".formatted(storeId, code, code)))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(body, "$.id")).longValue();
    }

    private Long openShift(Long registerId) throws Exception {
        String body = mockMvc.perform(post("/api/shifts/open").with(john).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"openingCash\":100,\"registerId\":%d}".formatted(registerId)))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(body, "$.id")).longValue();
    }

    /** A cart in {@code store} holding one item (5.00), and a PENDING payment for it by {@code method}. */
    private long pendingPayment(Store store, String method) throws Exception {
        String cart = mockMvc.perform(post("/api/carts").with(john).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"customerId\":%d,\"storeId\":%d}".formatted(customer.getId(), store.getId())))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        long cartId = ((Number) JsonPath.read(cart, "$.id")).longValue();
        mockMvc.perform(post("/api/carts/{id}/items", cartId).with(john).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"productId\":%d,\"quantity\":1}".formatted(product.getId())))
                .andExpect(status().isCreated());
        String payment = mockMvc.perform(post("/api/payments").with(john).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"cartId\":%d,\"paymentMethod\":\"%s\"}".formatted(cartId, method)))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(payment, "$.id")).longValue();
    }

    private ResultActions process(long paymentId, Long registerHeader) throws Exception {
        var req = post("/api/payments/{id}/process", paymentId).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"cardToken\":\"4532123456789010\"}");
        if (registerHeader != null) {
            req = req.header("X-Register-Id", registerHeader);
        }
        return mockMvc.perform(req);
    }

    private Payment reload(long paymentId) {
        entityManager.flush();
        entityManager.clear();
        return paymentRepository.findById(paymentId).orElseThrow();
    }

    private List<Map<String, Object>> events(Long shiftId) throws Exception {
        entityManager.flush();
        entityManager.clear();
        String body = mockMvc.perform(get("/api/shifts/{id}/cash-events", shiftId).with(boss))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return JsonPath.read(body, "$");
    }

    private long saleCashEvents(Long shiftId) throws Exception {
        return events(shiftId).stream().filter(e -> "SALE_CASH".equals(e.get("type"))).count();
    }

    // ── cash ─────────────────────────────────────────────────────────────

    @Test
    void aCashPaymentIsBookedToTheReceivingShiftWithExactlyOneSaleCashEvent() throws Exception {
        Long shift = openShift(regA);
        long payment = pendingPayment(storeA, "CASH");

        process(payment, null).andExpect(status().isOk());

        assertEquals(shift, reload(payment).getShift().getId());
        assertEquals(1, saleCashEvents(shift));
        var event = events(shift).stream().filter(e -> "SALE_CASH".equals(e.get("type"))).findFirst().orElseThrow();
        assertEquals(5.0, ((Number) event.get("amount")).doubleValue(), 0.001);
    }

    @Test
    void retryingAProcessedPaymentDoesNotCreateASecondPaymentOrCashEvent() throws Exception {
        Long shift = openShift(regA);
        long payment = pendingPayment(storeA, "CASH");
        long paymentsBefore = paymentRepository.count();

        process(payment, null).andExpect(status().isOk());
        process(payment, null).andExpect(status().is5xxServerError()); // already captured: refused

        assertEquals(1, saleCashEvents(shift));
        assertEquals(paymentsBefore, paymentRepository.count());
    }

    // ── non-cash: shift yes, drawer event no ─────────────────────────────

    @Test
    void cardQrAndBankPaymentsCarryTheShiftButMakeNoCashEvent() throws Exception {
        Long shift = openShift(regA);
        List<Long> ids = List.of(pendingPayment(storeA, "CREDIT_CARD"), pendingPayment(storeA, "KHQR"),
                pendingPayment(storeA, "BANK_TRANSFER"));
        for (long id : ids) {
            process(id, null).andExpect(status().isOk());
        }
        for (long id : ids) {
            assertEquals(shift, reload(id).getShift().getId());
        }
        assertEquals(0, saleCashEvents(shift));
    }

    // ── which shift may receive it ───────────────────────────────────────

    @Test
    void aShiftOfAnotherStoreIsNeverUsed() throws Exception {
        Long shiftA = openShift(regA); // John only has a Store A shift
        long payment = pendingPayment(storeB, "CASH"); // the cart belongs to Store B

        process(payment, null).andExpect(status().isBadRequest());
        process(payment, regA).andExpect(status().isBadRequest()); // naming Store A's register does not help

        assertEquals(Payment.PaymentStatus.PENDING, reload(payment).getStatus());
        assertNull(reload(payment).getShift());
        assertEquals(0, saleCashEvents(shiftA));
    }

    @Test
    void aPendingApprovalShiftCannotReceiveAPayment() throws Exception {
        Long shift = openShift(regA);
        long payment = pendingPayment(storeA, "CASH");
        mockMvc.perform(post("/api/shifts/{id}/close", shift).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"closingCash\":900}")).andExpect(status().isOk()); // far off -> PENDING_APPROVAL

        process(payment, null).andExpect(status().isBadRequest());
        process(payment, regA).andExpect(status().isBadRequest());

        assertEquals(Payment.PaymentStatus.PENDING, reload(payment).getStatus());
        assertEquals(0, saleCashEvents(shift));
    }

    @Test
    void aClosedShiftCannotReceiveAPayment() throws Exception {
        Long shift = openShift(regA);
        long payment = pendingPayment(storeA, "CASH");
        mockMvc.perform(post("/api/shifts/{id}/close", shift).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"closingCash\":100}")).andExpect(status().isOk()); // exact count -> CLOSED

        process(payment, null).andExpect(status().isBadRequest());
        process(payment, regA).andExpect(status().isBadRequest());

        assertEquals(Payment.PaymentStatus.PENDING, reload(payment).getStatus());
        assertEquals(0, saleCashEvents(shift));
    }

    @Test
    void withShiftsRequiredAPaymentWithNoShiftIsRejectedClearly() throws Exception {
        long payment = pendingPayment(storeA, "CASH");

        String message = process(payment, null).andExpect(status().isBadRequest())
                .andReturn().getResponse().getContentAsString();

        assertEquals(true, message.contains("Open a shift"), message);
        assertEquals(Payment.PaymentStatus.PENDING, reload(payment).getStatus());
    }

    // ── require_shift_for_sales OFF: legacy behaviour, stated plainly ────

    @Test
    void withShiftsNotRequiredAndNoShiftThePaymentIsTakenWithNoShiftAndNoDrawerEvent() throws Exception {
        settings.setRequireShiftForSales(false);
        businessSettingsRepository.saveAndFlush(settings);
        long payment = pendingPayment(storeA, "CASH");

        process(payment, null).andExpect(status().isOk());

        Payment saved = reload(payment);
        assertEquals(Payment.PaymentStatus.COMPLETED, saved.getStatus());
        assertNull(saved.getShift()); // no drawer exists, so nothing claims the cash was reconciled
    }

    @Test
    void withShiftsNotRequiredAnOpenShiftIsStillUsedAndRecorded() throws Exception {
        settings.setRequireShiftForSales(false);
        businessSettingsRepository.saveAndFlush(settings);
        Long shift = openShift(regA);
        long payment = pendingPayment(storeA, "CASH");

        process(payment, null).andExpect(status().isOk());

        assertEquals(shift, reload(payment).getShift().getId());
        assertEquals(1, saleCashEvents(shift));
    }
}
