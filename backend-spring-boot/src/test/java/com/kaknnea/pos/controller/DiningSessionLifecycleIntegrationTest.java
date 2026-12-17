package com.kaknnea.pos.controller;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Customer;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.TableRepository;
import com.kaknnea.pos.repository.UserRepository;
import java.math.BigDecimal;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.test.context.support.WithMockUser;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;

import static org.hamcrest.Matchers.*;
import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

/**
 * The full "one table, one active dining session" lifecycle: many orders
 * (101/102/103) accumulate on one open tab, and the session closes exactly
 * one of two ways — payment or debt/credit conversion — never both, never
 * twice, and a new order for the same table afterward always gets a fresh
 * session. Complements {@link DiningSessionOpenBillIntegrationTest} (which
 * covers the accumulation + payment path in depth) by covering the
 * debt/credit closing path and the cross-cutting "closed session" guards.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class DiningSessionLifecycleIntegrationTest {

    @Autowired
    private MockMvc mockMvc;
    @Autowired
    private TableRepository tableRepository;
    @Autowired
    private CategoryRepository categoryRepository;
    @Autowired
    private ProductRepository productRepository;
    @Autowired
    private UserRepository userRepository;
    @Autowired
    private ShiftRepository shiftRepository;
    @Autowired
    private CustomerRepository customerRepository;
    @Autowired
    private SaleRepository saleRepository;

    private RestaurantTable table;
    private Product coffee;
    private Product cake;
    private Customer customer;

    @BeforeEach
    void setUp() {
        table = new RestaurantTable();
        table.setTableNumber("LIFE-T-" + UUID.randomUUID().toString().substring(0, 8));
        table.setDisplayName("Table Lifecycle");
        table.setStatus("AVAILABLE");
        table.setIsActive(true);
        table.setQrToken("LIFE-QR-" + UUID.randomUUID());
        table = tableRepository.save(table);

        Category category = new Category();
        category.setNameEn("Drinks");
        category.setNameKm("ភេសជ្ជៈ");
        category.setActive(true);
        category = categoryRepository.save(category);

        String suffix = UUID.randomUUID().toString().substring(0, 8);
        coffee = new Product();
        coffee.setSku("LIFE-SKU-A-" + suffix);
        coffee.setBarcode("LIFE-BC-A-" + suffix);
        coffee.setNameEn("Lifecycle Coffee " + suffix);
        coffee.setNameKm("កាហ្វេសាកល្បង");
        coffee.setPrice(new BigDecimal("2.50"));
        coffee.setCost(new BigDecimal("1.00"));
        coffee.setActive(true);
        coffee.setSellable(true);
        coffee.setCategory(category);
        coffee = productRepository.save(coffee);

        cake = new Product();
        cake.setSku("LIFE-SKU-B-" + suffix);
        cake.setBarcode("LIFE-BC-B-" + suffix);
        cake.setNameEn("Lifecycle Cake " + suffix);
        cake.setNameKm("នំសាកល្បង");
        cake.setPrice(new BigDecimal("4.00"));
        cake.setCost(new BigDecimal("1.50"));
        cake.setActive(true);
        cake.setSellable(true);
        cake.setCategory(category);
        cake = productRepository.save(cake);

        User cashier = userRepository.findByEmail("cashier@kaknnea.local")
                .orElseThrow(() -> new IllegalStateException(
                        "Seeded cashier@kaknnea.local not found — is V2__seed.sql applied?"));
        Shift shift = new Shift();
        shift.setOpenedBy(cashier);
        shift.setStatus("OPEN");
        shift.setOpeningCash(BigDecimal.ZERO);
        shiftRepository.save(shift);

        customer = new Customer();
        customer.setCustomerCode("LIFE-CUST-" + suffix);
        customer.setType("INDIVIDUAL");
        customer.setNameEn("Lifecycle Customer");
        customer.setNameKm("អតិថិជនសាកល្បង");
        customer.setPhone("099" + suffix.hashCode() % 1000000);
        customer.setCreditLimit(new BigDecimal("500.00"));
        customer.setCreditBalance(BigDecimal.ZERO);
        customer = customerRepository.save(customer);
    }

    private long submitWaiterOrder(Product product, int quantity, String roundId) throws Exception {
        String body = """
                { "tableId": %d, "roundId": "%s", "items": [ { "productId": %d, "quantity": %d } ] }
                """.formatted(table.getId(), roundId, product.getId(), quantity);

        String response = mockMvc.perform(post("/api/pos/waiter-orders")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();

        return ((Number) JsonPath.read(response, "$.saleId")).longValue();
    }

    /** Submits a customer QR order for {@link #table} — the counterpart to {@link #submitWaiterOrder} for scenario 7. */
    private long submitQrOrder(Product product, int quantity, String roundId) throws Exception {
        String body = """
                { "tableToken": "%s", "roundId": "%s", "items": [ { "productId": %d, "quantity": %d } ] }
                """.formatted(table.getQrToken(), roundId, product.getId(), quantity);

        String response = mockMvc.perform(post("/api/public/qr/orders")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();

        return ((Number) JsonPath.read(response, "$.saleId")).longValue();
    }

    private void accept(long saleId) throws Exception {
        mockMvc.perform(post("/api/pos/sales/{id}/accept", saleId))
                .andExpect(status().isOk());
    }

    /**
     * Attaches {@link #customer} to a Sale directly at the repository level —
     * the same precondition {@link com.kaknnea.pos.service.SaleService#creditDiningSessionBill}
     * establishes internally before calling {@code credit()} per Sale. The
     * per-Sale {@code POST /api/pos/sales/{id}/credit} endpoint itself has no
     * way to attach a customer (its request body carries only due/expiry/
     * notes), so tests exercising that endpoint directly need the customer
     * already on the Sale beforehand, exactly as a cashier would have done
     * via the ticket editor first.
     */
    private void attachCustomer(long saleId) {
        Sale sale = saleRepository.findById(saleId).orElseThrow();
        sale.setCustomer(customer);
        saleRepository.save(sale);
    }

    private long activeSessionId() throws Exception {
        String response = mockMvc.perform(get("/api/pos/dining-sessions/active").param("tableId", String.valueOf(table.getId())))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(response, "$.id")).longValue();
    }

    /** Re-fetches {@link #table}'s current status from the database — never trust a stale in-memory copy. */
    private String tableStatus() {
        return tableRepository.findById(table.getId()).orElseThrow().getStatus();
    }

    // --- Flow 1: payment closes the session ---

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW", "PERM_DINING_SESSION_MANAGE"})
    void paymentFlow_closesSession_andNewOrderOpensAFreshOne() throws Exception {
        long order101 = submitWaiterOrder(coffee, 2, "round-life-pay-1"); // 5.00
        long order102 = submitWaiterOrder(cake, 1, "round-life-pay-2"); // 4.00
        accept(order101);
        accept(order102);
        long sessionId = activeSessionId();
        assertEquals("OCCUPIED", tableStatus(), "table must stay occupied while its session is still open");

        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                { "payments": [ { "method": "CASH", "amount": 9.00 } ] }
                                """))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.saleIds", containsInAnyOrder((int) order101, (int) order102)));

        mockMvc.perform(get("/api/pos/dining-sessions/{id}", sessionId))
                .andExpect(jsonPath("$.status", is("CLOSED")));
        mockMvc.perform(get("/api/pos/sales/{id}", order101)).andExpect(jsonPath("$.status", is("PAID")));
        mockMvc.perform(get("/api/pos/sales/{id}", order102)).andExpect(jsonPath("$.status", is("PAID")));
        assertEquals("AVAILABLE", tableStatus(), "paying the whole bill must free the table back to AVAILABLE");

        // Paying again must be rejected — can't pay the same bill twice.
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                { "payments": [ { "method": "CASH", "amount": 9.00 } ] }
                                """))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message", containsString("already")));

        // Converting the same (already-closed) bill to credit must also be rejected.
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/credit", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                { "customerId": %d }
                                """.formatted(customer.getId())))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message", containsString("already")));

        // A brand-new order for the same table opens a fresh session, not the closed one.
        long order103 = submitWaiterOrder(coffee, 1, "round-life-pay-3");
        long newSessionId = activeSessionId();
        assertNotEquals(sessionId, newSessionId, "a closed session must never be reused for a new order");
        mockMvc.perform(get("/api/pos/dining-sessions/{id}", newSessionId))
                .andExpect(jsonPath("$.status", is("OPEN")))
                .andExpect(jsonPath("$.orders[0].saleId", is((int) order103)));
        assertEquals("OCCUPIED", tableStatus(), "the new order must re-occupy the table");
    }

    /**
     * Reproduces the bug reported against a live table (2 held tickets paid
     * together via "Pay Bill"): the printed combined bill number was only
     * ever computed for that one response and never saved, so a cashier
     * searching Receipts for it later found nothing — only the two
     * underlying tickets' own separate numbers. Asserts the fix: every Sale
     * the bill covered now persists that same billNumber, so it stays
     * look-up-able (via {@link com.kaknnea.pos.repository.SaleRepository}/
     * the Receipts search on the Flutter side) after the fact.
     */
    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW", "PERM_DINING_SESSION_MANAGE"})
    void payingASessionWithMultipleTickets_stampsTheSameBillNumberOnEveryTicket() throws Exception {
        long order101 = submitWaiterOrder(coffee, 2, "round-life-bill-1"); // 5.00
        long order102 = submitWaiterOrder(cake, 1, "round-life-bill-2"); // 4.00
        accept(order101);
        accept(order102);
        long sessionId = activeSessionId();

        String payResponse = mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                { "payments": [ { "method": "CASH", "amount": 9.00 } ] }
                                """))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.billNumber", startsWith("BILL-")))
                .andReturn().getResponse().getContentAsString();
        String billNumber = JsonPath.read(payResponse, "$.billNumber");

        mockMvc.perform(get("/api/pos/sales/{id}", order101))
                .andExpect(jsonPath("$.billNumber", is(billNumber)));
        mockMvc.perform(get("/api/pos/sales/{id}", order102))
                .andExpect(jsonPath("$.billNumber", is(billNumber)));
    }

    /**
     * A ticket paid entirely on its own (never through a dining-session
     * "Pay Bill") must not pick up a billNumber from anywhere else — it's
     * exclusively a dining-session settlement concept.
     */
    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW", "PERM_DINING_SESSION_MANAGE"})
    void aTicketPaidDirectly_neverGetsABillNumber() throws Exception {
        long order101 = submitWaiterOrder(coffee, 1, "round-life-nobill-1"); // 2.50
        accept(order101);

        mockMvc.perform(post("/api/pos/sales/{id}/pay", order101)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                { "payments": [ { "method": "CASH", "amount": 2.50 } ] }
                                """))
                .andExpect(status().isOk());

        mockMvc.perform(get("/api/pos/sales/{id}", order101))
                .andExpect(jsonPath("$.billNumber").doesNotExist());
    }

    /**
     * Reproduces the reported bug: a waiter submits an order while every POS
     * terminal is closed/offline, so the live {@code /ws/qr-orders}
     * NEW_ORDER event (which has no queue — see
     * {@link com.kaknnea.pos.service.QrOrderBroadcastService}'s class doc
     * comment) never reaches anyone, and nobody ever gets notified. Asserts
     * the fix: the order still shows up in the catch-up endpoint a POS
     * terminal calls once its socket (re)connects, and drops out of it the
     * moment it's accepted (it's no longer "still needing review" at that
     * point — {@code ORDER_ACCEPTED} is a different, already-working live
     * event).
     */
    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW", "PERM_DINING_SESSION_MANAGE"})
    void pendingReviewNotifications_surfacesOrdersMissedWhileEveryTerminalWasOffline() throws Exception {
        long order101 = submitWaiterOrder(coffee, 1, "round-life-pending-1"); // 2.50

        mockMvc.perform(get("/api/pos/sales/pending-review-notifications"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[?(@.saleId == %d)]".formatted(order101), hasSize(1)))
                .andExpect(jsonPath("$[?(@.saleId == %d)].type".formatted(order101), hasItem("NEW_ORDER")))
                .andExpect(jsonPath("$[?(@.saleId == %d)].orderSource".formatted(order101), hasItem("WAITER")));

        accept(order101);

        mockMvc.perform(get("/api/pos/sales/pending-review-notifications"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[?(@.saleId == %d)]".formatted(order101), hasSize(0)));
    }

    // --- Flow 2: debt/credit conversion closes the session ---

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW", "PERM_DINING_SESSION_MANAGE"})
    void creditFlow_closesSession_recordsCustomerDebt_andNewOrderOpensAFreshOne() throws Exception {
        long order101 = submitWaiterOrder(coffee, 2, "round-life-credit-1"); // 5.00
        long order102 = submitWaiterOrder(cake, 1, "round-life-credit-2"); // 4.00
        long order103 = submitWaiterOrder(coffee, 1, "round-life-credit-3"); // 2.50
        accept(order101);
        accept(order102);
        accept(order103);
        long sessionId = activeSessionId();

        mockMvc.perform(post("/api/pos/dining-sessions/{id}/credit", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                { "customerId": %d, "notes": "Guest left without paying" }
                                """.formatted(customer.getId())))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.sessionId", is((int) sessionId)))
                .andExpect(jsonPath("$.saleIds", containsInAnyOrder((int) order101, (int) order102, (int) order103)))
                .andExpect(jsonPath("$.customerId", is(customer.getId().intValue())))
                .andExpect(jsonPath("$.creditAmount", is(11.50)))
                .andExpect(jsonPath("$.grandTotal", is(11.50)));

        // Every underlying order is individually CREDIT — kitchen tickets/order history untouched.
        mockMvc.perform(get("/api/pos/sales/{id}", order101)).andExpect(jsonPath("$.status", is("CREDIT")));
        mockMvc.perform(get("/api/pos/sales/{id}", order102)).andExpect(jsonPath("$.status", is("CREDIT")));
        mockMvc.perform(get("/api/pos/sales/{id}", order103)).andExpect(jsonPath("$.status", is("CREDIT")));

        // The session itself is closed.
        mockMvc.perform(get("/api/pos/dining-sessions/{id}", sessionId))
                .andExpect(jsonPath("$.status", is("CLOSED")))
                .andExpect(jsonPath("$.openBill.balanceDue", is(0)));
        assertEquals("AVAILABLE", tableStatus(), "converting the whole bill to credit must free the table too, not just a cash payment");

        // The customer's debt balance reflects the whole bill.
        mockMvc.perform(get("/api/customers/{id}", customer.getId()))
                .andExpect(jsonPath("$.creditBalance", is(11.50)));

        // Converting the same (already-closed) bill to credit again must be rejected.
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/credit", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                { "customerId": %d }
                                """.formatted(customer.getId())))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message", containsString("already")));

        // Paying the same (already-closed) bill must also be rejected.
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                { "payments": [ { "method": "CASH", "amount": 11.50 } ] }
                                """))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message", containsString("already")));

        // A brand-new order for the same table opens a fresh session, not the closed/credited one.
        long order104 = submitWaiterOrder(coffee, 1, "round-life-credit-4");
        long newSessionId = activeSessionId();
        assertNotEquals(sessionId, newSessionId, "a closed session must never be reused for a new order");
        mockMvc.perform(get("/api/pos/dining-sessions/{id}", newSessionId))
                .andExpect(jsonPath("$.status", is("OPEN")))
                .andExpect(jsonPath("$.orders[0].saleId", is((int) order104)));
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW", "PERM_DINING_SESSION_MANAGE"})
    void creditFlow_withoutCustomer_isRejected() throws Exception {
        long order101 = submitWaiterOrder(coffee, 1, "round-life-nocust");
        accept(order101);
        long sessionId = activeSessionId();

        mockMvc.perform(post("/api/pos/dining-sessions/{id}/credit", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{}"))
                .andExpect(status().isBadRequest());

        mockMvc.perform(get("/api/pos/dining-sessions/{id}", sessionId))
                .andExpect(jsonPath("$.status", is("OPEN")));
    }

    // --- Cross-cutting: a rejected order can't be reused to add lines to a closed session's ticket ---

    @Test
    @WithMockUser(username = "cashier@kaknnea.local",
            authorities = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW", "PERM_DINING_SESSION_MANAGE"})
    void rejectedOrder_cannotBeEdited_onceItsSessionIsClosed() throws Exception {
        long order101 = submitWaiterOrder(coffee, 1, "round-life-reject-billed"); // 2.50, gets paid
        long order102 = submitWaiterOrder(cake, 1, "round-life-reject-rejected"); // stays HOLD, rejected
        accept(order101);
        mockMvc.perform(post("/api/pos/sales/{id}/reject", order102)).andExpect(status().isOk());
        long sessionId = activeSessionId();

        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                { "payments": [ { "method": "CASH", "amount": 2.50 } ] }
                                """))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/pos/dining-sessions/{id}", sessionId))
                .andExpect(jsonPath("$.status", is("CLOSED")));

        // order102 is still HOLD (rejected orders aren't voided) but its session is now closed.
        mockMvc.perform(get("/api/pos/sales/{id}", order102)).andExpect(jsonPath("$.status", is("HOLD")));

        // Attempting to edit that ticket's items must be rejected, not silently accepted into a closed tab.
        String updateBody = """
                { "displayName": "retry", "status": "HOLD", "items": [ { "qty": 1, "product": { "id": %d } } ] }
                """.formatted(cake.getId());
        mockMvc.perform(patch("/api/pos/open-tickets/{id}", order102)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(updateBody))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message", containsString("closed")));
    }

    // --- Flow 3: per-Sale pay/credit (POST /api/pos/sales/{id}/pay|credit) must
    // also close the session once nothing billable is left on it — not just the
    // session-level bill endpoints covered by Flows 1/2 above. ---

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void perSalePay_singleSale_closesSession() throws Exception {
        long order101 = submitWaiterOrder(coffee, 1, "round-persale-pay-1"); // 2.50
        accept(order101);
        long sessionId = activeSessionId();

        mockMvc.perform(post("/api/pos/sales/{id}/pay", order101)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                { "payments": [ { "method": "CASH", "amount": 2.50 } ] }
                                """))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("PAID")));

        mockMvc.perform(get("/api/pos/dining-sessions/{id}", sessionId))
                .andExpect(jsonPath("$.status", is("CLOSED")));
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void perSalePay_multipleSales_payFirst_sessionRemainsOpen() throws Exception {
        long order101 = submitWaiterOrder(coffee, 2, "round-persale-pay-2a"); // 5.00
        long order102 = submitWaiterOrder(cake, 1, "round-persale-pay-2b"); // 4.00
        accept(order101);
        accept(order102);
        long sessionId = activeSessionId();

        mockMvc.perform(post("/api/pos/sales/{id}/pay", order101)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                { "payments": [ { "method": "CASH", "amount": 5.00 } ] }
                                """))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("PAID")));

        // order102 is still billable — the session must stay open for it.
        mockMvc.perform(get("/api/pos/dining-sessions/{id}", sessionId))
                .andExpect(jsonPath("$.status", is("OPEN")))
                .andExpect(jsonPath("$.openBill.items", hasSize(1)))
                .andExpect(jsonPath("$.openBill.items[0].saleId", is((int) order102)));
        assertEquals("OCCUPIED", tableStatus(), "table must stay occupied — order102 is still unsettled");
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void perSalePay_multipleSales_payFinal_closesSession() throws Exception {
        long order101 = submitWaiterOrder(coffee, 2, "round-persale-pay-3a"); // 5.00
        long order102 = submitWaiterOrder(cake, 1, "round-persale-pay-3b"); // 4.00
        accept(order101);
        accept(order102);
        long sessionId = activeSessionId();

        mockMvc.perform(post("/api/pos/sales/{id}/pay", order101)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                { "payments": [ { "method": "CASH", "amount": 5.00 } ] }
                                """))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/pos/dining-sessions/{id}", sessionId))
                .andExpect(jsonPath("$.status", is("OPEN")));

        // Paying the last remaining billable Sale on the session must close it.
        mockMvc.perform(post("/api/pos/sales/{id}/pay", order102)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                { "payments": [ { "method": "CASH", "amount": 4.00 } ] }
                                """))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("PAID")));

        mockMvc.perform(get("/api/pos/dining-sessions/{id}", sessionId))
                .andExpect(jsonPath("$.status", is("CLOSED")));
        mockMvc.perform(get("/api/pos/sales/{id}", order101)).andExpect(jsonPath("$.status", is("PAID")));
        mockMvc.perform(get("/api/pos/sales/{id}", order102)).andExpect(jsonPath("$.status", is("PAID")));
        assertEquals("AVAILABLE", tableStatus(), "paying the last billable order must free the table");
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void perSaleCredit_singleSale_closesSession() throws Exception {
        long order101 = submitWaiterOrder(coffee, 1, "round-persale-credit-1"); // 2.50
        accept(order101);
        attachCustomer(order101);
        long sessionId = activeSessionId();

        mockMvc.perform(post("/api/pos/sales/{id}/credit", order101)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("CREDIT")));

        mockMvc.perform(get("/api/pos/dining-sessions/{id}", sessionId))
                .andExpect(jsonPath("$.status", is("CLOSED")));
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void perSaleCredit_multipleSales_creditFirst_sessionRemainsOpen() throws Exception {
        long order101 = submitWaiterOrder(coffee, 2, "round-persale-credit-2a"); // 5.00
        long order102 = submitWaiterOrder(cake, 1, "round-persale-credit-2b"); // 4.00
        accept(order101);
        accept(order102);
        attachCustomer(order101);
        long sessionId = activeSessionId();

        mockMvc.perform(post("/api/pos/sales/{id}/credit", order101)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("CREDIT")));

        // order102 is still billable (and never even had a customer attached) —
        // the session must stay open for it.
        mockMvc.perform(get("/api/pos/dining-sessions/{id}", sessionId))
                .andExpect(jsonPath("$.status", is("OPEN")))
                .andExpect(jsonPath("$.openBill.items", hasSize(1)))
                .andExpect(jsonPath("$.openBill.items[0].saleId", is((int) order102)));
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void perSaleCredit_multipleSales_creditFinal_closesSession() throws Exception {
        long order101 = submitWaiterOrder(coffee, 2, "round-persale-credit-3a"); // 5.00
        long order102 = submitWaiterOrder(cake, 1, "round-persale-credit-3b"); // 4.00
        accept(order101);
        accept(order102);
        attachCustomer(order101);
        attachCustomer(order102);
        long sessionId = activeSessionId();

        mockMvc.perform(post("/api/pos/sales/{id}/credit", order101)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{}"))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/pos/dining-sessions/{id}", sessionId))
                .andExpect(jsonPath("$.status", is("OPEN")));

        // Crediting the last remaining billable Sale on the session must close it.
        mockMvc.perform(post("/api/pos/sales/{id}/credit", order102)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("CREDIT")));

        mockMvc.perform(get("/api/pos/dining-sessions/{id}", sessionId))
                .andExpect(jsonPath("$.status", is("CLOSED")));
        mockMvc.perform(get("/api/customers/{id}", customer.getId()))
                .andExpect(jsonPath("$.creditBalance", is(9.00)));
        assertEquals("AVAILABLE", tableStatus(), "crediting the last billable order must free the table");
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void perSaleSettlement_closesSession_andNewWaiterOrQrOrderOpensAFreshOne() throws Exception {
        long order101 = submitWaiterOrder(coffee, 1, "round-persale-newsession-1"); // 2.50
        accept(order101);
        long sessionId = activeSessionId();

        mockMvc.perform(post("/api/pos/sales/{id}/pay", order101)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                { "payments": [ { "method": "CASH", "amount": 2.50 } ] }
                                """))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/pos/dining-sessions/{id}", sessionId))
                .andExpect(jsonPath("$.status", is("CLOSED")));
        assertEquals("AVAILABLE", tableStatus());

        // A new WAITER order for the same table opens a brand-new session, not the closed one.
        long order102 = submitWaiterOrder(cake, 1, "round-persale-newsession-2");
        long waiterSessionId = activeSessionId();
        assertNotEquals(sessionId, waiterSessionId,
                "a session closed by a per-Sale settlement must never be reused for a new order");
        mockMvc.perform(get("/api/pos/dining-sessions/{id}", waiterSessionId))
                .andExpect(jsonPath("$.status", is("OPEN")))
                .andExpect(jsonPath("$.orders[0].saleId", is((int) order102)));
        assertEquals("OCCUPIED", tableStatus(), "the new order must re-occupy the table");

        // A subsequent customer QR order for the same table joins that same fresh
        // session (not the closed one either), exactly like any other order would.
        long order103 = submitQrOrder(coffee, 1, "round-persale-newsession-3");
        long qrSessionId = activeSessionId();
        assertEquals(waiterSessionId, qrSessionId,
                "a QR order placed while the new session is still open must join it, not start yet another one");
        mockMvc.perform(get("/api/pos/dining-sessions/{id}", qrSessionId))
                .andExpect(jsonPath("$.status", is("OPEN")))
                .andExpect(jsonPath("$.orders", hasSize(2)))
                .andExpect(jsonPath("$.orders[*].saleId", containsInAnyOrder((int) order102, (int) order103)));
    }

    // --- Flow 4: mixed waiter/QR ordering — the exact "Waiter, QR, Waiter,
    // QR, all still TK-001" scenario from the ticket/session business rules.
    // Each order is accepted before the next arrives (the realistic case —
    // staff reviews orders as they come in), which is also what exercises
    // QrOrderService's accept-boundary fix: a QR order submitted after an
    // earlier QR order was already accepted must land on its own Sale, not
    // silently disappear into the first one's now-frozen kitchen ticket. ---

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void mixedWaiterAndQrOrders_allShareOneTicket_withSourcePreservedPerOrder() throws Exception {
        assertEquals("AVAILABLE", tableStatus());

        long order1 = submitWaiterOrder(coffee, 1, "round-mixed-1"); // WAITER: Fried Rice stand-in
        accept(order1);
        long ticketId = activeSessionId();
        assertEquals("OCCUPIED", tableStatus());

        long order2 = submitQrOrder(cake, 1, "round-mixed-2"); // CUSTOMER (QR): Pizza stand-in
        accept(order2);
        assertEquals(ticketId, activeSessionId(), "the QR order must join Table 1's existing ticket, never open TK-002");

        long order3 = submitWaiterOrder(coffee, 2, "round-mixed-3"); // WAITER: Chicken Wings stand-in
        accept(order3);
        assertEquals(ticketId, activeSessionId());

        // A second QR order, submitted only after the first QR order was
        // already accepted — must become its own order (see
        // QrOrderService#applyOrder's doc comment), not silently merge into
        // order2's already-accepted (and kitchen-frozen) Sale.
        long order4 = submitQrOrder(cake, 1, "round-mixed-4"); // CUSTOMER (QR): Water stand-in
        assertNotEquals(order2, order4, "a QR order placed after an earlier one was accepted must be its own order");
        accept(order4);
        assertEquals(ticketId, activeSessionId());

        mockMvc.perform(get("/api/pos/dining-sessions/{id}", ticketId))
                .andExpect(jsonPath("$.status", is("OPEN")))
                .andExpect(jsonPath("$.ticketNumber", notNullValue()))
                .andExpect(jsonPath("$.orders", hasSize(4)))
                .andExpect(jsonPath("$.orders[*].saleId",
                        containsInAnyOrder((int) order1, (int) order2, (int) order3, (int) order4)))
                // Order source is preserved per order, not lost by sharing one ticket.
                .andExpect(jsonPath("$.orders[0].orderSource", is("WAITER")))
                .andExpect(jsonPath("$.orders[1].orderSource", is("CUSTOMER")))
                .andExpect(jsonPath("$.orders[2].orderSource", is("WAITER")))
                .andExpect(jsonPath("$.orders[3].orderSource", is("CUSTOMER")))
                // ...and also per line item on the combined open bill, not just per order.
                .andExpect(jsonPath("$.openBill.items[*].orderSource", hasItems("WAITER", "CUSTOMER")));

        // Settling the whole ticket pays every order and frees the table —
        // then a brand-new order opens a genuinely new ticket (TK-002).
        String ticketResponse = mockMvc.perform(get("/api/pos/dining-sessions/{id}", ticketId))
                .andReturn().getResponse().getContentAsString();
        double grandTotal = ((Number) JsonPath.read(ticketResponse, "$.openBill.grandTotal")).doubleValue();
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", ticketId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"payments\": [ { \"method\": \"CASH\", \"amount\": " + grandTotal + " } ] }"))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/pos/dining-sessions/{id}", ticketId))
                .andExpect(jsonPath("$.status", is("CLOSED")));
        assertEquals("AVAILABLE", tableStatus(), "paying the mixed-source ticket must free the table");

        long order5 = submitWaiterOrder(coffee, 1, "round-mixed-5");
        long newTicketId = activeSessionId();
        assertNotEquals(ticketId, newTicketId, "a new customer's order must open a fresh ticket, never reuse the paid one");
        mockMvc.perform(get("/api/pos/dining-sessions/{id}", newTicketId))
                .andExpect(jsonPath("$.orders", hasSize(1)))
                .andExpect(jsonPath("$.orders[0].saleId", is((int) order5)));
        assertEquals("OCCUPIED", tableStatus());
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void qrOnlyOrders_fromDifferentRoundsAndAcceptedInBetween_allShareOneTicket() throws Exception {
        // QR -> QR -> QR, each accepted before the next arrives — no waiter
        // involved at all, proving the same "one active ticket" rule holds
        // for a purely customer-self-ordered table.
        long order1 = submitQrOrder(coffee, 1, "round-qronly-1");
        accept(order1);
        long ticketId = activeSessionId();

        long order2 = submitQrOrder(cake, 1, "round-qronly-2");
        accept(order2);
        assertEquals(ticketId, activeSessionId());

        long order3 = submitQrOrder(coffee, 1, "round-qronly-3");
        accept(order3);
        assertEquals(ticketId, activeSessionId());

        mockMvc.perform(get("/api/pos/dining-sessions/{id}", ticketId))
                .andExpect(jsonPath("$.orders", hasSize(3)))
                .andExpect(jsonPath("$.orders[*].saleId",
                        containsInAnyOrder((int) order1, (int) order2, (int) order3)))
                .andExpect(jsonPath("$.orders[*].orderSource", everyItem(is("CUSTOMER"))));
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void multipleQrSubmissions_forTheSameTable_neverCreateASecondTicket_regardlessOfWhoSubmittedThem() throws Exception {
        // The backend has no way to tell "customer A's phone" apart from
        // "customer B's phone" scanning the same table QR code — there is
        // no per-device identity anywhere in this flow (see
        // QrOrderService#applyOrder's doc comment on that limitation).
        // What must still hold regardless: table 1 never ends up with more
        // than one active ticket no matter how many independent QR
        // submissions land on it back-to-back.
        long orderA = submitQrOrder(coffee, 1, "round-multi-customer-a");
        long ticketId = activeSessionId();
        accept(orderA);

        long orderB = submitQrOrder(cake, 1, "round-multi-customer-b");
        accept(orderB);
        long orderC = submitQrOrder(coffee, 2, "round-multi-customer-c");

        assertEquals(ticketId, activeSessionId(), "every QR submission for table 1 must land on its one active ticket");
        mockMvc.perform(get("/api/pos/dining-sessions/{id}", ticketId))
                .andExpect(jsonPath("$.status", is("OPEN")))
                .andExpect(jsonPath("$.orders[*].saleId",
                        hasItems((int) orderA, (int) orderB, (int) orderC)));
    }
}
