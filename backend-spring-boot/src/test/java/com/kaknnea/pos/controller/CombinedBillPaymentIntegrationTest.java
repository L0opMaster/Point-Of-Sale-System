package com.kaknnea.pos.controller;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.TableRepository;
import com.kaknnea.pos.repository.UserRepository;
import java.math.BigDecimal;
import java.util.List;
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
 * End-to-end: "Table 5, Table 6, and Table 8 each carry their own open bill
 * — the cashier selects all three and settles them with one combined
 * payment." Walks the real request path (`POST
 * /api/pos/dining-sessions/pay-combined`) the same way
 * {@link DiningSessionOpenBillIntegrationTest} walks the single-table one,
 * since this is exactly where a wiring mistake in the multi-table picker
 * (`GET /api/pos/dining-sessions/open`) or the combined settlement itself
 * would actually be caught.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class CombinedBillPaymentIntegrationTest {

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

    private RestaurantTable table5;
    private RestaurantTable table6;
    private RestaurantTable table8;
    private RestaurantTable table10;
    private Product coffee;
    private Product cake;

    private RestaurantTable newTable(String displayName) {
        RestaurantTable t = new RestaurantTable();
        t.setTableNumber("CBILL-T-" + UUID.randomUUID().toString().substring(0, 8));
        t.setDisplayName(displayName);
        t.setStatus("AVAILABLE");
        t.setIsActive(true);
        return tableRepository.save(t);
    }

    @BeforeEach
    void setUp() {
        table5 = newTable("Table 5");
        table6 = newTable("Table 6");
        table8 = newTable("Table 8");
        table10 = newTable("Table 10");

        Category category = new Category();
        category.setNameEn("Drinks");
        category.setNameKm("ភេសជ្ជៈ");
        category.setActive(true);
        category = categoryRepository.save(category);

        String suffix = UUID.randomUUID().toString().substring(0, 8);
        coffee = new Product();
        coffee.setSku("CBILL-SKU-A-" + suffix);
        coffee.setBarcode("CBILL-BC-A-" + suffix);
        coffee.setNameEn("Combined Bill Coffee " + suffix);
        coffee.setNameKm("កាហ្វេសាកល្បង");
        coffee.setPrice(new BigDecimal("2.50"));
        coffee.setCost(new BigDecimal("1.00"));
        coffee.setActive(true);
        coffee.setSellable(true);
        coffee.setCategory(category);
        coffee = productRepository.save(coffee);

        cake = new Product();
        cake.setSku("CBILL-SKU-B-" + suffix);
        cake.setBarcode("CBILL-BC-B-" + suffix);
        cake.setNameEn("Combined Bill Cake " + suffix);
        cake.setNameKm("នំសាកល្បង");
        cake.setPrice(new BigDecimal("4.00"));
        cake.setCost(new BigDecimal("1.50"));
        cake.setActive(true);
        cake.setSellable(true);
        cake.setCategory(category);
        cake = productRepository.save(cake);

        // SaleService#pay requires an OPEN shift for the acting cashier.
        User cashier = userRepository.findByEmail("cashier@kaknnea.local")
                .orElseThrow(() -> new IllegalStateException(
                        "Seeded cashier@kaknnea.local not found — is V2__seed.sql applied?"));
        Shift shift = new Shift();
        shift.setOpenedBy(cashier);
        shift.setStatus("OPEN");
        shift.setOpeningCash(BigDecimal.ZERO);
        shiftRepository.save(shift);
    }

    private long submitWaiterOrder(RestaurantTable table, Product product, int quantity, String roundId) throws Exception {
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

    private long activeSessionId(RestaurantTable table) throws Exception {
        String response = mockMvc.perform(get("/api/pos/dining-sessions/active").param("tableId", String.valueOf(table.getId())))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(response, "$.id")).longValue();
    }

    private String combinedPayBody(List<Long> sessionIds, String paymentsJson) {
        String ids = sessionIds.stream().map(String::valueOf).reduce((a, b) -> a + "," + b).orElse("");
        return "{ \"sessionIds\": [" + ids + "], \"payments\": [" + paymentsJson + "] }";
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void combinedPayment_settlesThreeTables_inOneReceiptThatIdentifiesEachTable() throws Exception {
        long t5order = submitWaiterOrder(table5, coffee, 2, "r1"); // 5.00
        long t6order = submitWaiterOrder(table6, cake, 1, "r2"); // 4.00
        long t8order1 = submitWaiterOrder(table8, coffee, 1, "r3"); // 2.50
        long t8order2 = submitWaiterOrder(table8, cake, 1, "r4"); // 4.00 -> table8 total 6.50
        accept(t5order);
        accept(t6order);
        accept(t8order1);
        accept(t8order2);

        long s5 = activeSessionId(table5);
        long s6 = activeSessionId(table6);
        long s8 = activeSessionId(table8);

        // Combined total: 5.00 + 4.00 + 6.50 = 15.50
        String payBody = combinedPayBody(List.of(s5, s6, s8), "{ \"method\": \"CASH\", \"amount\": 15.50 }");

        mockMvc.perform(post("/api/pos/dining-sessions/pay-combined")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.combinedBillNumber", notNullValue()))
                .andExpect(jsonPath("$.grandTotal", is(15.50)))
                .andExpect(jsonPath("$.amountPaid", is(15.50)))
                .andExpect(jsonPath("$.changeAmount", is(0.00)))
                .andExpect(jsonPath("$.tables", hasSize(3)))
                // Each table keeps its own clearly-identified section.
                .andExpect(jsonPath("$.tables[0].tableNumber", is(table5.getTableNumber())))
                .andExpect(jsonPath("$.tables[0].grandTotal", is(5.00)))
                .andExpect(jsonPath("$.tables[1].tableNumber", is(table6.getTableNumber())))
                .andExpect(jsonPath("$.tables[1].grandTotal", is(4.00)))
                .andExpect(jsonPath("$.tables[2].tableNumber", is(table8.getTableNumber())))
                .andExpect(jsonPath("$.tables[2].grandTotal", is(6.50)))
                .andExpect(jsonPath("$.tables[2].saleIds", containsInAnyOrder((int) t8order1, (int) t8order2)));

        // Every underlying order across all three tables is now PAID.
        for (long saleId : List.of(t5order, t6order, t8order1, t8order2)) {
            mockMvc.perform(get("/api/pos/sales/{id}", saleId)).andExpect(jsonPath("$.status", is("PAID")));
        }
        // Every session is closed independently — not merged into one.
        for (long sessionId : List.of(s5, s6, s8)) {
            mockMvc.perform(get("/api/pos/dining-sessions/{id}", sessionId))
                    .andExpect(jsonPath("$.status", is("CLOSED")));
        }
        // Every one of the three tables must be released back to AVAILABLE —
        // none of them may be left stuck OCCUPIED after a combined payment.
        for (RestaurantTable table : List.of(table5, table6, table8)) {
            assertEquals("AVAILABLE", tableRepository.findById(table.getId()).orElseThrow().getStatus(),
                    table.getTableNumber() + " must be released after the combined payment");
        }
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void combinedPayment_neverMergesTables_andLeavesUnselectedTablesOpen() throws Exception {
        long t5order = submitWaiterOrder(table5, coffee, 2, "r5"); // 5.00
        long t6order = submitWaiterOrder(table6, cake, 1, "r6"); // 4.00
        long t10order = submitWaiterOrder(table10, coffee, 1, "r7"); // 2.50 — deliberately NOT selected
        accept(t5order);
        accept(t6order);
        accept(t10order);

        long s5 = activeSessionId(table5);
        long s6 = activeSessionId(table6);
        long s10 = activeSessionId(table10);

        String payBody = combinedPayBody(List.of(s5, s6), "{ \"method\": \"CASH\", \"amount\": 9.00 }");
        mockMvc.perform(post("/api/pos/dining-sessions/pay-combined")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isOk());

        // Table 10 was never part of the selection — its session, order, and balance are untouched.
        mockMvc.perform(get("/api/pos/dining-sessions/{id}", s10))
                .andExpect(jsonPath("$.status", is("OPEN")))
                .andExpect(jsonPath("$.openBill.balanceDue", is(2.50)));
        mockMvc.perform(get("/api/pos/sales/{id}", t10order))
                .andExpect(jsonPath("$.status", is("HOLD")))
                .andExpect(jsonPath("$.paidAmount", is(0)));

        // Table 5/6 each still carry their own original order untouched by the other's presence in the combined payment.
        mockMvc.perform(get("/api/pos/sales/{id}", t5order))
                .andExpect(jsonPath("$.status", is("PAID")))
                .andExpect(jsonPath("$.paidAmount", is(5.00)));
        mockMvc.perform(get("/api/pos/sales/{id}", t6order))
                .andExpect(jsonPath("$.status", is("PAID")))
                .andExpect(jsonPath("$.paidAmount", is(4.00)));

        // The two paid tables are released; the untouched table stays occupied.
        assertEquals("AVAILABLE", tableRepository.findById(table5.getId()).orElseThrow().getStatus());
        assertEquals("AVAILABLE", tableRepository.findById(table6.getId()).orElseThrow().getStatus());
        assertEquals("OCCUPIED", tableRepository.findById(table10.getId()).orElseThrow().getStatus(),
                "table 10 was never part of the combined payment and must stay occupied");
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void combinedPayment_cannotPayTheSameSetOfBillsTwice() throws Exception {
        long t5order = submitWaiterOrder(table5, coffee, 1, "r8"); // 2.50
        long t6order = submitWaiterOrder(table6, coffee, 1, "r9"); // 2.50
        accept(t5order);
        accept(t6order);
        long s5 = activeSessionId(table5);
        long s6 = activeSessionId(table6);

        String payBody = combinedPayBody(List.of(s5, s6), "{ \"method\": \"CASH\", \"amount\": 5.00 }");
        mockMvc.perform(post("/api/pos/dining-sessions/pay-combined")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isOk());

        // Same two bills again — must be rejected outright, nothing double-charged.
        mockMvc.perform(post("/api/pos/dining-sessions/pay-combined")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message", containsString("already")));
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void combinedPayment_rejectsIfOneSelectedBillIsAlreadyClosed_andLeavesTheOthersUntouched() throws Exception {
        long t5order = submitWaiterOrder(table5, coffee, 1, "r10"); // 2.50
        long t6order = submitWaiterOrder(table6, coffee, 1, "r11"); // 2.50
        accept(t5order);
        accept(t6order);
        long s5 = activeSessionId(table5);
        long s6 = activeSessionId(table6);

        // Table 6 gets paid individually first (existing single-bill flow), closing its session.
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", s6)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"payments\": [ { \"method\": \"CASH\", \"amount\": 2.50 } ] }"))
                .andExpect(status().isOk());

        // A combined payment that still includes table 6 must fail entirely — table 5 must NOT get charged either.
        String payBody = combinedPayBody(List.of(s5, s6), "{ \"method\": \"CASH\", \"amount\": 5.00 }");
        mockMvc.perform(post("/api/pos/dining-sessions/pay-combined")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message", containsString("already")));

        mockMvc.perform(get("/api/pos/sales/{id}", t5order))
                .andExpect(jsonPath("$.status", is("HOLD")))
                .andExpect(jsonPath("$.paidAmount", is(0)));
        mockMvc.perform(get("/api/pos/dining-sessions/{id}", s5))
                .andExpect(jsonPath("$.status", is("OPEN")));
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void combinedPayment_rejectsDuplicateTableSelection() throws Exception {
        long t5order = submitWaiterOrder(table5, coffee, 1, "r12");
        accept(t5order);
        long s5 = activeSessionId(table5);

        String payBody = combinedPayBody(List.of(s5, s5), "{ \"method\": \"CASH\", \"amount\": 2.50 }");
        mockMvc.perform(post("/api/pos/dining-sessions/pay-combined")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isBadRequest());
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void combinedPayment_rejectsUnderpayment_leavingAllSelectedBillsOpen() throws Exception {
        long t5order = submitWaiterOrder(table5, coffee, 2, "r13"); // 5.00
        long t6order = submitWaiterOrder(table6, cake, 1, "r14"); // 4.00
        accept(t5order);
        accept(t6order);
        long s5 = activeSessionId(table5);
        long s6 = activeSessionId(table6);

        String payBody = combinedPayBody(List.of(s5, s6), "{ \"method\": \"CASH\", \"amount\": 8.00 }"); // short by 1.00
        mockMvc.perform(post("/api/pos/dining-sessions/pay-combined")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isBadRequest());

        mockMvc.perform(get("/api/pos/dining-sessions/{id}", s5)).andExpect(jsonPath("$.status", is("OPEN")));
        mockMvc.perform(get("/api/pos/dining-sessions/{id}", s6)).andExpect(jsonPath("$.status", is("OPEN")));
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void openBillsEndpoint_listsOnlyEligibleOpenBills_forThePicker() throws Exception {
        long t5order = submitWaiterOrder(table5, coffee, 1, "r15");
        long t6order = submitWaiterOrder(table6, coffee, 1, "r16");
        long t8order = submitWaiterOrder(table8, coffee, 1, "r17");
        accept(t5order);
        accept(t6order);
        accept(t8order);
        long s5 = activeSessionId(table5);
        long s6 = activeSessionId(table6);
        long s8 = activeSessionId(table8);

        // Table 6 gets paid off individually, so it must drop out of the "eligible to select" list.
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", s6)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"payments\": [ { \"method\": \"CASH\", \"amount\": 2.50 } ] }"))
                .andExpect(status().isOk());

        String response = mockMvc.perform(get("/api/pos/dining-sessions/open"))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        List<Integer> ids = JsonPath.read(response, "$[*].id");

        assertTrue(ids.contains((int) s5), "table 5's still-open bill must be listed as eligible");
        assertTrue(ids.contains((int) s8), "table 8's still-open bill must be listed as eligible");
        assertFalse(ids.contains((int) s6), "table 6's already-paid bill must not be offered for selection");
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void combinedPayment_splitAcrossPaymentMethods_stillReusesExistingPaymentMethods() throws Exception {
        long t5order = submitWaiterOrder(table5, coffee, 2, "r18"); // 5.00
        long t6order = submitWaiterOrder(table6, cake, 1, "r19"); // 4.00
        long t8order = submitWaiterOrder(table8, coffee, 1, "r20"); // 2.50
        accept(t5order);
        accept(t6order);
        accept(t8order);
        long s5 = activeSessionId(table5);
        long s6 = activeSessionId(table6);
        long s8 = activeSessionId(table8);

        // Combined total 11.50, tendered as cash + card.
        String payBody = combinedPayBody(List.of(s5, s6, s8),
                "{ \"method\": \"CASH\", \"amount\": 7.50 }, { \"method\": \"CARD\", \"amount\": 4.00 }");
        mockMvc.perform(post("/api/pos/dining-sessions/pay-combined")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.grandTotal", is(11.50)))
                .andExpect(jsonPath("$.payments", hasSize(2)))
                .andExpect(jsonPath("$.payments[0].method", is("CASH")))
                .andExpect(jsonPath("$.payments[1].method", is("CARD")));

        for (long saleId : List.of(t5order, t6order, t8order)) {
            mockMvc.perform(get("/api/pos/sales/{id}", saleId)).andExpect(jsonPath("$.status", is("PAID")));
        }
    }

    /**
     * Regression test for the bug where a combined payment's printed
     * `combinedBillNumber` (e.g. "CBILL-2026-00048") was never actually
     * saved anywhere: staff could never look it up again, and the Receipts
     * screen showed the two tables as two unrelated "BILL-..." rows instead
     * of the one bill the guest actually paid together. Verifies both that
     * every underlying sale now carries the SAME combinedBillNumber the
     * receipt printed, and that `GET /sales/combined-bill/{number}` can
     * reconstruct the exact combined view (grouped back out by table) from
     * it afterward — while each table's own `billNumber` (used by `GET
     * /sales/bill/{billNumber}`) still works independently, unchanged.
     */
    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void combinedPayment_combinedBillNumberIsPersisted_andLookupReconstructsBothTables() throws Exception {
        long t5order = submitWaiterOrder(table5, coffee, 2, "r21"); // 5.00
        long t6order = submitWaiterOrder(table6, cake, 1, "r22"); // 4.00
        accept(t5order);
        accept(t6order);
        long s5 = activeSessionId(table5);
        long s6 = activeSessionId(table6);

        String payBody = combinedPayBody(List.of(s5, s6), "{ \"method\": \"CASH\", \"amount\": 9.00 }");
        String payResponse = mockMvc.perform(post("/api/pos/dining-sessions/pay-combined")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(payBody))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        String combinedBillNumber = JsonPath.read(payResponse, "$.combinedBillNumber");
        String table5BillNumber = JsonPath.read(payResponse, "$.tables[0].billNumber");
        String table6BillNumber = JsonPath.read(payResponse, "$.tables[1].billNumber");
        assertNotEquals(table5BillNumber, table6BillNumber,
                "each table must keep its own distinct billNumber even under one combined payment");

        // Every sale from BOTH tables was stamped with the one shared combinedBillNumber.
        for (long saleId : List.of(t5order, t6order)) {
            mockMvc.perform(get("/api/pos/sales/{id}", saleId))
                    .andExpect(jsonPath("$.combinedBillNumber", is(combinedBillNumber)));
        }
        mockMvc.perform(get("/api/pos/sales/{id}", t5order))
                .andExpect(jsonPath("$.billNumber", is(table5BillNumber)));
        mockMvc.perform(get("/api/pos/sales/{id}", t6order))
                .andExpect(jsonPath("$.billNumber", is(table6BillNumber)));

        // The printed combinedBillNumber is now actually searchable/re-viewable.
        mockMvc.perform(get("/api/pos/sales/combined-bill/{combinedBillNumber}", combinedBillNumber))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.billNumber", is(combinedBillNumber)))
                .andExpect(jsonPath("$.paymentType", is("PAID")))
                .andExpect(jsonPath("$.grandTotal", is(9.00)))
                .andExpect(jsonPath("$.saleIds", containsInAnyOrder((int) t5order, (int) t6order)))
                .andExpect(jsonPath("$.tableSections", hasSize(2)))
                .andExpect(jsonPath("$.tableSections[0].tableNumber", is(table5.getTableNumber())))
                .andExpect(jsonPath("$.tableSections[0].billNumber", is(table5BillNumber)))
                .andExpect(jsonPath("$.tableSections[0].grandTotal", is(5.00)))
                .andExpect(jsonPath("$.tableSections[1].tableNumber", is(table6.getTableNumber())))
                .andExpect(jsonPath("$.tableSections[1].billNumber", is(table6BillNumber)))
                .andExpect(jsonPath("$.tableSections[1].grandTotal", is(4.00)));

        // Each table's own billNumber lookup still works independently, unaffected —
        // and its BillDetailResponse has no tableSections (a single-table bill).
        mockMvc.perform(get("/api/pos/sales/bill/{billNumber}", table5BillNumber))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.grandTotal", is(5.00)))
                .andExpect(jsonPath("$.tableSections").doesNotExist());
    }
}
