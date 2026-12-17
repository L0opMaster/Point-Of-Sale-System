package com.kaknnea.pos.controller;

import com.kaknnea.pos.testsupport.AsSeededRole;
import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.service.HeldTicketService;
import java.math.BigDecimal;
import java.time.Duration;
import java.time.Instant;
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

import static org.hamcrest.Matchers.hasSize;
import static org.hamcrest.Matchers.is;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * End-to-end regression audit for the whole Held Ticket feature after the
 * three prior changes (restored-empty-ticket auto-void fix, manager manual
 * release, automatic stale-ticket recovery) — walks the real request path
 * (real Spring context, real DB, real Spring Security filter chain) for
 * every state-machine transition called out in that audit, rather than
 * inferring correctness from the separate unit tests already covering each
 * piece in isolation (HeldTicketServiceTest, HeldTicketReleaseIntegrationTest).
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class HeldTicketLifecycleRegressionTest {

    @Autowired
    private MockMvc mockMvc;
    @Autowired
    private CategoryRepository categoryRepository;
    @Autowired
    private ProductRepository productRepository;
    @Autowired
    private SaleRepository saleRepository;
    @Autowired
    private HeldTicketService heldTicketService;
    @Autowired
    private ShiftRepository shiftRepository;
    @Autowired
    private UserRepository userRepository;

    private Product coffee;
    private Product cake;

    @BeforeEach
    void setUp() {
        // SaleService#pay requires an OPEN shift for the acting cashier
        // (see resolveShiftForSaleProcessing) — same fixture
        // DiningSessionOpenBillIntegrationTest uses for the same reason.
        User cashier = userRepository.findByEmail("cashier@kaknnea.local")
                .orElseThrow(() -> new IllegalStateException(
                        "Seeded cashier@kaknnea.local not found — is V2__seed.sql applied?"));
        Shift shift = new Shift();
        shift.setOpenedBy(cashier);
        shift.setStatus("OPEN");
        shift.setOpeningCash(BigDecimal.ZERO);
        shiftRepository.save(shift);

        Category category = new Category();
        category.setNameEn("Drinks");
        category.setNameKm("ភេសជ្ជៈ");
        category.setActive(true);
        category = categoryRepository.save(category);

        String suffix = UUID.randomUUID().toString().substring(0, 8);
        coffee = new Product();
        coffee.setSku("REGRESSION-SKU-A-" + suffix);
        coffee.setBarcode("REGRESSION-BC-A-" + suffix);
        coffee.setNameEn("Regression Coffee " + suffix);
        coffee.setNameKm("កាហ្វេសាកល្បង");
        coffee.setPrice(new BigDecimal("2.50"));
        coffee.setCost(new BigDecimal("1.00"));
        coffee.setActive(true);
        coffee.setSellable(true);
        coffee.setCategory(category);
        coffee = productRepository.save(coffee);

        cake = new Product();
        cake.setSku("REGRESSION-SKU-B-" + suffix);
        cake.setBarcode("REGRESSION-BC-B-" + suffix);
        cake.setNameEn("Regression Cake " + suffix);
        cake.setNameKm("នំសាកល្បង");
        cake.setPrice(new BigDecimal("4.00"));
        cake.setCost(new BigDecimal("1.50"));
        cake.setActive(true);
        cake.setSellable(true);
        cake.setCategory(category);
        cake = productRepository.save(cake);
    }

    private String cartOf(Product product) {
        return """
                [ { "qty": 1, "unitPrice": %s, "product": { "id": %d, "price": %s } } ]
                """.formatted(product.getPrice(), product.getId(), product.getPrice());
    }

    private long holdNewTicket(Product product) throws Exception {
        String body = "{ \"status\": \"open\", \"cart\": " + cartOf(product) + " }";
        String response = mockMvc.perform(post("/api/pos/open-tickets")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("HOLD")))
                .andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(response, "$.id")).longValue();
    }

    // ── NEW -> HOLD -> RESUME -> IN_PROGRESS -> HOLD ────────────────────────

    @Test
    @AsSeededRole(value = "CASHIER", username = "cashier@kaknnea.local")
    void newTicket_hold_resume_inProgress_reHold() throws Exception {
        long ticketId = holdNewTicket(coffee);

        // RESUME: frontend's restoreTicket() re-sends the current cart with status in_progress.
        mockMvc.perform(patch("/api/pos/open-tickets/{id}", ticketId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"status\": \"in_progress\", \"cart\": " + cartOf(coffee) + " }"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("IN_PROGRESS")))
                .andExpect(jsonPath("$.items", hasSize(1)));

        // Re-HOLD from IN_PROGRESS: same generic upsert, status back to open.
        mockMvc.perform(patch("/api/pos/open-tickets/{id}", ticketId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"status\": \"open\", \"cart\": " + cartOf(coffee) + " }"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("HOLD")))
                .andExpect(jsonPath("$.items", hasSize(1)));
    }

    // ── IN_PROGRESS -> PAY -> PAID ───────────────────────────────────────────

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT"})
    void inProgress_pay_paid() throws Exception {
        long ticketId = holdNewTicket(coffee);
        mockMvc.perform(patch("/api/pos/open-tickets/{id}", ticketId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"status\": \"in_progress\", \"cart\": " + cartOf(coffee) + " }"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("IN_PROGRESS")));

        // Real Pay flow (payment_screen.dart): PUT the sale's lines, then POST /pay.
        String updateBody = """
                { "lines": [ { "productId": %d, "quantity": 1, "unitPrice": %s } ], "clientRef": "regression-pay-1" }
                """.formatted(coffee.getId(), coffee.getPrice());
        mockMvc.perform(put("/api/pos/sales/{id}", ticketId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(updateBody))
                .andExpect(status().isOk());

        mockMvc.perform(post("/api/pos/sales/{id}/pay", ticketId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"payments\": [ { \"method\": \"CASH\", \"amount\": " + coffee.getPrice() + " } ] }"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("PAID")));
    }

    // ── IN_PROGRESS -> CLEAR/CANCEL (put back on hold) -> HOLD ──────────────

    @Test
    @AsSeededRole(value = "CASHIER", username = "cashier@kaknnea.local")
    void inProgress_clear_backToHold_itemsIntact() throws Exception {
        long ticketId = holdNewTicket(coffee);
        mockMvc.perform(patch("/api/pos/open-tickets/{id}", ticketId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"status\": \"in_progress\", \"cart\": " + cartOf(coffee) + " }"))
                .andExpect(status().isOk());

        // "Clear" (cancelResume in the Flutter POS): re-upserts status=open, unchanged cart.
        mockMvc.perform(patch("/api/pos/open-tickets/{id}", ticketId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"status\": \"open\", \"cart\": " + cartOf(coffee) + " }"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("HOLD")))
                .andExpect(jsonPath("$.items", hasSize(1)));
    }

    // ── VOID -> RESTORE -> HOLD -> RESUME -> empty -> add item -> HOLD ──────

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT"})
    void void_restore_resumeWhileEmpty_thenAddItem_holdSucceeds() throws Exception {
        long ticketId = holdNewTicket(coffee);

        // VOID it via the auto-void path (deleting its last item), not the
        // explicit DELETE endpoint — softDelete() never touches lines, so a
        // ticket voided that way still has its original item and doesn't
        // reproduce the "restored ticket starts genuinely empty" scenario
        // the auto-void fix (upsert_doesNotAutoVoid_aTicketThatAlreadyHadZeroLines)
        // actually protects against.
        mockMvc.perform(patch("/api/pos/open-tickets/{id}", ticketId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"status\": \"open\", \"cart\": [] }"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("VOID")));
        assertEquals("VOID", saleRepository.findById(ticketId).orElseThrow().getStatus());
        assertTrue(saleRepository.findById(ticketId).orElseThrow().getLines().isEmpty(),
                "auto-void leaves the ticket genuinely empty — that's the premise of this whole scenario");

        // RESTORE (manager credential re-entry, per SaleService#restore).
        String restoreBody = """
                { "managerEmail": "manager@kaknnea.local", "managerPassword": "Password123!" }
                """;
        mockMvc.perform(post("/api/pos/sales/{id}/restore", ticketId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(restoreBody))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("HOLD")));

        // RESUME while still empty — the exact case the Bug #1 fix protects.
        mockMvc.perform(patch("/api/pos/open-tickets/{id}", ticketId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"status\": \"in_progress\", \"cart\": [] }"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("IN_PROGRESS")));
        assertEquals("IN_PROGRESS", saleRepository.findById(ticketId).orElseThrow().getStatus(),
                "must not have been silently re-voided by resuming with an empty cart");

        // Add an item, then Hold — must succeed normally.
        mockMvc.perform(patch("/api/pos/open-tickets/{id}", ticketId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"status\": \"open\", \"cart\": " + cartOf(coffee) + " }"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("HOLD")))
                .andExpect(jsonPath("$.items", hasSize(1)));
    }

    // ── Auto-void ────────────────────────────────────────────────────────────

    @Test
    @AsSeededRole(value = "CASHIER", username = "cashier@kaknnea.local")
    void hold_deletingTheLastItem_autoVoids() throws Exception {
        long ticketId = holdNewTicket(coffee);

        mockMvc.perform(patch("/api/pos/open-tickets/{id}", ticketId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"status\": \"open\", \"cart\": [] }"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("VOID")));
    }

    @Test
    @AsSeededRole(value = "CASHIER", username = "cashier@kaknnea.local")
    void hold_alreadyEmpty_reSaving_doesNotAutoVoid() throws Exception {
        // A ticket held with zero items in the first place (not the
        // NON-EMPTY -> EMPTY case above).
        String body = "{ \"status\": \"open\", \"cart\": [] }";
        String response = mockMvc.perform(post("/api/pos/open-tickets")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("HOLD")))
                .andReturn().getResponse().getContentAsString();
        long ticketId = ((Number) JsonPath.read(response, "$.id")).longValue();

        // Re-saving it (e.g. a resume) while still empty must not void it.
        mockMvc.perform(patch("/api/pos/open-tickets/{id}", ticketId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"status\": \"in_progress\", \"cart\": [] }"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("IN_PROGRESS")));
    }

    // ── Stale recovery ───────────────────────────────────────────────────────

    @Test
    @AsSeededRole(value = "CASHIER", username = "cashier@kaknnea.local")
    void staleRecovery_recentActivity_staysInProgress() throws Exception {
        long ticketId = holdNewTicket(coffee);
        mockMvc.perform(patch("/api/pos/open-tickets/{id}", ticketId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"status\": \"in_progress\", \"cart\": " + cartOf(coffee) + " }"))
                .andExpect(status().isOk());

        // lastActivityAt was just stamped by the resume above (real, current) — a
        // sweep with a normal timeout must not touch it.
        Instant cutoff = Instant.now().minus(Duration.ofMinutes(30));
        boolean released = heldTicketService.autoReleaseIfStillStale(ticketId, cutoff);

        assertFalse(released);
        assertEquals("IN_PROGRESS", saleRepository.findById(ticketId).orElseThrow().getStatus());
    }

    @Test
    @AsSeededRole(value = "CASHIER", username = "cashier@kaknnea.local")
    void staleRecovery_staleActivity_releasesToHold_itemsIntact() throws Exception {
        long ticketId = holdNewTicket(cake);
        mockMvc.perform(patch("/api/pos/open-tickets/{id}", ticketId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"status\": \"in_progress\", \"cart\": " + cartOf(cake) + " }"))
                .andExpect(status().isOk());

        // Backdate lastActivityAt directly, as if this ticket had genuinely
        // sat untouched for an hour — real repository, real row, not a mock.
        Sale sale = saleRepository.findById(ticketId).orElseThrow();
        sale.setLastActivityAt(Instant.now().minus(Duration.ofHours(1)));
        saleRepository.save(sale);

        Instant cutoff = Instant.now().minus(Duration.ofMinutes(30));
        boolean released = heldTicketService.autoReleaseIfStillStale(ticketId, cutoff);

        assertTrue(released);
        Sale after = saleRepository.findById(ticketId).orElseThrow();
        assertEquals("HOLD", after.getStatus());
        assertEquals(1, after.getLines().size(), "auto-release must preserve line items");

        mockMvc.perform(post("/api/pos/open-tickets/{id}/release", ticketId)
                        .with(org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors
                                .user("manager@kaknnea.local").authorities(java.util.Arrays.stream(com.kaknnea.pos.testsupport.TestAuthorities.expand("ROLE_MANAGER")).map(org.springframework.security.core.authority.SimpleGrantedAuthority::new).toList())))
                .andExpect(status().isBadRequest()); // already HOLD, not IN_PROGRESS — no double-release
    }
}
