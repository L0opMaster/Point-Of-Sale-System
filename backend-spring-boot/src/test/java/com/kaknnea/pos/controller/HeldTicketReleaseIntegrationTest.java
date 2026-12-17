package com.kaknnea.pos.controller;

import com.kaknnea.pos.testsupport.AsSeededRole;
import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.repository.AuditLogRepository;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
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

import static org.hamcrest.Matchers.is;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * End-to-end for the manager/admin "release a stuck IN_PROGRESS ticket"
 * recovery (see HeldTicketService#release): walks the real request path
 * (real Spring context, real DB, real Spring Security filter chain)
 * because permission enforcement — the one thing this feature must get
 * right — only actually runs through {@code @PreAuthorize}, which a
 * service-layer unit test bypasses entirely. HeldTicketServiceTest already
 * covers the release() method's own logic in isolation (status guards,
 * audit payload shape, retry safety); this test only covers what that one
 * structurally can't: who is and isn't allowed to call the endpoint, and
 * that a real round trip through it leaves the ticket and its audit trail
 * exactly as expected.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class HeldTicketReleaseIntegrationTest {

    @Autowired
    private MockMvc mockMvc;
    @Autowired
    private CategoryRepository categoryRepository;
    @Autowired
    private ProductRepository productRepository;
    @Autowired
    private AuditLogRepository auditLogRepository;

    private Product product;

    @BeforeEach
    void setUp() {
        Category category = new Category();
        category.setNameEn("Drinks");
        category.setNameKm("ភេសជ្ជៈ");
        category.setActive(true);
        category = categoryRepository.save(category);

        String suffix = UUID.randomUUID().toString().substring(0, 8);
        product = new Product();
        product.setSku("RELEASE-SKU-" + suffix);
        product.setBarcode("RELEASE-BC-" + suffix);
        product.setNameEn("Release Test Coffee " + suffix);
        product.setNameKm("កាហ្វេសាកល្បង");
        product.setPrice(new BigDecimal("2.50"));
        product.setCost(new BigDecimal("1.00"));
        product.setActive(true);
        product.setSellable(true);
        product.setCategory(category);
        product = productRepository.save(product);
    }

    private String cartJson() {
        return """
                [ { "qty": 1, "unitPrice": 2.50, "product": { "id": %d, "price": 2.50 } } ]
                """.formatted(product.getId());
    }

    /** Hold a brand-new ticket, then resume it — exactly what the POS "Hold" then "Resume" buttons do. */
    private long holdThenResumeTicket() throws Exception {
        String holdBody = ("{ \"status\": \"open\", \"cart\": " + cartJson() + " }");
        String response = mockMvc.perform(post("/api/pos/open-tickets")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(holdBody))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("HOLD")))
                .andReturn().getResponse().getContentAsString();
        long ticketId = ((Number) JsonPath.read(response, "$.id")).longValue();

        // The frontend's restoreTicket() marks a resumed ticket IN_PROGRESS by
        // re-sending its own current cart with that status — see
        // held_ticket_provider.dart's doc comment on _inProgressStatus.
        String resumeBody = ("{ \"status\": \"in_progress\", \"cart\": " + cartJson() + " }");
        mockMvc.perform(patch("/api/pos/open-tickets/{id}", ticketId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(resumeBody))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("IN_PROGRESS")));

        return ticketId;
    }

    @Test
    @AsSeededRole(value = "MANAGER", username = "manager@kaknnea.local")
    void manager_canRelease_anInProgressTicket_backToHoldWithItemsIntact() throws Exception {
        long ticketId = holdThenResumeTicket();

        mockMvc.perform(post("/api/pos/open-tickets/{id}/release", ticketId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"reason\": \"Staff device disconnected\" }"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("HOLD")))
                .andExpect(jsonPath("$.items", org.hamcrest.Matchers.hasSize(1)))
                .andExpect(jsonPath("$.total", is(2.50)));

        boolean auditRowWritten = auditLogRepository.findTop500ByOrderByCreatedAtDesc().stream()
                .anyMatch(row -> "RELEASE_IN_PROGRESS_TICKET".equals(row.getAction())
                        && String.valueOf(ticketId).equals(row.getEntityId()));
        assertTrue(auditRowWritten, "release must write an AuditLog row for the ticket it released");
    }

    /**
     * A cashier is exactly the role that resumed the ticket in the first
     * place (and is allowed to create/patch/hold tickets generally — the
     * controller's class-level guard already lets CASHIER through) but must
     * NOT be able to force-release one: that's what makes this a manager
     * override rather than an ordinary ticket action.
     */
    @Test
    @AsSeededRole(value = "CASHIER", username = "cashier@kaknnea.local")
    void cashier_cannotRelease_anInProgressTicket() throws Exception {
        long ticketId = holdThenResumeTicket();

        mockMvc.perform(post("/api/pos/open-tickets/{id}/release", ticketId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{}"))
                .andExpect(status().isForbidden());

        // Rejected before any state change — still exactly where the cashier left it.
        mockMvc.perform(post("/api/pos/open-tickets/{id}/release", ticketId)
                        .with(org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors
                                .user("manager@kaknnea.local").authorities(java.util.Arrays.stream(com.kaknnea.pos.testsupport.TestAuthorities.expand("ROLE_MANAGER")).map(org.springframework.security.core.authority.SimpleGrantedAuthority::new).toList()))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("HOLD")));
    }
}
