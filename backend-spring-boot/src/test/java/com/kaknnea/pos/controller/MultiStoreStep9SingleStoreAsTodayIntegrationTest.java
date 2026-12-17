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
import com.kaknnea.pos.domain.Shift;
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
 * Multi-store step 9, ONE-STORE database: every document number has exactly today's format and sequence. Uses only the old APIs, so the
 * same class runs unchanged against the code as it was before Step 9 - the proof that a one-store shop sees no difference. (The shared test database holds exactly one committed store.)
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class MultiStoreStep9SingleStoreAsTodayIntegrationTest {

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

    @Autowired private com.kaknnea.pos.repository.ShiftRepository shifts;

    private long qr(String token, Product p) throws Exception {
        MvcResult order = mockMvc.perform(post("/api/public/qr/orders").contentType(MediaType.APPLICATION_JSON).content(
                "{ \"tableToken\": \"%s\", \"roundId\": \"%s\", \"items\": [ { \"productId\": %d, \"quantity\": 1 } ] }".formatted(token, UUID.randomUUID(), p.getId()))).andReturn();
        assertEquals(200, order.getResponse().getStatus(), order.getResponse().getContentAsString());
        return ((Number) JsonPath.read(order.getResponse().getContentAsString(), "$.saleId")).longValue();
    }

    @Test
    void documentNumbers_keepTodaysFormatAndSequence_inAuditAndEnforce() throws Exception {
        int year = java.time.Year.now().getValue();
        Product p = fx.product("Solo numbered", "2");
        jdbc.update("update products set track_inventory = 0 where id = ?", p.getId());
        em.clear();
        long table = ((Number) JsonPath.read(body(post("/api/tables").contentType(MediaType.APPLICATION_JSON)
                .content("{ \"tableNumber\": \"NUM-1\", \"capacity\": 2 }"), owner, OWNER), "$.id")).longValue();
        String token = JsonPath.read(body(post("/api/tables/{id}/qr-token", table), owner, OWNER), "$.qrToken");
        for (String m : List.of("AUDIT", "ENFORCE")) {
            mode(m);
            long sale = qr(token, p);
            em.flush();
            assertEquals(String.format("TKT-%d-%05d", year, sale), jdbc.queryForObject("select sale_number from sales where id = ?", String.class, sale), m);
        }
        // a bill: BILL-<year>-<session id>, the payment reference PAY-..., the receipt shows the stored ticket number
        em.flush();
        jdbc.update("update sales set acceptance_status = 'ACCEPTED' where table_id = ?", table);
        em.clear();
        Shift shift = new Shift();
        shift.setOpenedBy(cashier);
        shift.setStore(ctx.getBean(com.kaknnea.pos.repository.StoreRepository.class).findAll().get(0));
        shift.setStatus("OPEN");
        shift.setOpeningCash(BigDecimal.ZERO);
        shifts.saveAndFlush(shift);
        long session = ((Number) JsonPath.read(body(get("/api/pos/dining-sessions/active").param("tableId", String.valueOf(table)), owner, OWNER), "$.id")).longValue();
        String bill = body(post("/api/pos/dining-sessions/{id}/pay", session).contentType(MediaType.APPLICATION_JSON)
                .content("{ \"payments\": [ { \"method\": \"CASH\", \"amount\": 100 } ] }"), cashier, CASHIER);
        assertEquals(String.format("BILL-%d-%05d", year, session), JsonPath.read(bill, "$.billNumber"));
    }
}
