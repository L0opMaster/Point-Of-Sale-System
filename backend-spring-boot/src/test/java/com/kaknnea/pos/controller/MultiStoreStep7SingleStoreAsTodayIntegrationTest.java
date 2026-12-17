package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.exception.ApprovalRequiredException;
import com.kaknnea.pos.service.PolicyGate;
import com.kaknnea.pos.service.SecurityPolicyService;
import java.math.BigDecimal;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.annotation.Transactional;

/**
 * Multi-store step 7, ONE-STORE database, the behaviour a shop had BEFORE per-store settings: uses only the old APIs (/api/auth/me,
 * /api/settings/business, the receipt, the discount rule), so the same class runs unchanged against the original code - the proof that
 * a shop that never sets a store value sees no difference. (The shared test database holds exactly one committed store.)
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class MultiStoreStep7SingleStoreAsTodayIntegrationTest {

    private static final String[] CASHIER = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_DISCOUNT_APPLY"};
    private static final String[] OWNER = {"ROLE_OWNER", "PERM_POS_SALE", "PERM_SETTINGS_MANAGE", "PERM_REPORTS_VIEW", "PERM_TABLE_MANAGE", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private jakarta.persistence.EntityManager em;
    @Autowired private SecurityPolicyService policy;
    @Autowired private PolicyGate gate;

    private Phase1Fixtures fx;
    private User cashier;
    private User owner;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        assertEquals(1, ctx.getBean(com.kaknnea.pos.repository.StoreRepository.class).findAll().size(), "needs a one-store database");
        cashier = fx.user("s7one-cashier");
        owner = fx.user("s7one-owner");
        jdbc.update("update business_settings set discount_limit_percent = 8, cash_out_limit = 70, refund_approval_limit = 40, "
                + "business_name = 'Solo Cafe', address = 'Solo street', phone = '099', receipt_footer = 'Solo thanks'");
        em.clear();
        SecurityContextHolder.clearContext();
    }

    @AfterEach
    void clear() {
        SecurityContextHolder.clearContext();
    }

    private String body(MockHttpServletRequestBuilder b, User who, String... authorities) throws Exception {
        MvcResult r = mockMvc.perform(b.with(Phase1Fixtures.as(who, authorities))).andReturn();
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return r.getResponse().getContentAsString();
    }

    private void mode(String m) {
        jdbc.update("update system_settings set setting_value = ? where setting_key = 'security.enforcement_mode'", m);
    }

    @Test
    void authMe_returnsTheCompanyLimits_inAuditAndEnforce() throws Exception {
        for (String m : List.of("AUDIT", "ENFORCE")) {
            mode(m);
            String me = body(get("/api/auth/me"), cashier, CASHIER);
            assertEquals(0, new BigDecimal("8").compareTo(new BigDecimal(JsonPath.read(me, "$.discountLimitPercent").toString())), m);
            assertEquals(0, new BigDecimal("70").compareTo(new BigDecimal(JsonPath.read(me, "$.cashEventLimit").toString())), m);
            assertEquals(0, new BigDecimal("40").compareTo(new BigDecimal(JsonPath.read(me, "$.refundApprovalLimit").toString())), m);
        }
    }

    @Test
    void theDiscountRule_usesTheCompanyLimit() {
        mode("ENFORCE");
        Phase1Fixtures.signInAs(cashier, CASHIER);
        gate.requireDiscount(new BigDecimal("8"), new BigDecimal("100"), null, null, null, "test"); // exactly the limit: fine
        assertThrows(ApprovalRequiredException.class,
                () -> gate.requireDiscount(new BigDecimal("9"), new BigDecimal("100"), null, null, null, "test"));
        assertEquals(0, new BigDecimal("8").compareTo(policy.discountLimitPercent()));
    }

    @Test
    void theBusinessInfoAndTheReceipt_carryTheCompanyHeaderAndFooter() throws Exception {
        String business = body(get("/api/settings/business"), cashier, CASHIER);
        assertEquals("Solo Cafe", JsonPath.read(business, "$.businessName"));
        assertEquals("Solo street", JsonPath.read(business, "$.address"));
        assertEquals("Solo thanks", JsonPath.read(business, "$.receiptFooter"));

        long table = ((Number) JsonPath.read(body(post("/api/tables").contentType(MediaType.APPLICATION_JSON)
                .content("{ \"tableNumber\": \"SOLO-1\", \"capacity\": 2 }"), owner, OWNER), "$.id")).longValue();
        String token = JsonPath.read(body(post("/api/tables/{id}/qr-token", table), owner, OWNER), "$.qrToken");
        Product p = fx.product("Solo item", "2");
        jdbc.update("update products set track_inventory = 0 where id = ?", p.getId());
        em.clear();
        MvcResult order = mockMvc.perform(post("/api/public/qr/orders").contentType(MediaType.APPLICATION_JSON).content(
                "{ \"tableToken\": \"%s\", \"roundId\": \"%s\", \"items\": [ { \"productId\": %d, \"quantity\": 1 } ] }".formatted(token, UUID.randomUUID(), p.getId()))).andReturn();
        assertEquals(200, order.getResponse().getStatus(), order.getResponse().getContentAsString());
        long sale = ((Number) JsonPath.read(order.getResponse().getContentAsString(), "$.saleId")).longValue();
        String receipt = body(get("/api/pos/sales/{id}/receipt", sale), owner, OWNER);
        assertEquals("Solo Cafe", JsonPath.read(receipt, "$.businessName"));
        assertEquals("Solo street", JsonPath.read(receipt, "$.address"));
        assertEquals("099", JsonPath.read(receipt, "$.phone"));
        assertEquals("Solo thanks", JsonPath.read(receipt, "$.footer"));
    }
}
