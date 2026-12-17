package com.kaknnea.pos.controller;

import org.junit.jupiter.api.extension.ExtendWith;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Customer;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.PaymentRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UserRepository;
import jakarta.persistence.EntityManager;
import java.math.BigDecimal;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.http.MediaType;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * Phase 1 of the shift extension: registers, one active shift per register, the receiving shift owning the
 * payment, cash repayments in the drawer ledger, the PENDING_APPROVAL lock and ONE expected-cash figure.
 * Two "cashiers" (John and Mary) are two real users; permissions are mocked per request.
 */
@SpringBootTest
@ExtendWith(SeededUsersStoreAccess.class)
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class RegisterShiftIntegrationTest {

    private static final String JOHN_EMAIL = "cashier@kaknnea.local";
    private static final String MARY_EMAIL = "manager@kaknnea.local";

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager entityManager;
    @Autowired private UserRepository userRepository;
    @Autowired private StoreRepository storeRepository;
    @Autowired private RegisterRepository registerRepository;
    @Autowired private ShiftRepository shiftRepository;
    @Autowired private SaleRepository saleRepository;
    @Autowired private PaymentRepository paymentRepository;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private CustomerRepository customerRepository;
    @Autowired private BusinessSettingsRepository businessSettingsRepository;

    private RequestPostProcessor john;
    private RequestPostProcessor mary;
    private RequestPostProcessor boss;
    private Store storeA;
    private Store storeB;
    private Long regA1;
    private Long regA2;
    private Long regB1;
    private Category category;

    private static RequestPostProcessor as(String email, String... authorities) {
        return user(email).authorities(Arrays.stream(com.kaknnea.pos.testsupport.TestAuthorities.expand(authorities)).map(SimpleGrantedAuthority::new).toList());
    }

    @BeforeEach
    void setUp() throws Exception {
        john = as(JOHN_EMAIL, "ROLE_CASHIER", "PERM_POS_SALE");
        mary = as(MARY_EMAIL, "ROLE_CASHIER", "PERM_POS_SALE");
        boss = as("owner@kaknnea.local", "ROLE_OWNER", "PERM_SHIFT_MANAGE", "PERM_POS_SALE", "PERM_SETTINGS_MANAGE",
                "PERM_REPORTS_VIEW", "PERM_POS_REFUND", "PERM_CUSTOMER_MANAGE");

        BusinessSettings settings = businessSettingsRepository.findFirstByOrderByIdAsc().orElseGet(BusinessSettings::new);
        if (settings.getId() == null) {
            settings.setBusinessName("Register Test Shop");
            settings.setCurrency("USD");
            settings.setTaxRate(0);
        }
        settings.setRequireShiftForSales(true);
        settings.setTaxEnabled(true);
        settings.setLoyaltyEnabled(false);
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
        regA1 = createRegister(storeA.getId(), "POS-1-" + suffix);
        regA2 = createRegister(storeA.getId(), "POS-2-" + suffix);
        regB1 = createRegister(storeB.getId(), "POS-1-" + suffix);

        category = new Category();
        category.setNameEn("Register Test");
        category.setNameKm("Register Test");
        category.setActive(true);
        category = categoryRepository.save(category);
    }

    // ── helpers ──────────────────────────────────────────────────────────

    private Long createRegister(Long storeId, String code) throws Exception {
        String body = mockMvc.perform(post("/api/registers").with(com.kaknnea.pos.testsupport.SystemAdminCaller.systemAdmin()).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"storeId\":%d,\"code\":\"%s\",\"name\":\"%s\"}".formatted(storeId, code, code)))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(body, "$.id")).longValue();
    }

    private Long openShift(RequestPostProcessor who, Long registerId, String openingCash) throws Exception {
        String body = mockMvc.perform(post("/api/shifts/open").with(who).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"openingCash\":%s,\"registerId\":%d}".formatted(openingCash, registerId)))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(body, "$.id")).longValue();
    }

    private void expectOpenRejected(RequestPostProcessor who, Long registerId) throws Exception {
        mockMvc.perform(post("/api/shifts/open").with(who).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"openingCash\":1,\"registerId\":%d}".formatted(registerId)))
                .andExpect(status().is4xxClientError());
    }

    private String closeShift(RequestPostProcessor who, Long shiftId, String closingCash) throws Exception {
        return mockMvc.perform(post("/api/shifts/{id}/close", shiftId).with(who).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"closingCash\":" + closingCash + "}"))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
    }

    private Product product(String price) {
        String suffix = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("RS-" + suffix);
        p.setBarcode("RSBC-" + suffix);
        p.setNameEn("Item " + suffix);
        p.setNameKm("Item");
        p.setPrice(new BigDecimal(price));
        p.setCost(new BigDecimal("1"));
        p.setTaxEnabled(false);
        p.setTaxRate(0);
        p.setActive(true);
        p.setSellable(true);
        p.setTrackInventory(false);
        p.setCategory(category);
        return productRepository.saveAndFlush(p);
    }

    private Customer customer() {
        Customer c = new Customer();
        c.setCustomerCode("RS-" + UUID.randomUUID().toString().substring(0, 8));
        c.setNameEn("Register Customer");
        c.setNameKm("Register Customer");
        c.setDisplayName("Register Customer");
        return customerRepository.saveAndFlush(c);
    }

    private long createSale(RequestPostProcessor who, Product product, Customer customer) throws Exception {
        String customerPart = customer == null ? "" : ", \"customerId\": " + customer.getId();
        String body = mockMvc.perform(post("/api/pos/sales").with(who).contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"lines\": [ { \"productId\": %d, \"quantity\": 1 } ]%s }".formatted(product.getId(), customerPart)))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(body, "$.id")).longValue();
    }

    private org.springframework.test.web.servlet.ResultActions pay(RequestPostProcessor who, Long registerHeader,
            long saleId, String method, String amount) throws Exception {
        var req = post("/api/pos/sales/{id}/pay", saleId).with(who).contentType(MediaType.APPLICATION_JSON)
                .content("{\"payments\":[{\"method\":\"%s\",\"amount\":%s}]}".formatted(method, amount));
        if (registerHeader != null) {
            req = req.header("X-Register-Id", registerHeader);
        }
        return mockMvc.perform(req);
    }

    private List<Map<String, Object>> events(Long shiftId) throws Exception {
        entityManager.flush();
        entityManager.clear();
        String body = mockMvc.perform(get("/api/shifts/{id}/cash-events", shiftId).with(boss))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return JsonPath.read(body, "$");
    }

    private double sum(Long shiftId, String type) throws Exception {
        return events(shiftId).stream().filter(e -> type.equals(e.get("type")))
                .mapToDouble(e -> ((Number) e.get("amount")).doubleValue()).sum();
    }

    private long count(Long shiftId, String type) throws Exception {
        return events(shiftId).stream().filter(e -> type.equals(e.get("type"))).count();
    }

    private Long paymentShiftOf(long saleId) {
        entityManager.flush();
        entityManager.clear();
        return paymentRepository.findAll().stream()
                .filter(p -> p.getSale() != null && p.getSale().getId().equals(saleId))
                .map(p -> p.getShift() == null ? null : p.getShift().getId())
                .findFirst().orElse(null);
    }

    // ── Register ─────────────────────────────────────────────────────────

    @Test
    void registerCodeIsUniqueWithinAStoreButNotAcrossStores() throws Exception {
        String code = "DUP-" + UUID.randomUUID().toString().substring(0, 6);
        createRegister(storeA.getId(), code);
        createRegister(storeB.getId(), code); // same code, other store: fine
        mockMvc.perform(post("/api/registers").with(com.kaknnea.pos.testsupport.SystemAdminCaller.systemAdmin()).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"storeId\":%d,\"code\":\"%s\",\"name\":\"again\"}".formatted(storeA.getId(), code.toLowerCase())))
                .andExpect(status().is4xxClientError());
        assertEquals(1, registerRepository.findByStoreIdOrderByCodeAsc(storeA.getId()).stream()
                .filter(r -> r.getCode().equalsIgnoreCase(code)).count());
    }

    @Test
    void aCashierCannotCreateRegisters() throws Exception {
        mockMvc.perform(post("/api/registers").with(john).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"storeId\":%d,\"code\":\"X\",\"name\":\"x\"}".formatted(storeA.getId())))
                .andExpect(status().isForbidden());
    }

    @Test
    void anInactiveRegisterCannotOpenAShift() throws Exception {
        mockMvc.perform(put("/api/registers/{id}", regA1).with(com.kaknnea.pos.testsupport.SystemAdminCaller.systemAdmin()).contentType(MediaType.APPLICATION_JSON)
                .content("{\"active\":false}")).andExpect(status().isOk());
        expectOpenRejected(john, regA1);
    }

    @Test
    void aRegisterOfAnotherStoreCannotBeUsedForTheNamedStore() throws Exception {
        mockMvc.perform(post("/api/shifts/open").with(john).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"openingCash\":1,\"storeId\":%d,\"registerId\":%d}".formatted(storeA.getId(), regB1)))
                .andExpect(status().is4xxClientError());
    }

    @Test
    void theShiftRecordsItsRegisterAndStore() throws Exception {
        Long id = openShift(john, regB1, "10");
        entityManager.flush();
        entityManager.clear();
        mockMvc.perform(get("/api/shifts/current").with(john).header("X-Register-Id", regB1))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.id").value(id.intValue()))
                .andExpect(jsonPath("$.registerId").value(regB1.intValue()))
                .andExpect(jsonPath("$.storeId").value(storeB.getId().intValue()));
    }

    // ── One active shift per register ────────────────────────────────────

    @Test
    void aRegisterHasAtMostOneActiveShiftAndClosingFreesIt() throws Exception {
        Long first = openShift(john, regA1, "100");
        expectOpenRejected(mary, regA1);   // another cashier, same register
        expectOpenRejected(john, regA1);   // same cashier, same register
        closeShift(john, first, "100");    // exact count: CLOSED
        Long second = openShift(mary, regA1, "50");
        assertTrue(second > first);
    }

    @Test
    void aPendingApprovalShiftStillHoldsTheRegister() throws Exception {
        Long shift = openShift(john, regA1, "100");
        String body = closeShift(john, shift, "900"); // far off: cashier close needs approval
        assertEquals("PENDING_APPROVAL", JsonPath.read(body, "$.status"));
        expectOpenRejected(mary, regA1);
        expectOpenRejected(john, regA1);
        // the other register is untouched
        openShift(mary, regA2, "10");
    }

    @Test
    void theDatabaseItselfRefusesASecondActiveShiftOnARegister() {
        User u = userRepository.findByEmail(JOHN_EMAIL).orElseThrow();
        Register r = registerRepository.findById(regA1).orElseThrow();
        shiftRepository.saveAndFlush(rawShift(u, r, "OPEN"));
        assertThrows(DataIntegrityViolationException.class,
                () -> shiftRepository.saveAndFlush(rawShift(u, r, "PENDING_APPROVAL")));
    }

    private Shift rawShift(User u, Register r, String status) {
        Shift s = new Shift();
        s.setOpenedBy(u);
        s.setStore(r.getStore());
        s.setRegister(r);
        s.setOpeningCash(BigDecimal.ZERO);
        s.setStatus(status);
        return s;
    }

    @Test
    void closedShiftsOnTheSameRegisterDoNotConflictInTheDatabase() {
        User u = userRepository.findByEmail(JOHN_EMAIL).orElseThrow();
        Register r = registerRepository.findById(regA1).orElseThrow();
        shiftRepository.saveAndFlush(rawShift(u, r, "CLOSED"));
        shiftRepository.saveAndFlush(rawShift(u, r, "CLOSED"));
        shiftRepository.saveAndFlush(rawShift(u, r, "OPEN"));
        assertFalse(shiftRepository.findByRegisterIdAndStatusIn(regA1, List.of("OPEN")).isEmpty());
    }

    @Test
    void theSameCashierCanRunOneShiftOnEachRegisterAndInAnotherStore() throws Exception {
        Long onA1 = openShift(john, regA1, "100");
        Long onA2 = openShift(john, regA2, "200");
        Long onB1 = openShift(john, regB1, "300");
        assertEquals(3, List.of(onA1, onA2, onB1).stream().distinct().count());
    }

    // ── Which shift a transaction uses ───────────────────────────────────

    @Test
    void withTwoOpenShiftsTheRegisterHeaderPicksTheDrawerAndNoHeaderIsRefusedForPayments() throws Exception {
        Long onA1 = openShift(john, regA1, "100");
        Long onA2 = openShift(john, regA2, "100");
        Product p = product("1000");
        long sale = createSale(john, p, null);

        pay(john, null, sale, "CASH", "1000").andExpect(status().is4xxClientError()); // ambiguous, nothing posted
        assertEquals(0, count(onA1, "SALE_CASH") + count(onA2, "SALE_CASH"));

        pay(john, regA2, sale, "CASH", "1000").andExpect(status().isOk());
        assertEquals(onA2, paymentShiftOf(sale));
        assertEquals(1000.0, sum(onA2, "SALE_CASH"), 0.001);
        assertEquals(0, count(onA1, "SALE_CASH"));
    }

    @Test
    void aShiftOfAnotherStoreIsNeverUsedForATicketOfThisStore() throws Exception {
        Long shiftA = openShift(john, regA1, "100");
        Product p = product("1000");
        long sale = createSale(john, p, null);   // ticket made on Store A's shift
        holdTicket(sale);
        closeShift(john, shiftA, "100");
        Long shiftB = openShift(john, regB1, "100"); // John now only has a Store B shift

        pay(john, null, sale, "CASH", "1000").andExpect(status().is4xxClientError());
        assertEquals(0, count(shiftB, "SALE_CASH"));
    }

    @Test
    void aPaymentBelongsToTheShiftThatReceivedItNotTheShiftThatCreatedTheTicket() throws Exception {
        Long johnShift = openShift(john, regA1, "100");
        Long maryShift = openShift(mary, regA2, "100");
        Product p = product("1000");
        long sale = createSale(john, p, null);
        assertEquals(johnShift, saleShiftOf(sale)); // ticket created on John's shift

        pay(mary, regA2, sale, "CASH", "1000").andExpect(status().isOk());

        assertEquals(maryShift, paymentShiftOf(sale));
        assertEquals(1000.0, sum(maryShift, "SALE_CASH"), 0.001);
        assertEquals(0, count(johnShift, "SALE_CASH"));
        assertEquals(johnShift, saleShiftOf(sale)); // history of where the ticket was made is preserved
    }

    /** A parked (HOLD) ticket does not block closing a shift; a DRAFT/IN_PROGRESS one does. */
    private void holdTicket(long saleId) {
        Sale s = saleRepository.findById(saleId).orElseThrow();
        s.setStatus("HOLD");
        saleRepository.saveAndFlush(s);
    }

    private Long saleShiftOf(long saleId) {
        entityManager.flush();
        entityManager.clear();
        Sale s = saleRepository.findById(saleId).orElseThrow();
        return s.getShift() == null ? null : s.getShift().getId();
    }

    @Test
    void aQrOrAWaiterOrderWithNoShiftIsPaidIntoThePosCashiersShift() throws Exception {
        Long maryShift = openShift(mary, regA1, "100");
        Product p = product("1000");
        for (String source : List.of("CUSTOMER", "WAITER")) {
            long sale = createSale(mary, p, null);
            Sale s = saleRepository.findById(sale).orElseThrow();
            s.setShift(null);
            s.setOrderSource(source);
            saleRepository.saveAndFlush(s);

            pay(mary, null, sale, "CASH", "1000").andExpect(status().isOk());

            assertEquals(maryShift, paymentShiftOf(sale), source);
        }
        assertEquals(2000.0, sum(maryShift, "SALE_CASH"), 0.001);
    }

    @Test
    void nonCashPaymentsBelongToTheShiftButMakeNoDrawerEvent() throws Exception {
        Long shift = openShift(john, regA1, "100");
        long sale = createSale(john, product("1000"), null);
        pay(john, null, sale, "KHQR", "1000").andExpect(status().isOk());
        assertEquals(shift, paymentShiftOf(sale));
        assertEquals(0, count(shift, "SALE_CASH"));
    }

    // ── PENDING_APPROVAL locks the register ──────────────────────────────

    @Test
    void aPendingShiftTakesNoPaymentsNoCashEventsAndNoNewShift() throws Exception {
        Long shift = openShift(john, regA1, "100");
        Product p = product("1000");
        long sale = createSale(john, p, null);
        holdTicket(sale);
        closeShift(john, shift, "900"); // -> PENDING_APPROVAL

        pay(john, null, sale, "CASH", "1000").andExpect(status().is4xxClientError());
        pay(john, regA1, sale, "CASH", "1000").andExpect(status().is4xxClientError());
        mockMvc.perform(post("/api/shifts/{id}/cash-events", shift).with(john).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"type\":\"CASH_IN\",\"amount\":5,\"reason\":\"x\"}"))
                .andExpect(status().is4xxClientError());
        expectOpenRejected(john, regA1);
        assertEquals(0, count(shift, "SALE_CASH"));
        assertEquals(0, count(shift, "CASH_IN"));
    }

    // ── Cash repayment ───────────────────────────────────────────────────

    @Test
    void everyCashRepaymentPathPostsAPositiveCashEventOnTheReceivingShift() throws Exception {
        Long shift = openShift(john, regA1, "100");
        Customer c = customer();
        long creditSale = createSale(john, product("1000"), c);
        mockMvc.perform(post("/api/pos/sales/{id}/credit", creditSale).with(john)
                .contentType(MediaType.APPLICATION_JSON).content("{}")).andExpect(status().isOk());

        // 1. sale-level repayment endpoint
        mockMvc.perform(post("/api/pos/sales/{id}/repayments", creditSale).with(john)
                        .contentType(MediaType.APPLICATION_JSON).content("{\"method\":\"CASH\",\"amount\":100}"))
                .andExpect(status().isOk());
        // 2. customer collection endpoint
        mockMvc.perform(post("/api/customers/{id}/collections", c.getId()).with(john)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"amount\":200,\"paymentMethod\":\"CASH\",\"strategy\":\"FIFO\",\"idempotencyKey\":\"r1\"}"))
                .andExpect(status().isOk());
        // 3. manager customer-repayment endpoint (delegates to the collection path)
        RequestPostProcessor managerOnJohnsDrawer = as(JOHN_EMAIL, "ROLE_MANAGER", "PERM_POS_SALE");
        mockMvc.perform(post("/api/customers/{id}/repayments", c.getId()).with(managerOnJohnsDrawer)
                        .contentType(MediaType.APPLICATION_JSON).content("{\"amount\":300,\"paymentMethod\":\"CASH\"}"))
                .andExpect(status().isOk());

        assertEquals(3, count(shift, "CASH_REPAYMENT"));
        assertEquals(600.0, sum(shift, "CASH_REPAYMENT"), 0.001);
        assertTrue(events(shift).stream().filter(e -> "CASH_REPAYMENT".equals(e.get("type")))
                .allMatch(e -> ((Number) e.get("amount")).doubleValue() > 0));
        entityManager.clear();
        assertTrue(paymentRepository.findAll().stream()
                .filter(p -> p.getCustomer() != null && p.getCustomer().getId().equals(c.getId()))
                .allMatch(p -> p.getShift() != null && p.getShift().getId().equals(shift)));
    }

    @Test
    void nonCashRepaymentsAreRecordedOnTheShiftWithoutADrawerEvent() throws Exception {
        Long shift = openShift(john, regA1, "100");
        Customer c = customer();
        long creditSale = createSale(john, product("1000"), c);
        mockMvc.perform(post("/api/pos/sales/{id}/credit", creditSale).with(john)
                .contentType(MediaType.APPLICATION_JSON).content("{}")).andExpect(status().isOk());

        mockMvc.perform(post("/api/pos/sales/{id}/repayments", creditSale).with(john)
                        .contentType(MediaType.APPLICATION_JSON).content("{\"method\":\"KHQR\",\"amount\":100}"))
                .andExpect(status().isOk());
        mockMvc.perform(post("/api/customers/{id}/collections", c.getId()).with(john)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"amount\":200,\"paymentMethod\":\"CARD\",\"strategy\":\"FIFO\",\"idempotencyKey\":\"n1\"}"))
                .andExpect(status().isOk());
        mockMvc.perform(post("/api/customers/{id}/collections", c.getId()).with(john)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"amount\":50,\"paymentMethod\":\"BANK_TRANSFER\",\"strategy\":\"FIFO\",\"idempotencyKey\":\"n2\"}"))
                .andExpect(status().isOk());

        assertEquals(0, count(shift, "CASH_REPAYMENT"));
        entityManager.clear();
        assertEquals(3, paymentRepository.findAll().stream()
                .filter(p -> p.getCustomer() != null && p.getCustomer().getId().equals(c.getId()))
                .filter(p -> p.getShift() != null && p.getShift().getId().equals(shift)).count());
    }

    @Test
    void aRepeatedCollectionKeyPostsTheCashEventOnlyOnce() throws Exception {
        Long shift = openShift(john, regA1, "100");
        Customer c = customer();
        long creditSale = createSale(john, product("1000"), c);
        mockMvc.perform(post("/api/pos/sales/{id}/credit", creditSale).with(john)
                .contentType(MediaType.APPLICATION_JSON).content("{}")).andExpect(status().isOk());
        for (int i = 0; i < 2; i++) {
            mockMvc.perform(post("/api/customers/{id}/collections", c.getId()).with(john)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content("{\"amount\":200,\"paymentMethod\":\"CASH\",\"strategy\":\"FIFO\",\"idempotencyKey\":\"same\"}"))
                    .andExpect(status().isOk());
        }
        assertEquals(1, count(shift, "CASH_REPAYMENT"));
    }

    // ── Expected cash: one ledger, one number ────────────────────────────

    @Test
    void expectedCashIsOneLedgerSumSharedByCloseTheShiftResponseAndTheShiftSummary() throws Exception {
        Long shift = openShift(john, regA1, "100000");
        Product item = product("500000");
        // + cash sale 500,000
        long cashSale = createSale(john, item, null);
        pay(john, null, cashSale, "CASH", "500000").andExpect(status().isOk());
        // + cash repayment 100,000 (credit sale of 200,000, the rest stays owed)
        Customer c = customer();
        long creditSale = createSale(john, product("200000"), c);
        mockMvc.perform(post("/api/pos/sales/{id}/credit", creditSale).with(john)
                .contentType(MediaType.APPLICATION_JSON).content("{}")).andExpect(status().isOk());
        mockMvc.perform(post("/api/pos/sales/{id}/repayments", creditSale).with(john)
                        .contentType(MediaType.APPLICATION_JSON).content("{\"method\":\"CASH\",\"amount\":100000}"))
                .andExpect(status().isOk());
        // - cash refund 50,000 (0.1 of the cash sale's only line)
        entityManager.flush();
        entityManager.clear();
        String sale = mockMvc.perform(get("/api/pos/sales/{id}", cashSale).with(john)).andReturn().getResponse().getContentAsString();
        long lineId = ((Number) JsonPath.read(sale, "$.lines[0].id")).longValue();
        var refund = mockMvc.perform(post("/api/pos/sales/{id}/refund", cashSale).with(boss).header("X-Register-Id", regA1)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"method\":\"CASH\",\"reason\":\"test\",\"managerEmail\":\"manager@kaknnea.local\",\"managerPassword\":\"Password123!\",\"lines\":[{\"saleLineId\":%d,\"quantity\":0.1}]}".formatted(lineId)))
                .andReturn().getResponse();
        assertEquals(200, refund.getStatus(), refund.getContentAsString());
        // + cash in 20,000   - cash out 30,000
        mockMvc.perform(post("/api/shifts/{id}/cash-events", shift).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"type\":\"CASH_IN\",\"amount\":20000,\"reason\":\"float\"}")).andExpect(status().isOk());
        mockMvc.perform(post("/api/shifts/{id}/cash-events", shift).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"type\":\"CASH_OUT\",\"amount\":30000,\"reason\":\"supplies\"}")).andExpect(status().isOk());

        entityManager.flush();
        entityManager.clear();
        // the drawer as the shift screen sees it
        mockMvc.perform(get("/api/shifts/current").with(john))
                .andExpect(jsonPath("$.cashSales").value(500000.0))
                .andExpect(jsonPath("$.cashRepayments").value(100000.0))
                .andExpect(jsonPath("$.cashRefunds").value(-50000.0))
                .andExpect(jsonPath("$.manualCashEvents").value(-10000.0));

        // 100,000 + 500,000 + 100,000 - 50,000 + 20,000 - 30,000 = 640,000
        String closed = closeShift(john, shift, "640000");
        assertEquals(640000.0, ((Number) JsonPath.read(closed, "$.expectedCash")).doubleValue(), 0.001);
        assertEquals(0.0, ((Number) JsonPath.read(closed, "$.variance")).doubleValue(), 0.001);
        assertEquals("CLOSED", JsonPath.read(closed, "$.status"));

        // the report endpoint returns the SAME figure (previously a different formula)
        entityManager.flush();
        entityManager.clear();
        String summary = mockMvc.perform(get("/api/reports/shift-summary").with(boss).param("shiftId", shift.toString()))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        assertEquals(640000.0, ((Number) JsonPath.read(summary, "$.expectedCash")).doubleValue(), 0.001);
        assertEquals(0.0, ((Number) JsonPath.read(summary, "$.variance")).doubleValue(), 0.001);
    }

    // ── Permissions ──────────────────────────────────────────────────────

    @Test
    void aCashierClosesTheirOwnShiftButNotAnotherCashiersAndCannotApprove() throws Exception {
        Long johnShift = openShift(john, regA1, "100");
        Long maryShift = openShift(mary, regA2, "100");

        mockMvc.perform(post("/api/shifts/{id}/close", maryShift).with(john).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"closingCash\":100}"))
                .andExpect(status().isForbidden());

        closeShift(john, johnShift, "100"); // own shift, POS_SALE only: allowed

        Long pending = openShift(john, regA1, "100");
        closeShift(john, pending, "900"); // -> PENDING_APPROVAL
        mockMvc.perform(post("/api/shifts/{id}/approve-variance", pending).with(john)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"managerEmail\":\"manager@kaknnea.local\",\"password\":\"Password123!\"}"))
                .andExpect(status().isForbidden());
    }

    @Test
    void aManagerMayCloseAnyCashiersShiftAsAnAuditedOverride() throws Exception {
        Long maryShift = openShift(mary, regA2, "100");
        // Phase 2D.1: another cashier's shift needs the manager's credentials and a reason, not just the role
        mockMvc.perform(post("/api/shifts/{id}/close", maryShift).with(boss).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"closingCash\":100}"))
                .andExpect(status().isBadRequest());
        mockMvc.perform(post("/api/shifts/{id}/close", maryShift).with(boss).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"closingCash\":100,\"managerEmail\":\"manager@kaknnea.local\","
                                + "\"managerPassword\":\"Password123!\",\"overrideReason\":\"handover\"}"))
                .andExpect(status().isOk());
    }
}
