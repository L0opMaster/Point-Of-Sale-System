package com.kaknnea.pos.controller;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.testsupport.LegacyAuditMode;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Customer;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.domain.Reward;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.RewardRepository;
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
 * End-to-end: "Table 5 has Order 101, Order 102, Order 103 — these
 * accumulate into one open bill for the dining session" — the exact
 * scenario from this task. Walks the real request path (real Spring
 * context, real DB, real staff auth) rather than just the service layer,
 * since this is exactly where a wiring mistake (a controller not exposing
 * the new field, a permission gap) would actually be caught.
 *
 * Uses waiter orders (`POST /api/pos/waiter-orders`) as the order source
 * throughout — each submission is deliberately its own Sale row sharing
 * one dining session (see WaiterOrderService), which is what makes "many
 * orders, one open bill" a real scenario to test in the first place.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@LegacyAuditMode
@TestPropertySource(locations = "classpath:application-test.properties")
class DiningSessionOpenBillIntegrationTest {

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
    @Autowired
    private BusinessSettingsRepository businessSettingsRepository;
    @Autowired
    private RewardRepository rewardRepository;

    private RestaurantTable table;
    private Product coffee;
    private Product cake;

    @BeforeEach
    void setUp() {
        table = new RestaurantTable();
        table.setTableNumber("BILL-T-" + UUID.randomUUID().toString().substring(0, 8));
        table.setDisplayName("Table 5");
        table.setStatus("AVAILABLE");
        table.setIsActive(true);
        table = tableRepository.save(table);

        Category category = new Category();
        category.setNameEn("Drinks");
        category.setNameKm("ភេសជ្ជៈ");
        category.setActive(true);
        category = categoryRepository.save(category);

        String suffix = UUID.randomUUID().toString().substring(0, 8);
        coffee = new Product();
        coffee.setSku("BILL-SKU-A-" + suffix);
        coffee.setBarcode("BILL-BC-A-" + suffix);
        coffee.setNameEn("Bill Test Coffee " + suffix);
        coffee.setNameKm("កាហ្វេសាកល្បង");
        coffee.setPrice(new BigDecimal("2.50"));
        coffee.setCost(new BigDecimal("1.00"));
        coffee.setActive(true);
        coffee.setSellable(true);
        coffee.setCategory(category);
        coffee = productRepository.save(coffee);

        cake = new Product();
        cake.setSku("BILL-SKU-B-" + suffix);
        cake.setBarcode("BILL-BC-B-" + suffix);
        cake.setNameEn("Bill Test Cake " + suffix);
        cake.setNameKm("នំសាកល្បង");
        cake.setPrice(new BigDecimal("4.00"));
        cake.setCost(new BigDecimal("1.50"));
        cake.setActive(true);
        cake.setSellable(true);
        cake.setCategory(category);
        cake = productRepository.save(cake);

        // SaleService#pay requires an OPEN shift for the acting cashier
        // (see resolveShiftForSaleProcessing) — irrelevant to every test
        // except payingAnOrder_..., but harmless to open for all of them.
        User cashier = userRepository.findByEmail("cashier@kaknnea.local")
                .orElseThrow(() -> new IllegalStateException(
                        "Seeded cashier@kaknnea.local not found — is V2__seed.sql applied?"));
        Shift shift = new Shift();
        shift.setOpenedBy(cashier);
        shift.setStatus("OPEN");
        shift.setOpeningCash(BigDecimal.ZERO);
        shiftRepository.save(shift);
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

    private void accept(long saleId) throws Exception {
        mockMvc.perform(post("/api/pos/sales/{id}/accept", saleId))
                .andExpect(status().isOk());
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void threeOrdersForOneTable_accumulateIntoOneOpenBill_whileStayingSeparateOrders() throws Exception {
        long order101 = submitWaiterOrder(coffee, 2, "round-101"); // 5.00
        long order102 = submitWaiterOrder(cake, 1, "round-102"); // 4.00
        long order103 = submitWaiterOrder(coffee, 1, "round-103"); // 2.50 — left SUBMITTED

        accept(order101);
        accept(order102);
        // order103 deliberately left un-accepted — must not appear on the bill.

        mockMvc.perform(get("/api/pos/dining-sessions/active").param("tableId", String.valueOf(table.getId())))
                .andExpect(status().isOk())
                // Individual order history preserved: all three orders listed.
                .andExpect(jsonPath("$.orders", hasSize(3)))
                .andExpect(jsonPath("$.orders[0].saleId", is((int) order101)))
                .andExpect(jsonPath("$.orders[1].saleId", is((int) order102)))
                .andExpect(jsonPath("$.orders[2].saleId", is((int) order103)))
                // Open bill: only the two accepted orders' items, combined.
                .andExpect(jsonPath("$.openBill.items", hasSize(2)))
                .andExpect(jsonPath("$.openBill.items[0].saleId", is((int) order101)))
                .andExpect(jsonPath("$.openBill.items[0].productNameEn", is(coffee.getNameEn())))
                .andExpect(jsonPath("$.openBill.items[1].saleId", is((int) order102)))
                .andExpect(jsonPath("$.openBill.items[1].productNameEn", is(cake.getNameEn())))
                .andExpect(jsonPath("$.openBill.grandTotal", is(9.00)))
                .andExpect(jsonPath("$.openBill.balanceDue", is(9.00)));

        // Accepting the third order adds it to the open bill automatically
        // — no separate "add to bill" call needed.
        accept(order103);

        mockMvc.perform(get("/api/pos/dining-sessions/active").param("tableId", String.valueOf(table.getId())))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.openBill.items", hasSize(3)))
                .andExpect(jsonPath("$.openBill.grandTotal", is(11.50)));
    }

    /**
     * Reproduces the reported bug: a cashier applies a whole-cart discount
     * to a ticket (POST /api/pos/open-tickets, e.g. the POS "Hold" button
     * after tapping a discount preset), and the table's bill — both before
     * and after payment — never showed it: the ticket's total was already
     * correctly reduced (see HeldTicketServiceTest's discount test), but
     * DiningSessionService#buildOpenBill built each ticket's displayed
     * discountAmount from Sale#getDiscountAmount() alone, which for a held
     * ticket is only the sum of per-line discounts and excludes the
     * separate invoiceDiscount entirely — so the receipt's Subtotal/Total
     * pair looked like it didn't add up, with nothing explaining why.
     */
    @Test
    @WithMockUser(username = "cashier@kaknnea.local",
            authorities = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void heldTicketWithInvoiceDiscount_showsTheDiscountOnTheOpenBill_andOnThePaidReceipt() throws Exception {
        String holdBody = """
                { "status": "open", "tableName": "%s",
                  "cart": [ { "qty": 2, "unitPrice": 2.50, "product": { "id": %d, "price": 2.50 } } ],
                  "invoiceDiscount": 0.50 }
                """.formatted(table.getTableNumber(), coffee.getId()); // subtotal 5.00, discount 0.50 -> 4.50

        mockMvc.perform(post("/api/pos/open-tickets")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(holdBody))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.invoiceDiscount", is(0.50)))
                .andExpect(jsonPath("$.total", is(4.50)));

        mockMvc.perform(get("/api/pos/dining-sessions/active").param("tableId", String.valueOf(table.getId())))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.openBill.tickets", hasSize(1)))
                .andExpect(jsonPath("$.openBill.tickets[0].subtotal", is(5.00)))
                .andExpect(jsonPath("$.openBill.tickets[0].discountAmount", is(0.50)))
                .andExpect(jsonPath("$.openBill.tickets[0].grandTotal", is(4.50)))
                .andExpect(jsonPath("$.openBill.grandTotal", is(4.50)));

        long sessionId = activeSessionId();
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"payments\": [ { \"method\": \"CASH\", \"amount\": 4.50 } ] }"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.grandTotal", is(4.50)))
                .andExpect(jsonPath("$.tickets", hasSize(1)))
                .andExpect(jsonPath("$.tickets[0].discountAmount", is(0.50)));
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void resubmittingTheSameOrder_neverDuplicatesItsItemsOnTheBill() throws Exception {
        // A retried submission with the same roundId (e.g. a flaky
        // connection on the waiter's device) must not double the items —
        // WaiterOrderService's idempotency-key guard returns the original
        // sale instead of appending again.
        long firstAttempt = submitWaiterOrder(coffee, 2, "round-retry");
        long secondAttempt = submitWaiterOrder(coffee, 2, "round-retry");
        assertEquals(firstAttempt, secondAttempt, "a retried submission must return the same sale, not a new one");

        accept(firstAttempt);

        mockMvc.perform(get("/api/pos/dining-sessions/active").param("tableId", String.valueOf(table.getId())))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.orders", hasSize(1)))
                .andExpect(jsonPath("$.openBill.items", hasSize(1)))
                .andExpect(jsonPath("$.openBill.grandTotal", is(5.00)));
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void acceptingTheSameOrderTwice_neverDuplicatesItOnTheBill() throws Exception {
        long order101 = submitWaiterOrder(coffee, 1, "round-accept-twice");
        accept(order101);

        // Rejected by SaleService#accept's SUBMITTED-only guard.
        mockMvc.perform(post("/api/pos/sales/{id}/accept", order101))
                .andExpect(status().isBadRequest());

        mockMvc.perform(get("/api/pos/dining-sessions/active").param("tableId", String.valueOf(table.getId())))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.openBill.items", hasSize(1)))
                .andExpect(jsonPath("$.openBill.grandTotal", is(2.50)));
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void payingAnOrder_removesItFromTheOpenBill_butKeepsItInOrderHistory() throws Exception {
        long order101 = submitWaiterOrder(coffee, 2, "round-pay-1"); // 5.00
        long order102 = submitWaiterOrder(cake, 1, "round-pay-2"); // 4.00
        accept(order101);
        accept(order102);

        String payBody = """
                { "payments": [ { "method": "CASH", "amount": 5.00 } ] }
                """;
        mockMvc.perform(post("/api/pos/sales/{id}/pay", order101)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("PAID")));

        mockMvc.perform(get("/api/pos/dining-sessions/active").param("tableId", String.valueOf(table.getId())))
                .andExpect(status().isOk())
                // Still both orders in history...
                .andExpect(jsonPath("$.orders", hasSize(2)))
                // ...but only the still-unpaid one on the open bill.
                .andExpect(jsonPath("$.openBill.items", hasSize(1)))
                .andExpect(jsonPath("$.openBill.items[0].saleId", is((int) order102)))
                .andExpect(jsonPath("$.openBill.grandTotal", is(4.00)));
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void rejectedOrder_neverAppearsOnTheOpenBill() throws Exception {
        long order101 = submitWaiterOrder(coffee, 1, "round-reject");

        mockMvc.perform(post("/api/pos/sales/{id}/reject", order101))
                .andExpect(status().isOk());

        mockMvc.perform(get("/api/pos/dining-sessions/active").param("tableId", String.valueOf(table.getId())))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.orders", hasSize(1)))
                .andExpect(jsonPath("$.openBill.items", hasSize(0)))
                .andExpect(jsonPath("$.openBill.grandTotal", is(0)));
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void submittingAnOrder_neverCreatesAPaymentOrReceipt() throws Exception {
        long order101 = submitWaiterOrder(coffee, 1, "round-no-payment");

        mockMvc.perform(get("/api/pos/sales/{id}", order101))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.paidAmount", is(0)))
                .andExpect(jsonPath("$.status", is("HOLD")));
    }

    // --- Whole-bill payment: POST /api/pos/dining-sessions/{id}/pay ---

    private long activeSessionId() throws Exception {
        String response = mockMvc.perform(get("/api/pos/dining-sessions/active").param("tableId", String.valueOf(table.getId())))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(response, "$.id")).longValue();
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void payingTheWholeBill_settlesEveryOrder_inOneReceipt_andClosesTheSession() throws Exception {
        long order101 = submitWaiterOrder(coffee, 2, "round-bill-1"); // 5.00
        long order102 = submitWaiterOrder(cake, 1, "round-bill-2"); // 4.00
        accept(order101);
        accept(order102);

        long sessionId = activeSessionId();
        String payBody = """
                { "payments": [ { "method": "CASH", "amount": 9.00 } ] }
                """;

        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.sessionId", is((int) sessionId)))
                .andExpect(jsonPath("$.billNumber", notNullValue()))
                .andExpect(jsonPath("$.saleIds", containsInAnyOrder((int) order101, (int) order102)))
                .andExpect(jsonPath("$.items", hasSize(2)))
                .andExpect(jsonPath("$.grandTotal", is(9.00)))
                .andExpect(jsonPath("$.amountPaid", is(9.00)))
                .andExpect(jsonPath("$.changeAmount", is(0.00)))
                .andExpect(jsonPath("$.payments", hasSize(1)))
                .andExpect(jsonPath("$.payments[0].method", is("CASH")));

        // Every underlying order is now individually PAID — one receipt, not lost history.
        mockMvc.perform(get("/api/pos/sales/{id}", order101))
                .andExpect(jsonPath("$.status", is("PAID")));
        mockMvc.perform(get("/api/pos/sales/{id}", order102))
                .andExpect(jsonPath("$.status", is("PAID")));

        // The session itself is closed — the bill can't be paid again (see next test).
        mockMvc.perform(get("/api/pos/dining-sessions/{id}", sessionId))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("CLOSED")))
                .andExpect(jsonPath("$.openBill.items", hasSize(0)))
                .andExpect(jsonPath("$.openBill.balanceDue", is(0)));

        // A brand-new order for the same table opens a fresh session, not the closed one.
        long order103 = submitWaiterOrder(coffee, 1, "round-bill-3");
        long newSessionId = activeSessionId();
        assertNotEquals(sessionId, newSessionId, "a closed session must never be reused for a new order");
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void payingTheSameBillTwice_isRejected() throws Exception {
        long order101 = submitWaiterOrder(coffee, 1, "round-double-pay"); // 2.50
        accept(order101);
        long sessionId = activeSessionId();

        String payBody = """
                { "payments": [ { "method": "CASH", "amount": 2.50 } ] }
                """;
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isOk());

        // Same bill, paid again — must be rejected, not silently accepted or double-charged.
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message", containsString("already")));
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void payingLessThanTheBillBalance_isRejected_andLeavesTheBillOpen() throws Exception {
        long order101 = submitWaiterOrder(coffee, 2, "round-underpay"); // 5.00
        accept(order101);
        long sessionId = activeSessionId();

        String payBody = """
                { "payments": [ { "method": "CASH", "amount": 3.00 } ] }
                """;
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isBadRequest());

        mockMvc.perform(get("/api/pos/dining-sessions/{id}", sessionId))
                .andExpect(jsonPath("$.status", is("OPEN")))
                .andExpect(jsonPath("$.openBill.balanceDue", is(5.00)));
        mockMvc.perform(get("/api/pos/sales/{id}", order101))
                .andExpect(jsonPath("$.status", is("HOLD")))
                .andExpect(jsonPath("$.paidAmount", is(0)));
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void payingTheBill_withCashOverpayment_reportsChangeWithoutOvercreditingAnyOrder() throws Exception {
        long order101 = submitWaiterOrder(coffee, 2, "round-change"); // 5.00
        accept(order101);
        long sessionId = activeSessionId();

        String payBody = """
                { "payments": [ { "method": "CASH", "amount": 10.00 } ] }
                """;
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.amountPaid", is(5.00)))
                .andExpect(jsonPath("$.changeAmount", is(5.00)));

        mockMvc.perform(get("/api/pos/sales/{id}", order101))
                .andExpect(jsonPath("$.status", is("PAID")))
                .andExpect(jsonPath("$.paidAmount", is(5.00)));
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void payingTheBill_withAPendingReviewOrder_isRejectedUntilResolved() throws Exception {
        long order101 = submitWaiterOrder(coffee, 1, "round-pending-accepted");
        long order102 = submitWaiterOrder(cake, 1, "round-pending-submitted");
        accept(order101);
        // order102 deliberately left SUBMITTED — kitchen hasn't confirmed it yet.
        long sessionId = activeSessionId();

        String payBody = """
                { "payments": [ { "method": "CASH", "amount": 2.50 } ] }
                """;
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message", containsString("pending")));

        accept(order102);
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                { "payments": [ { "method": "CASH", "amount": 6.50 } ] }
                                """))
                .andExpect(status().isOk());
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void payingTheBill_splitAcrossMultiplePaymentMethods_stillWorks() throws Exception {
        long order101 = submitWaiterOrder(coffee, 2, "round-split-1"); // 5.00
        long order102 = submitWaiterOrder(cake, 1, "round-split-2"); // 4.00
        accept(order101);
        accept(order102);
        long sessionId = activeSessionId();

        String payBody = """
                { "payments": [ { "method": "CASH", "amount": 5.00 }, { "method": "CARD", "amount": 4.00 } ] }
                """;
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.grandTotal", is(9.00)))
                .andExpect(jsonPath("$.changeAmount", is(0.00)))
                .andExpect(jsonPath("$.payments", hasSize(2)));

        mockMvc.perform(get("/api/pos/sales/{id}", order101)).andExpect(jsonPath("$.status", is("PAID")));
        mockMvc.perform(get("/api/pos/sales/{id}", order102)).andExpect(jsonPath("$.status", is("PAID")));
    }

    // --- Customer on the bill: the first ticket's, unless the cashier picks another ---

    private Customer newCustomer(String name) {
        Customer customer = new Customer();
        customer.setCustomerCode("BILLC-" + UUID.randomUUID().toString().substring(0, 8));
        customer.setNameEn(name);
        customer.setNameKm(name);
        customer.setDisplayName(name);
        return customerRepository.save(customer);
    }

    private void attachCustomer(long saleId, Customer customer) {
        Sale sale = saleRepository.findById(saleId).orElseThrow();
        sale.setCustomer(customer);
        saleRepository.saveAndFlush(sale);
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void whenTicketsHaveDifferentCustomers_theBillsCustomerIsTheFirstTicketsCustomer() throws Exception {
        Customer first = newCustomer("First Ticket Customer");
        Customer second = newCustomer("Second Ticket Customer");
        long order101 = submitWaiterOrder(coffee, 2, "round-cust-1");
        long order102 = submitWaiterOrder(cake, 1, "round-cust-2");
        accept(order101);
        accept(order102);
        attachCustomer(order101, first);
        attachCustomer(order102, second);

        // This is the customer the POS's Pay Bill screen starts from.
        mockMvc.perform(get("/api/pos/dining-sessions/active").param("tableId", String.valueOf(table.getId())))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.openBill.customerId", is(first.getId().intValue())))
                .andExpect(jsonPath("$.openBill.customerName", is("First Ticket Customer")));
    }

    /**
     * The payment screen's customer button: the cashier picks a customer while
     * paying a table's bill and that customer REPLACES the customer of every
     * ticket on it — including tickets that belonged to someone else.
     */
    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void payingTheBill_withAPickedCustomer_overridesTheCustomerOnEveryTicket() throws Exception {
        Customer first = newCustomer("First Ticket Customer");
        Customer second = newCustomer("Second Ticket Customer");
        Customer picked = newCustomer("Picked At Payment");
        long order101 = submitWaiterOrder(coffee, 2, "round-pick-1"); // 5.00
        long order102 = submitWaiterOrder(cake, 1, "round-pick-2"); // 4.00
        accept(order101);
        accept(order102);
        attachCustomer(order101, first);
        attachCustomer(order102, second);
        long sessionId = activeSessionId();

        String payBody = """
                { "customerId": %d, "payments": [ { "method": "CASH", "amount": 9.00 } ] }
                """.formatted(picked.getId());
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.customerId", is(picked.getId().intValue())))
                .andExpect(jsonPath("$.customerName", is("Picked At Payment")));

        mockMvc.perform(get("/api/pos/sales/{id}", order101))
                .andExpect(jsonPath("$.status", is("PAID")))
                .andExpect(jsonPath("$.customerId", is(picked.getId().intValue())));
        mockMvc.perform(get("/api/pos/sales/{id}", order102))
                .andExpect(jsonPath("$.status", is("PAID")))
                .andExpect(jsonPath("$.customerId", is(picked.getId().intValue())));
    }

    /**
     * The other side of the button being optional: when the cashier picks
     * nobody, the POS sends the bill's own customer (the first ticket's), and
     * that customer ends up on every ticket — the behaviour Pay Bill has
     * always had.
     */
    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void payingTheBill_withoutPickingAnyone_putsTheFirstTicketsCustomerOnEveryTicket() throws Exception {
        Customer first = newCustomer("First Ticket Customer");
        Customer second = newCustomer("Second Ticket Customer");
        long order101 = submitWaiterOrder(coffee, 2, "round-default-1");
        long order102 = submitWaiterOrder(cake, 1, "round-default-2");
        accept(order101);
        accept(order102);
        attachCustomer(order101, first);
        attachCustomer(order102, second);
        long sessionId = activeSessionId();

        String payBody = """
                { "customerId": %d, "payments": [ { "method": "CASH", "amount": 9.00 } ] }
                """.formatted(first.getId());
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.customerId", is(first.getId().intValue())));

        mockMvc.perform(get("/api/pos/sales/{id}", order101))
                .andExpect(jsonPath("$.customerId", is(first.getId().intValue())));
        mockMvc.perform(get("/api/pos/sales/{id}", order102))
                .andExpect(jsonPath("$.customerId", is(first.getId().intValue())));
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void payingTheBill_withAnUnknownCustomer_isRejected_andLeavesEveryTicketAsItWas() throws Exception {
        Customer first = newCustomer("First Ticket Customer");
        Customer second = newCustomer("Second Ticket Customer");
        long order101 = submitWaiterOrder(coffee, 2, "round-unknown-1");
        long order102 = submitWaiterOrder(cake, 1, "round-unknown-2");
        accept(order101);
        accept(order102);
        attachCustomer(order101, first);
        attachCustomer(order102, second);
        long sessionId = activeSessionId();

        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"customerId\": 999999999, \"payments\": [ { \"method\": \"CASH\", \"amount\": 9.00 } ] }"))
                .andExpect(status().isBadRequest());

        mockMvc.perform(get("/api/pos/dining-sessions/{id}", sessionId))
                .andExpect(jsonPath("$.status", is("OPEN")));
        mockMvc.perform(get("/api/pos/sales/{id}", order101))
                .andExpect(jsonPath("$.status", is("HOLD")))
                .andExpect(jsonPath("$.customerId", is(first.getId().intValue())));
        mockMvc.perform(get("/api/pos/sales/{id}", order102))
                .andExpect(jsonPath("$.status", is("HOLD")))
                .andExpect(jsonPath("$.customerId", is(second.getId().intValue())));
    }

    /**
     * "If the first ticket has no customer, take the second ticket's." The
     * bill's customer — what Pay Bill starts from and what "+ new ticket"
     * carries forward — is the first billable ticket that HAS one, so a
     * walk-in ticket at the front doesn't hide a customer further down.
     */
    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void whenTheFirstTicketHasNoCustomer_theBillsCustomerIsTheNextTicketsCustomer() throws Exception {
        Customer second = newCustomer("Second Ticket Customer");
        long order101 = submitWaiterOrder(coffee, 2, "round-skip-1"); // walk-in
        long order102 = submitWaiterOrder(cake, 1, "round-skip-2");
        accept(order101);
        accept(order102);
        attachCustomer(order102, second);

        mockMvc.perform(get("/api/pos/dining-sessions/active").param("tableId", String.valueOf(table.getId())))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.openBill.customerId", is(second.getId().intValue())))
                .andExpect(jsonPath("$.openBill.customerName", is("Second Ticket Customer")));

        // Paying with that customer (what the POS sends when nobody is picked
        // on the payment screen) puts them on the walk-in ticket too.
        long sessionId = activeSessionId();
        String payBody = """
                { "customerId": %d, "payments": [ { "method": "CASH", "amount": 9.00 } ] }
                """.formatted(second.getId());
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.customerId", is(second.getId().intValue())));
        mockMvc.perform(get("/api/pos/sales/{id}", order101))
                .andExpect(jsonPath("$.customerId", is(second.getId().intValue())));
    }

    /**
     * The "+ new ticket" example: ticket 1 walk-in, ticket 2 walk-in, ticket 3
     * gets a customer — from then on the table's customer is ticket 3's, so
     * ticket 4 (opened with "+") can default to them.
     */
    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void theTablesCustomerAppearsOnceAnyTicketGetsOne_soLaterTicketsCanFollowIt() throws Exception {
        Customer third = newCustomer("Third Ticket Customer");
        long order1 = submitWaiterOrder(coffee, 1, "round-follow-1");
        accept(order1);
        mockMvc.perform(get("/api/pos/dining-sessions/active").param("tableId", String.valueOf(table.getId())))
                .andExpect(jsonPath("$.openBill.customerId").doesNotExist());

        long order2 = submitWaiterOrder(coffee, 1, "round-follow-2");
        accept(order2);
        mockMvc.perform(get("/api/pos/dining-sessions/active").param("tableId", String.valueOf(table.getId())))
                .andExpect(jsonPath("$.openBill.customerId").doesNotExist());

        long order3 = submitWaiterOrder(cake, 1, "round-follow-3");
        accept(order3);
        attachCustomer(order3, third);
        mockMvc.perform(get("/api/pos/dining-sessions/active").param("tableId", String.valueOf(table.getId())))
                .andExpect(jsonPath("$.openBill.customerId", is(third.getId().intValue())));
    }

    // --- Loyalty when the cashier overrides the bill's customer at payment ---
    //
    // Points are earned and reward points spent only at the moment the bill is
    // paid (LoyaltyService#settlePoints, once per ticket), on whichever customer
    // each ticket has THEN. The override runs just before that, so the picked
    // customer gets all of it; the tickets' original customers earn and spend
    // nothing. Earn rate is set to 1 point per currency unit so the small test
    // amounts produce visible points.

    private void loyaltyOnWithEarnRateOfOne() {
        BusinessSettings settings = businessSettingsRepository.findFirstByOrderByIdAsc()
                .orElseGet(BusinessSettings::new);
        settings.setLoyaltyEnabled(true);
        settings.setLoyaltyEarnRate(1);
        settings.setLoyaltyMinRedeemPoints(0);
        businessSettingsRepository.saveAndFlush(settings);
    }

    private Customer customerWithPoints(String name, int points) {
        Customer customer = newCustomer(name);
        customer.setLoyaltyPoints(points);
        return customerRepository.saveAndFlush(customer);
    }

    private int pointsOf(Customer customer) {
        return customerRepository.findById(customer.getId()).orElseThrow().getLoyaltyPoints();
    }

    /** Table with two tickets — 5.00 and 4.00 — the first for [first], the second for [second]. */
    private long[] tableWithTwoTicketsOfDifferentCustomers(Customer first, Customer second, String round) throws Exception {
        long order101 = submitWaiterOrder(coffee, 2, round + "-1"); // 5.00
        long order102 = submitWaiterOrder(cake, 1, round + "-2"); // 4.00
        accept(order101);
        accept(order102);
        attachCustomer(order101, first);
        attachCustomer(order102, second);
        return new long[] {order101, order102};
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void overridingTheCustomer_givesTheWholeBillsPointsToThePickedCustomer_andToNobodyElse() throws Exception {
        loyaltyOnWithEarnRateOfOne();
        Customer first = customerWithPoints("First Ticket Customer", 100);
        Customer second = customerWithPoints("Second Ticket Customer", 200);
        Customer picked = customerWithPoints("Picked At Payment", 50);
        tableWithTwoTicketsOfDifferentCustomers(first, second, "round-earn");
        long sessionId = activeSessionId();

        String payBody = """
                { "customerId": %d, "payments": [ { "method": "CASH", "amount": 9.00 } ] }
                """.formatted(picked.getId());
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.pointsEarned", is(9)))
                .andExpect(jsonPath("$.customerId", is(picked.getId().intValue())))
                .andExpect(jsonPath("$.customerLoyaltyPoints", is(59)));

        assertEquals(59, pointsOf(picked), "the picked customer earns the whole bill: 50 + 5 + 4");
        assertEquals(100, pointsOf(first), "the first ticket's customer earns nothing and loses nothing");
        assertEquals(200, pointsOf(second), "the second ticket's customer earns nothing and loses nothing");
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void notPickingAnyone_givesThePointsToTheFirstTicketsCustomer_asBefore() throws Exception {
        loyaltyOnWithEarnRateOfOne();
        Customer first = customerWithPoints("First Ticket Customer", 100);
        Customer second = customerWithPoints("Second Ticket Customer", 200);
        tableWithTwoTicketsOfDifferentCustomers(first, second, "round-default-pts");
        long sessionId = activeSessionId();

        // What the POS sends when nobody is picked: the bill's own customer.
        String payBody = """
                { "customerId": %d, "payments": [ { "method": "CASH", "amount": 9.00 } ] }
                """.formatted(first.getId());
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.pointsEarned", is(9)));

        assertEquals(109, pointsOf(first));
        assertEquals(200, pointsOf(second), "the second ticket's customer earns nothing: their ticket moved to the first");
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void aRewardIsPaidForWithThePickedCustomersPoints_notTheTicketsCustomers() throws Exception {
        loyaltyOnWithEarnRateOfOne();
        Reward reward = new Reward();
        reward.setNameEn("Test Reward 2 off");
        reward.setPointsCost(20);
        reward.setDiscountType("FIXED");
        reward.setDiscountValue(new BigDecimal("2.00"));
        reward.setActive(true);
        reward = rewardRepository.saveAndFlush(reward);

        Customer first = customerWithPoints("First Ticket Customer", 5); // could not afford it
        Customer second = customerWithPoints("Second Ticket Customer", 200);
        Customer picked = customerWithPoints("Picked At Payment", 50);
        tableWithTwoTicketsOfDifferentCustomers(first, second, "round-reward");
        long sessionId = activeSessionId();

        // Bill 9.00 - 2.00 reward = 7.00 to pay.
        String payBody = """
                { "customerId": %d, "redeemedRewardId": %d, "payments": [ { "method": "CASH", "amount": 7.00 } ] }
                """.formatted(picked.getId(), reward.getId());
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.redeemedRewardName", is("Test Reward 2 off")))
                .andExpect(jsonPath("$.pointsRedeemed", is(20)))
                .andExpect(jsonPath("$.discountAmount", is(2.00)))
                .andExpect(jsonPath("$.grandTotal", is(7.00)))
                // 5.00 ticket carries the reward: (5 - 2) = 3 points + 4 points for the other.
                .andExpect(jsonPath("$.pointsEarned", is(7)));

        assertEquals(37, pointsOf(picked), "50 - 20 spent on the reward + 7 earned");
        assertEquals(5, pointsOf(first), "the first ticket's customer is not charged for the reward");
        assertEquals(200, pointsOf(second), "the second ticket's customer is not charged for the reward");
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void aRewardIsRejected_whenThePickedCustomerLacksThePoints_evenIfTheTicketsCustomersHaveThem() throws Exception {
        loyaltyOnWithEarnRateOfOne();
        Reward reward = new Reward();
        reward.setNameEn("Test Reward 2 off");
        reward.setPointsCost(20);
        reward.setDiscountType("FIXED");
        reward.setDiscountValue(new BigDecimal("2.00"));
        reward.setActive(true);
        reward = rewardRepository.saveAndFlush(reward);

        Customer first = customerWithPoints("First Ticket Customer", 500); // plenty
        Customer second = customerWithPoints("Second Ticket Customer", 500);
        Customer picked = customerWithPoints("Picked At Payment", 5); // not enough
        tableWithTwoTicketsOfDifferentCustomers(first, second, "round-reward-no");
        long sessionId = activeSessionId();

        String payBody = """
                { "customerId": %d, "redeemedRewardId": %d, "payments": [ { "method": "CASH", "amount": 7.00 } ] }
                """.formatted(picked.getId(), reward.getId());
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isBadRequest());

        assertEquals(5, pointsOf(picked));
        assertEquals(500, pointsOf(first));
        assertEquals(500, pointsOf(second));
    }

    // ── roles release: a loyalty reward is a discount and follows the discount rule ─────────────

    @org.springframework.beans.factory.annotation.Autowired private org.springframework.jdbc.core.JdbcTemplate policyJdbc;

    private Reward policyReward() {
        Reward reward = new Reward();
        reward.setNameEn("Policy Reward 2 off");
        reward.setPointsCost(20);
        reward.setDiscountType("FIXED");
        reward.setDiscountValue(new BigDecimal("2.00"));
        reward.setActive(true);
        return rewardRepository.saveAndFlush(reward);
    }

    private String rewardApproval() throws Exception {
        String body = mockMvc.perform(post("/api/approvals").contentType(MediaType.APPLICATION_JSON)
                        .content("{\"actionType\":\"DISCOUNT_OVER_LIMIT\",\"amount\":2.00,\"approverEmail\":\"manager@kaknnea.local\","
                                + "\"approverPassword\":\"Password123!\",\"reason\":\"reward\"}"))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return com.jayway.jsonpath.JsonPath.read(body, "$.token");
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW", "PERM_DISCOUNT_APPLY"})
    void aRewardOverTheDiscountLimitOnATableBillIsLoggedInAuditMode() throws Exception {
        policyJdbc.update("update system_settings set setting_value = 'AUDIT' where setting_key = 'security.enforcement_mode'");
        loyaltyOnWithEarnRateOfOne();
        Reward reward = policyReward();
        Customer first = customerWithPoints("First Ticket Customer", 5);
        Customer second = customerWithPoints("Second Ticket Customer", 200);
        Customer picked = customerWithPoints("Picked At Payment", 50);
        tableWithTwoTicketsOfDifferentCustomers(first, second, "policy-audit");
        long sessionId = activeSessionId();
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId).contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"customerId\": %d, \"redeemedRewardId\": %d, \"payments\": [ { \"method\": \"CASH\", \"amount\": 7.00 } ] }"
                                .formatted(picked.getId(), reward.getId())))
                .andExpect(status().isOk());
        assertEquals(1, policyJdbc.queryForObject("select count(*) from permission_violations where `rule` = 'DISCOUNT_OVER_LIMIT' "
                + "and mode = 'AUDIT' and detail like 'reward on a table bill%'", Integer.class));
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW", "PERM_DISCOUNT_APPLY"})
    void aRewardOverTheDiscountLimitOnATableBillNeedsApprovalInEnforceMode() throws Exception {
        policyJdbc.update("update system_settings set setting_value = 'ENFORCE' where setting_key = 'security.enforcement_mode'");
        loyaltyOnWithEarnRateOfOne();
        Reward reward = policyReward();
        Customer first = customerWithPoints("First Ticket Customer", 5);
        Customer second = customerWithPoints("Second Ticket Customer", 200);
        Customer picked = customerWithPoints("Picked At Payment", 50);
        tableWithTwoTicketsOfDifferentCustomers(first, second, "policy-enforce");
        long sessionId = activeSessionId();
        String pay = "{ \"customerId\": %d, \"redeemedRewardId\": %d, %s \"payments\": [ { \"method\": \"CASH\", \"amount\": 7.00 } ] }";
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId).contentType(MediaType.APPLICATION_JSON)
                        .content(pay.formatted(picked.getId(), reward.getId(), "")))
                .andExpect(status().isForbidden())
                .andExpect(jsonPath("$.code", is("APPROVAL_REQUIRED")));
        assertEquals(50, pointsOf(picked), "a refused reward spends no points");
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId).contentType(MediaType.APPLICATION_JSON)
                        .content(pay.formatted(picked.getId(), reward.getId(), "\"approvalTokens\": [\"" + rewardApproval() + "\"],")))
                .andExpect(status().isOk());
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW", "PERM_DISCOUNT_APPLY"})
    void aRewardOnASaleIsAlsoUnderTheDiscountRule() throws Exception {
        policyJdbc.update("update system_settings set setting_value = 'ENFORCE' where setting_key = 'security.enforcement_mode'");
        loyaltyOnWithEarnRateOfOne();
        Reward reward = policyReward();
        Customer customer = customerWithPoints("Reward Sale Customer", 100);
        Product p = coffee;
        String sale = "{ \"customerId\": %d, \"redeemedRewardId\": %d, %s \"lines\": [ { \"productId\": %d, \"quantity\": 1 } ] }";
        mockMvc.perform(post("/api/pos/sales").contentType(MediaType.APPLICATION_JSON)
                        .content(sale.formatted(customer.getId(), reward.getId(), "", p.getId())))
                .andExpect(status().isForbidden());
        mockMvc.perform(post("/api/pos/sales").contentType(MediaType.APPLICATION_JSON)
                        .content(sale.formatted(customer.getId(), reward.getId(), "\"approvalTokens\": [\"" + rewardApproval() + "\"],", p.getId())))
                .andExpect(status().isOk());
    }

}
