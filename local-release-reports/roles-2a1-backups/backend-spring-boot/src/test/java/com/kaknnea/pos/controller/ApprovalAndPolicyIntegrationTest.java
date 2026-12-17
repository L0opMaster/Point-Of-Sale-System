package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.UserRepository;
import java.math.BigDecimal;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.test.context.support.WithMockUser;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.transaction.annotation.Transactional;

/**
 * Manager approval tokens and the audit/enforce policy for void, refund, discount over limit, price override and cash
 * events. The acting user is the seeded cashier, who holds the till permissions but none of the approval rights.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
@WithMockUser(username = "cashier@kaknnea.local",
        authorities = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_DISCOUNT_APPLY", "PERM_CASH_EVENT", "PERM_SHIFT_OPEN"})
class ApprovalAndPolicyIntegrationTest {

    private static final String MANAGER = "manager@kaknnea.local";
    private static final String PASSWORD = "Password123!";

    @Autowired private MockMvc mockMvc;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private UserRepository userRepository;
    @Autowired private ShiftRepository shiftRepository;
    @Autowired private BusinessSettingsRepository businessSettingsRepository;

    private Category category;
    private Shift shift;

    @BeforeEach
    void setUp() {
        BusinessSettings settings = businessSettingsRepository.findFirstByOrderByIdAsc().orElseGet(BusinessSettings::new);
        if (settings.getId() == null) {
            settings.setBusinessName("Policy Shop");
            settings.setCurrency("USD");
            settings.setTaxRate(0);
        }
        settings.setTaxEnabled(false);
        settings.setRequireShiftForSales(true);
        settings.setLoyaltyEnabled(false);
        businessSettingsRepository.saveAndFlush(settings);
        category = new Category();
        category.setNameEn("Policy");
        category.setNameKm("Policy");
        category.setActive(true);
        category = categoryRepository.save(category);
        User cashier = userRepository.findByEmail("cashier@kaknnea.local").orElseThrow();
        shift = new Shift();
        shift.setOpenedBy(cashier);
        shift.setStatus("OPEN");
        shift.setOpeningCash(BigDecimal.ZERO);
        shift = shiftRepository.saveAndFlush(shift);
    }

    private void mode(String value) {
        jdbc.update("update system_settings set setting_value = ? where setting_key = 'security.enforcement_mode'", value);
    }

    private Product product(String price) {
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("POL-" + sfx);
        p.setBarcode("POLBC-" + sfx);
        p.setNameEn("Item " + sfx);
        p.setNameKm("Item");
        p.setPrice(new BigDecimal(price));
        p.setCost(new BigDecimal("40"));
        p.setTaxEnabled(false);
        p.setTaxRate(0);
        p.setActive(true);
        p.setSellable(true);
        p.setTrackInventory(false);
        p.setCategory(category);
        return productRepository.saveAndFlush(p);
    }

    private MvcResult createSale(String body) throws Exception {
        return mockMvc.perform(post("/api/pos/sales").contentType(MediaType.APPLICATION_JSON).content(body)).andReturn();
    }

    private long saleId(MvcResult r) throws Exception {
        return ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.id")).longValue();
    }

    private String line(Product p, String extra) {
        return "{ \"productId\": %d, \"quantity\": 1%s }".formatted(p.getId(), extra);
    }

    private int violations(String rule) {
        return jdbc.queryForObject("select count(*) from permission_violations where `rule` = ? and mode = 'AUDIT'", Integer.class, rule);
    }

    /** POST /api/approvals as the cashier with the manager's credentials. */
    private MvcResult approve(String action, Long target, String amount, String email, String password) throws Exception {
        String body = "{\"actionType\":\"%s\",\"targetId\":%s,\"amount\":%s,\"approverEmail\":\"%s\",\"approverPassword\":\"%s\",\"reason\":\"checked\"}"
                .formatted(action, target, amount, email, password);
        return mockMvc.perform(post("/api/approvals").contentType(MediaType.APPLICATION_JSON).content(body)).andReturn();
    }

    private String token(String action, Long target, String amount) throws Exception {
        MvcResult r = approve(action, target, amount, MANAGER, PASSWORD);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return JsonPath.read(r.getResponse().getContentAsString(), "$.token");
    }

    // ── the approval token itself ───────────────────────────────────────

    @Test
    void aManagerApprovalReturnsAOneTimeTokenAndRecordsTheApprover() throws Exception {
        MvcResult r = approve("VOID_SALE", 1L, "10", MANAGER, PASSWORD);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertNotNull(JsonPath.read(r.getResponse().getContentAsString(), "$.token"));
        assertEquals(1, jdbc.queryForObject("select count(*) from approval_tokens where action_type = 'VOID_SALE' "
                + "and approver_id = (select id from users where email = ?) and used_at is null", Integer.class, MANAGER));
        // only a hash is stored, never the token
        String token = JsonPath.read(r.getResponse().getContentAsString(), "$.token");
        assertEquals(0, jdbc.queryForObject("select count(*) from approval_tokens where token_hash = ?", Integer.class, token));
    }

    @Test
    void anApprovalIsRefusedForAWrongPasswordAnApproverWithoutTheRightAndSelfApproval() throws Exception {
        assertEquals(400, approve("VOID_SALE", 1L, "10", MANAGER, "wrong-password").getResponse().getStatus());
        // a cashier holds no VOID_SALE: cannot approve
        assertEquals(400, approve("VOID_SALE", 1L, "10", "accountant@kaknnea.local", PASSWORD).getResponse().getStatus());
        // approving yourself
        assertEquals(400, approve("VOID_SALE", 1L, "10", "cashier@kaknnea.local", PASSWORD).getResponse().getStatus());
        assertEquals(400, approve("NOT_AN_ACTION", 1L, "10", MANAGER, PASSWORD).getResponse().getStatus());
        assertEquals(0, jdbc.queryForObject("select count(*) from approval_tokens", Integer.class));
    }

    @Test
    void anInactiveApproverIsRefused() throws Exception {
        jdbc.update("update users set active = 0 where email = ?", MANAGER);
        assertEquals(400, approve("VOID_SALE", 1L, "10", MANAGER, PASSWORD).getResponse().getStatus());
    }

    // ── AUDIT mode (the default): violations are allowed and logged ────

    @Test
    void auditModeAllowsAnUnapprovedVoidButLogsIt() throws Exception {
        mode("AUDIT");
        long id = saleId(createSale("{ \"lines\": [" + line(product("20"), "") + "] }"));
        int s = mockMvc.perform(put("/api/pos/sales/{id}/void", id).contentType(MediaType.APPLICATION_JSON).content("{\"reason\":\"oops\"}"))
                .andReturn().getResponse().getStatus();
        assertEquals(200, s);
        assertEquals(1, jdbc.queryForObject("select count(*) from permission_violations where `rule` = 'VOID_WITHOUT_APPROVAL' "
                + "and sale_id = ? and user_email = 'cashier@kaknnea.local' and mode = 'AUDIT'", Integer.class, id));
    }

    @Test
    void auditModeLogsADiscountOverTheLimitButNotOneWithinIt() throws Exception {
        mode("AUDIT");
        Product p = product("100");
        assertEquals(200, createSale("{ \"lines\": [" + line(p, ", \"lineDiscount\": 10") + "] }").getResponse().getStatus());
        assertEquals(0, violations("DISCOUNT_OVER_LIMIT"));
        MvcResult over = createSale("{ \"lines\": [" + line(p, ", \"lineDiscount\": 50") + "] }");
        assertEquals(200, over.getResponse().getStatus());
        assertEquals(1, violations("DISCOUNT_OVER_LIMIT"));
        assertEquals(1, jdbc.queryForObject("select count(*) from permission_violations where `rule` = 'DISCOUNT_OVER_LIMIT' "
                + "and amount = 50.00 and mode = 'AUDIT'", Integer.class));
        // invoice discount counts too: 20% of a 100 subtotal
        assertEquals(200, createSale("{ \"invoiceDiscount\": 20, \"lines\": [" + line(p, "") + "] }").getResponse().getStatus());
        assertEquals(2, violations("DISCOUNT_OVER_LIMIT"));
    }

    @Test
    void auditModeLogsAPriceOverrideButASamePriceAndAZeroCatalogPriceAreNotOverrides() throws Exception {
        mode("AUDIT");
        Product priced = product("100");
        Product free = product("0");
        assertEquals(200, createSale("{ \"lines\": [" + line(priced, ", \"unitPrice\": 100") + "] }").getResponse().getStatus());
        assertEquals(200, createSale("{ \"lines\": [" + line(free, ", \"unitPrice\": 0") + "] }").getResponse().getStatus());
        assertEquals(0, violations("PRICE_OVERRIDE"));
        assertEquals(200, createSale("{ \"lines\": [" + line(priced, ", \"unitPrice\": 80") + "] }").getResponse().getStatus());
        assertEquals(1, violations("PRICE_OVERRIDE"));
        // typing 0 on a priced product is an override, not a free pass
        assertEquals(200, createSale("{ \"lines\": [" + line(priced, ", \"unitPrice\": 0") + "] }").getResponse().getStatus());
        assertEquals(2, violations("PRICE_OVERRIDE"));
    }

    @Test
    void auditModeLogsACashOutOverTheLimitAndAMissingReason() throws Exception {
        mode("AUDIT");
        String path = "/api/shifts/" + shift.getId() + "/cash-events";
        assertEquals(200, mockMvc.perform(post(path).contentType(MediaType.APPLICATION_JSON)
                .content("{\"type\":\"CASH_OUT\",\"amount\":5,\"reason\":\"change\"}")).andReturn().getResponse().getStatus());
        assertEquals(0, violations("CASH_OVER_LIMIT"));
        assertEquals(200, mockMvc.perform(post(path).contentType(MediaType.APPLICATION_JSON)
                .content("{\"type\":\"CASH_OUT\",\"amount\":100000,\"reason\":\"supplier\"}")).andReturn().getResponse().getStatus());
        assertEquals(1, violations("CASH_OVER_LIMIT"));
        assertEquals(200, mockMvc.perform(post(path).contentType(MediaType.APPLICATION_JSON)
                .content("{\"type\":\"CASH_IN\",\"amount\":5}")).andReturn().getResponse().getStatus());
        assertEquals(1, violations("CASH_EVENT_NO_REASON"));
    }

    // ── ENFORCE mode ────────────────────────────────────────────────────

    @Test
    void enforceModeRefusesAnUnapprovedVoidAndAcceptsOneApprovedByTheToken() throws Exception {
        mode("ENFORCE");
        MvcResult created = createSale("{ \"lines\": [" + line(product("20"), "") + "] }");
        long id = saleId(created);
        assertEquals(403, mockMvc.perform(put("/api/pos/sales/{id}/void", id).contentType(MediaType.APPLICATION_JSON)
                .content("{\"reason\":\"oops\"}")).andReturn().getResponse().getStatus());
        // a token for another sale, another action or another amount does not work
        assertEquals(403, voidWith(id, token("VOID_SALE", id + 1, "20")));
        assertEquals(403, voidWith(id, token("POS_REFUND", id, "20")));
        assertEquals(403, voidWith(id, token("VOID_SALE", id, "19")));
        String good = token("VOID_SALE", id, "20");
        assertEquals(200, voidWith(id, good));
        assertEquals(1, jdbc.queryForObject("select count(*) from approval_tokens where used_at is not null and action_type = 'VOID_SALE' "
                + "and target_id = ?", Integer.class, id));
    }

    private int voidWith(long id, String token) throws Exception {
        return mockMvc.perform(put("/api/pos/sales/{id}/void", id).contentType(MediaType.APPLICATION_JSON)
                .content("{\"reason\":\"approved\",\"approvalToken\":\"%s\"}".formatted(token))).andReturn().getResponse().getStatus();
    }

    @Test
    void aTokenWorksOnlyOnce() throws Exception {
        mode("ENFORCE");
        long first = saleId(createSale("{ \"lines\": [" + line(product("20"), "") + "] }"));
        long second = saleId(createSale("{ \"lines\": [" + line(product("20"), "") + "] }"));
        String t = token("VOID_SALE", first, "20");
        assertEquals(200, voidWith(first, t));
        assertEquals(403, voidWith(second, t));
    }

    @Test
    void anExpiredTokenIsRefused() throws Exception {
        mode("ENFORCE");
        long id = saleId(createSale("{ \"lines\": [" + line(product("20"), "") + "] }"));
        String t = token("VOID_SALE", id, "20");
        jdbc.update("update approval_tokens set expires_at = date_sub(now(), interval 1 minute)");
        assertEquals(403, voidWith(id, t));
    }

    @Test
    void enforceModeNeedsNoApprovalForAUserWhoHoldsTheRight() throws Exception {
        mode("ENFORCE");
        // the seeded manager holds VOID_SALE: authorities injected as that manager
        long id = saleId(createSale("{ \"lines\": [" + line(product("20"), "") + "] }"));
        int s = mockMvc.perform(put("/api/pos/sales/{id}/void", id).with(org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors
                        .user("manager@kaknnea.local").authorities(new org.springframework.security.core.authority.SimpleGrantedAuthority("PERM_POS_SALE"),
                                new org.springframework.security.core.authority.SimpleGrantedAuthority("PERM_VOID_SALE")))
                .contentType(MediaType.APPLICATION_JSON).content("{\"reason\":\"manager void\"}")).andReturn().getResponse().getStatus();
        assertEquals(200, s);
        assertEquals(0, violations("VOID_WITHOUT_APPROVAL"));
    }

    @Test
    void enforceModeRefusesADiscountOverTheLimitUnlessApproved() throws Exception {
        mode("ENFORCE");
        Product p = product("100");
        assertEquals(200, createSale("{ \"lines\": [" + line(p, ", \"lineDiscount\": 10") + "] }").getResponse().getStatus());
        assertEquals(403, createSale("{ \"lines\": [" + line(p, ", \"lineDiscount\": 50") + "] }").getResponse().getStatus());
        String t = token("DISCOUNT_OVER_LIMIT", null, "50");
        assertEquals(200, createSale("{ \"approvalTokens\": [\"%s\"], \"lines\": [".formatted(t) + line(p, ", \"lineDiscount\": 50") + "] }").getResponse().getStatus());
    }

    @Test
    void enforceModeRefusesAPriceOverrideUnlessApprovedOrPermitted() throws Exception {
        mode("ENFORCE");
        Product p = product("100");
        assertEquals(403, createSale("{ \"lines\": [" + line(p, ", \"unitPrice\": 80") + "] }").getResponse().getStatus());
        String t = token("PRICE_OVERRIDE", null, "20");
        assertEquals(200, createSale("{ \"approvalTokens\": [\"%s\"], \"lines\": [".formatted(t) + line(p, ", \"unitPrice\": 80") + "] }").getResponse().getStatus());
        // a holder of PRICE_OVERRIDE needs no token
        int s = mockMvc.perform(post("/api/pos/sales").with(org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors
                        .user("manager@kaknnea.local").authorities(new org.springframework.security.core.authority.SimpleGrantedAuthority("PERM_POS_SALE"),
                                new org.springframework.security.core.authority.SimpleGrantedAuthority("PERM_PRICE_OVERRIDE")))
                .contentType(MediaType.APPLICATION_JSON).content("{ \"lines\": [" + line(p, ", \"unitPrice\": 70") + "] }")).andReturn().getResponse().getStatus();
        assertEquals(200, s);
    }

    @Test
    void enforceModeRefusesAFreeItemOnAPricedProductAsAHundredPercentDiscount() throws Exception {
        mode("ENFORCE");
        Product p = product("100");
        assertEquals(403, createSale("{ \"lines\": [" + line(p, ", \"lineDiscount\": 100") + "] }").getResponse().getStatus());
        assertEquals(403, createSale("{ \"lines\": [" + line(p, ", \"unitPrice\": 0") + "] }").getResponse().getStatus());
        assertEquals(200, createSale("{ \"lines\": [" + line(product("0"), ", \"unitPrice\": 0") + "] }").getResponse().getStatus());
    }

    @Test
    void enforceModeNeedsApprovalForALargeCashOutAndAReasonForAnyCashEvent() throws Exception {
        mode("ENFORCE");
        String path = "/api/shifts/" + shift.getId() + "/cash-events";
        assertEquals(400, mockMvc.perform(post(path).contentType(MediaType.APPLICATION_JSON)
                .content("{\"type\":\"CASH_IN\",\"amount\":5}")).andReturn().getResponse().getStatus());
        assertEquals(200, mockMvc.perform(post(path).contentType(MediaType.APPLICATION_JSON)
                .content("{\"type\":\"CASH_IN\",\"amount\":5,\"reason\":\"float\"}")).andReturn().getResponse().getStatus());
        String big = "{\"type\":\"CASH_OUT\",\"amount\":100000,\"reason\":\"supplier\"%s}";
        assertEquals(403, mockMvc.perform(post(path).contentType(MediaType.APPLICATION_JSON).content(big.formatted(""))).andReturn().getResponse().getStatus());
        String t = token("CASH_EVENT_OVERLIMIT", shift.getId(), "100000");
        assertEquals(200, mockMvc.perform(post(path).contentType(MediaType.APPLICATION_JSON)
                .content(big.formatted(", \"approvalToken\":\"" + t + "\""))).andReturn().getResponse().getStatus());
        assertTrue(jdbc.queryForObject("select count(*) from approval_tokens where action_type = 'CASH_EVENT_OVERLIMIT' and used_at is not null", Integer.class) == 1);
    }

    // ── refund: a till user without POS_REFUND is refused in every mode ─

    @Test
    void aCashierWithoutTheRefundRightNeedsApprovalEvenInAuditMode() throws Exception {
        mode("AUDIT");
        Product p = product("20");
        long id = saleId(createSale("{ \"lines\": [" + line(p, "") + "] }"));
        assertEquals(200, mockMvc.perform(post("/api/pos/sales/{id}/pay", id).contentType(MediaType.APPLICATION_JSON)
                .content("{ \"payments\": [ { \"method\": \"CASH\", \"amount\": 20 } ] }")).andReturn().getResponse().getStatus());
        Number lineId = jdbc.queryForObject("select id from sale_lines where sale_id = ?", Number.class, id);
        String refund = "{ \"method\": \"CASH\", \"reason\": \"x\", \"lines\": [ { \"saleLineId\": %d, \"quantity\": 1 } ]%s }";
        assertEquals(403, mockMvc.perform(post("/api/pos/sales/{id}/refund", id).contentType(MediaType.APPLICATION_JSON)
                .content(refund.formatted(lineId.longValue(), ""))).andReturn().getResponse().getStatus());
        String t = token("POS_REFUND", id, "null");
        int ok = mockMvc.perform(post("/api/pos/sales/{id}/refund", id).contentType(MediaType.APPLICATION_JSON)
                .content(refund.formatted(lineId.longValue(), ", \"approvalToken\": \"" + t + "\""))).andReturn().getResponse().getStatus();
        assertEquals(200, ok);
        assertFalse(jdbc.queryForObject("select count(*) from approval_tokens where action_type = 'POS_REFUND' and used_at is not null", Integer.class) == 0);
    }
}
