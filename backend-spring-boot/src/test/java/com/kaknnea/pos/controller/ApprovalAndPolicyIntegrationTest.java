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
    @Autowired private jakarta.persistence.EntityManager em;
    @Autowired private com.kaknnea.pos.repository.StoreRepository storeRepository;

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
        // the cases below are written in dollars: pin the currency and the V172 limit that goes with it (V172 itself is tested in
        // RolesMigrationsLegacyDataIntegrationTest)
        jdbc.update("update business_settings set currency = 'USD', cash_out_limit = 100.00");
        em.clear(); // the entity loaded above is stale after the direct update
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
        String refusal = mockMvc.perform(put("/api/pos/sales/{id}/void", id).contentType(MediaType.APPLICATION_JSON)
                .content("{\"reason\":\"oops\"}")).andReturn().getResponse().getContentAsString();
        // the 403 says exactly what to approve, so an app can ask for the token without guessing
        assertEquals("APPROVAL_REQUIRED", JsonPath.read(refusal, "$.code"));
        assertEquals("VOID_SALE", JsonPath.read(refusal, "$.actionType"));
        assertEquals((int) id, (int) JsonPath.read(refusal, "$.targetId"));
        assertEquals(20.0, ((Number) JsonPath.read(refusal, "$.amount")).doubleValue());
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

    @Test
    void aLargeCashOutApprovalIsLinkedToTheCashEvent_andTheReportJoinsOnIt() throws Exception {
        mode("ENFORCE");
        String path = "/api/shifts/" + shift.getId() + "/cash-events";
        String t = token("CASH_EVENT_OVERLIMIT", shift.getId(), "100000");
        var r = mockMvc.perform(post(path).contentType(MediaType.APPLICATION_JSON)
                .content("{\"type\":\"CASH_OUT\",\"amount\":100000,\"reason\":\"supplier\",\"approvalToken\":\"" + t + "\"}")).andReturn();
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        long eventId = ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.id")).longValue();
        assertEquals(eventId, jdbc.queryForObject("select cash_event_id from approval_tokens where used_at is not null "
                + "and action_type = 'CASH_EVENT_OVERLIMIT' and target_id = ?", Long.class, shift.getId()));
        // the approvals report finds the approver by the event id, not by shift and time
        String report = java.nio.file.Files.readString(java.nio.file.Path.of("../release-prep/roles_approvals_report_readonly.sql"));
        String a06 = java.util.Arrays.stream(report.split(";")).filter(s -> s.contains("'A06'")).findFirst().orElseThrow();
        // the statement may start with the comment lines of the section; the SELECT is what runs
        a06 = a06.substring(a06.indexOf("SELECT 'A06'")).replace("(NOW() - INTERVAL 30 DAY)", "(NOW() - INTERVAL 1 DAY)");
        var rows = jdbc.queryForList(a06);
        assertEquals(1, rows.stream().filter(row -> ((Number) row.get("amount")).longValue() == -100000L).count());
        assertEquals("manager@kaknnea.local", rows.stream().filter(row -> ((Number) row.get("amount")).longValue() == -100000L)
                .findFirst().orElseThrow().get("approver"));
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

    // ── roles release 2A.1 ─────────────────────────────────────────────────────

    private MvcResult createEstimate(String body) throws Exception {
        return mockMvc.perform(post("/api/pos/sales/estimates").contentType(MediaType.APPLICATION_JSON).content(body)).andReturn();
    }

    @Test
    void anEstimateFollowsThePriceAndDiscountRules_inBothModes() throws Exception {
        Product p = product("100");
        mode("AUDIT");
        assertEquals(200, createEstimate("{ \"lines\": [" + line(p, ", \"unitPrice\": 80, \"lineDiscount\": 50") + "] }").getResponse().getStatus());
        assertEquals(1, violations("PRICE_OVERRIDE"));
        assertEquals(1, violations("DISCOUNT_OVER_LIMIT"));
        mode("ENFORCE");
        assertEquals(403, createEstimate("{ \"lines\": [" + line(p, ", \"unitPrice\": 80") + "] }").getResponse().getStatus());
        assertEquals(403, createEstimate("{ \"lines\": [" + line(p, ", \"lineDiscount\": 50") + "] }").getResponse().getStatus());
        String t = token("DISCOUNT_OVER_LIMIT", null, "50");
        assertEquals(200, createEstimate("{ \"approvalTokens\": [\"%s\"], \"lines\": [".formatted(t) + line(p, ", \"lineDiscount\": 50") + "] }").getResponse().getStatus());
    }

    // receipts list ----------------------------------------------------------------

    private long sale(Product p, long shiftId, String cashierEmail) throws Exception {
        long id = saleId(createSale("{ \"lines\": [" + line(p, "") + "] }"));
        jdbc.update("update sales set shift_id = ?, cashier_id = (select id from users where email = ?) where id = ?", shiftId, cashierEmail, id);
        return id;
    }

    private java.util.List<Integer> listedIds(org.springframework.test.web.servlet.request.RequestPostProcessor who) throws Exception {
        String json = mockMvc.perform(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get("/api/pos/sales").with(who))
                .andReturn().getResponse().getContentAsString();
        return JsonPath.read(json, "$[*].id");
    }

    @Test
    void theReceiptListShowsACashierOnlyTheirStore_andManagersEverything() throws Exception {
        Product p = product("10");
        com.kaknnea.pos.domain.Store other = new com.kaknnea.pos.domain.Store();
        other.setName("Other store " + UUID.randomUUID().toString().substring(0, 6));
        other = storeRepository.saveAndFlush(other);
        long myStore = jdbc.queryForObject("select id from stores order by id limit 1", Long.class);
        long cashierId = userRepository.findByEmail("cashier@kaknnea.local").orElseThrow().getId();
        jdbc.update("insert into user_stores (user_id, store_id, active) values (?, ?, 1)", cashierId, myStore);
        jdbc.update("update shifts set store_id = ? where id = ?", myStore, shift.getId());
        Shift otherShift = new Shift();
        otherShift.setOpenedBy(userRepository.findByEmail("manager@kaknnea.local").orElseThrow());
        otherShift.setStatus("OPEN");
        otherShift.setOpeningCash(BigDecimal.ZERO);
        otherShift = shiftRepository.saveAndFlush(otherShift);
        jdbc.update("update shifts set store_id = ? where id = ?", other.getId(), otherShift.getId());

        long mine = sale(p, shift.getId(), "cashier@kaknnea.local");
        long theirs = sale(p, otherShift.getId(), "manager@kaknnea.local");
        em.flush();
        em.clear();
        var cashier = org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user("cashier@kaknnea.local")
                .authorities(new org.springframework.security.core.authority.SimpleGrantedAuthority("PERM_POS_SALE"));
        var manager = org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user("manager@kaknnea.local")
                .authorities(new org.springframework.security.core.authority.SimpleGrantedAuthority("PERM_POS_SALE"),
                        new org.springframework.security.core.authority.SimpleGrantedAuthority("PERM_REPORTS_VIEW"));

        // enforced from the first release: AUDIT mode hides the other store's receipts too, and logs it as an enforced rule
        mode("AUDIT");
        var ids = listedIds(cashier);
        assertTrue(ids.contains((int) mine));
        assertFalse(ids.contains((int) theirs), "AUDIT mode still hides another store's receipts");
        assertEquals(1, jdbc.queryForObject("select count(*) from permission_violations where `rule` = 'RECEIPT_LIST_OTHER_STORE' and mode = 'ENFORCE'", Integer.class));
        assertEquals(0, violations("RECEIPT_LIST_OTHER_STORE"), "never logged as a merely-audited violation");
        var all = listedIds(manager);
        assertTrue(all.contains((int) mine) && all.contains((int) theirs), "managers and above see every store");

        mode("ENFORCE");
        ids = listedIds(cashier);
        assertTrue(ids.contains((int) mine));
        assertFalse(ids.contains((int) theirs));
        assertTrue(listedIds(manager).contains((int) theirs));
    }

    @Test
    void aShopInRielGetsTheRielLimit_soNormalCashOutsDoNotAskForApproval() throws Exception {
        jdbc.update("update business_settings set currency = 'KHR', cash_out_limit = 400000.00");
        mode("ENFORCE");
        String path = "/api/shifts/" + shift.getId() + "/cash-events";
        String body = "{\"type\":\"CASH_OUT\",\"amount\":%d,\"reason\":\"supplier\"}";
        assertEquals(200, mockMvc.perform(post(path).contentType(MediaType.APPLICATION_JSON).content(body.formatted(100000))).andReturn().getResponse().getStatus(),
                "100000 riel is well under the 400000 riel limit");
        assertEquals(403, mockMvc.perform(post(path).contentType(MediaType.APPLICATION_JSON).content(body.formatted(500000))).andReturn().getResponse().getStatus(),
                "500000 riel is over it");
    }

    // limits are store settings -----------------------------------------------------

    @Test
    void theDiscountAndCashOutLimitsAreStoreSettings_inTheBusinessCurrency() throws Exception {
        var settingsAdmin = org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user("owner@kaknnea.local")
                .authorities(new org.springframework.security.core.authority.SimpleGrantedAuthority("PERM_SETTINGS_MANAGE"));
        String before = mockMvc.perform(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get("/api/settings/pos").with(settingsAdmin))
                .andReturn().getResponse().getContentAsString();
        assertEquals(10.0, ((Number) JsonPath.read(before, "$.discountLimitPercent")).doubleValue());
        String currency = JsonPath.read(before, "$.currency");
        // V172 seeds the cash-out limit by currency: KHR 400000, USD and anything else 100
        assertEquals("KHR".equalsIgnoreCase(currency.trim()) ? 400000.0 : 100.0, ((Number) JsonPath.read(before, "$.cashOutLimit")).doubleValue());
        assertEquals(jdbc.queryForObject("select currency from business_settings order by id limit 1", String.class), currency);

        assertEquals(200, mockMvc.perform(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put("/api/settings/pos").with(settingsAdmin)
                .contentType(MediaType.APPLICATION_JSON).content("{\"discountLimitPercent\":5,\"cashOutLimit\":50}")).andReturn().getResponse().getStatus());
        assertEquals(400, mockMvc.perform(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put("/api/settings/pos").with(settingsAdmin)
                .contentType(MediaType.APPLICATION_JSON).content("{\"discountLimitPercent\":150}")).andReturn().getResponse().getStatus());

        mode("AUDIT");
        Product p = product("100");
        // 8% is within the old limit (10) and over the new one (5)
        assertEquals(200, createSale("{ \"lines\": [" + line(p, ", \"lineDiscount\": 8") + "] }").getResponse().getStatus());
        assertEquals(1, violations("DISCOUNT_OVER_LIMIT"));
        String path = "/api/shifts/" + shift.getId() + "/cash-events";
        assertEquals(200, mockMvc.perform(post(path).contentType(MediaType.APPLICATION_JSON)
                .content("{\"type\":\"CASH_OUT\",\"amount\":60,\"reason\":\"x\"}")).andReturn().getResponse().getStatus());
        assertEquals(1, violations("CASH_OVER_LIMIT"));
    }

}
