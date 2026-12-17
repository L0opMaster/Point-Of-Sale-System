package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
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
import java.util.Arrays;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * The POS rules (void, restore, discount over the limit, price override, approval) end to end for a caller who holds ONLY the new
 * granular permissions, ONLY the legacy ones, or neither. The acting user is the seeded cashier (who owns the open shift); the
 * authorities differ per request.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class PosNewPermissionsPolicyIntegrationTest {

    private static final String PASSWORD = "Password123!";

    @Autowired private MockMvc mockMvc;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private UserRepository userRepository;
    @Autowired private ShiftRepository shiftRepository;
    @Autowired private BusinessSettingsRepository businessSettingsRepository;
    @Autowired private PasswordEncoder passwordEncoder;
    @Autowired private jakarta.persistence.EntityManager em;

    private Category category;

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
        jdbc.update("update business_settings set currency = 'USD', cash_out_limit = 100.00");
        em.clear();
        category = new Category();
        category.setNameEn("PosNew");
        category.setNameKm("PosNew");
        category.setActive(true);
        category = categoryRepository.save(category);
        User cashier = userRepository.findByEmail("cashier@kaknnea.local").orElseThrow();
        Shift shift = new Shift();
        shift.setOpenedBy(cashier);
        shift.setStatus("OPEN");
        shift.setOpeningCash(BigDecimal.ZERO);
        shiftRepository.saveAndFlush(shift);
    }

    private void mode(String value) {
        jdbc.update("update system_settings set setting_value = ? where setting_key = 'security.enforcement_mode'", value);
    }

    /** The seeded cashier, holding exactly these permissions this time. */
    private static RequestPostProcessor as(String... permissions) {
        return user("cashier@kaknnea.local")
                .authorities(Arrays.stream(permissions).map(p -> new SimpleGrantedAuthority("PERM_" + p)).toList());
    }

    private static final String[] SELLER = {"POS_REGISTER_SELL", "POS_RECEIPTS_VIEW"};

    private Product product(String price) {
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("PN-" + sfx);
        p.setBarcode("PNBC-" + sfx);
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

    private MvcResult sale(RequestPostProcessor who, Product p, String lineExtra) throws Exception {
        return mockMvc.perform(post("/api/pos/sales").with(who).contentType(MediaType.APPLICATION_JSON)
                .content("{ \"lines\": [ { \"productId\": %d, \"quantity\": 1%s } ] }".formatted(p.getId(), lineExtra))).andReturn();
    }

    private long plainSale(String price) throws Exception {
        MvcResult r = sale(as("POS_SALE", "POS_REGISTER_SELL"), product(price), "");
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.id")).longValue();
    }

    private MvcResult voidIt(long id, RequestPostProcessor who) throws Exception {
        return mockMvc.perform(put("/api/pos/sales/{id}/void", id).with(who).contentType(MediaType.APPLICATION_JSON)
                .content("{\"reason\":\"test\"}")).andReturn();
    }

    private int violations(String rule) {
        return jdbc.queryForObject("select count(*) from permission_violations where `rule` = ?", Integer.class, rule);
    }

    private static String code(MvcResult r) throws Exception {
        return JsonPath.read(r.getResponse().getContentAsString(), "$.code");
    }

    private static String action(MvcResult r) throws Exception {
        return JsonPath.read(r.getResponse().getContentAsString(), "$.actionType");
    }

    // ── void ────────────────────────────────────────────────────────────

    @Test
    void enforce_aVoidNeedsTheNewRightTheLegacyRightOrAToken_nothingElseWillDo() throws Exception {
        mode("ENFORCE");
        MvcResult none = voidIt(plainSale("20"), as("POS_RECEIPTS_VIEW"));
        assertEquals(403, none.getResponse().getStatus());
        assertEquals("APPROVAL_REQUIRED", code(none));
        assertEquals("VOID_SALE", action(none));
        assertEquals(200, voidIt(plainSale("20"), as("POS_RECEIPTS_VIEW", "POS_RECEIPTS_VOID")).getResponse().getStatus());
        assertEquals(200, voidIt(plainSale("20"), as("POS_SALE", "VOID_SALE")).getResponse().getStatus());
        // a refund or restore right is not a void right
        assertEquals(403, voidIt(plainSale("20"), as("POS_RECEIPTS_VIEW", "POS_RECEIPTS_REFUND", "POS_RECEIPTS_RESTORE")).getResponse().getStatus());
    }

    @Test
    void audit_aHolderOfTheNewRightLeavesNoViolation_aCallerWithoutOneIsLogged() throws Exception {
        mode("AUDIT");
        // (violations written in ENFORCE mode are durable - their own transaction - so count the change, not the total)
        int before = violations("VOID_WITHOUT_APPROVAL");
        assertEquals(200, voidIt(plainSale("20"), as("POS_RECEIPTS_VIEW", "POS_RECEIPTS_VOID")).getResponse().getStatus());
        assertEquals(before, violations("VOID_WITHOUT_APPROVAL"), "a holder of the new right leaves no violation");
        assertEquals(200, voidIt(plainSale("20"), as("POS_RECEIPTS_VIEW")).getResponse().getStatus());
        assertEquals(before + 1, violations("VOID_WITHOUT_APPROVAL"), "a caller without it is logged (AUDIT lets it through)");
    }

    // ── restore: always needs a manager (token or credentials); the approver needs the RESTORE right, not the void right ──

    private MvcResult restoreWith(long id, String body) throws Exception {
        return mockMvc.perform(post("/api/pos/sales/{id}/restore", id).with(as("POS_RECEIPTS_VIEW")).contentType(MediaType.APPLICATION_JSON)
                .content(body)).andReturn();
    }

    @Test
    void restoreNeedsAnApproverHoldingTheRestoreRight_theVoidRightIsNotEnough() throws Exception {
        mode("ENFORCE");
        long id = plainSale("20");
        assertEquals(200, voidIt(id, as("POS_RECEIPTS_VIEW", "POS_RECEIPTS_VOID")).getResponse().getStatus());
        // nobody approving at all
        assertEquals(400, restoreWith(id, "{}").getResponse().getStatus());
        // credentials of someone who may only VOID
        String voider = approver("POS_RECEIPTS_VOID");
        MvcResult wrong = restoreWith(id, "{\"managerEmail\":\"%s\",\"managerPassword\":\"%s\"}".formatted(voider, PASSWORD));
        assertEquals(400, wrong.getResponse().getStatus());
        // credentials of someone who holds the new restore right, or the legacy VOID_SALE
        String restorer = approver("POS_RECEIPTS_RESTORE");
        MvcResult ok = restoreWith(id, "{\"managerEmail\":\"%s\",\"managerPassword\":\"%s\"}".formatted(restorer, PASSWORD));
        assertEquals(200, ok.getResponse().getStatus(), ok.getResponse().getContentAsString());
    }

    @Test
    void restoreWithATokenFromAnApproverWhoHoldsOnlyTheNewRestoreRight() throws Exception {
        mode("ENFORCE");
        long id = plainSale("20");
        assertEquals(200, voidIt(id, as("POS_RECEIPTS_VIEW", "POS_RECEIPTS_VOID")).getResponse().getStatus());
        MvcResult issued = approve("RESTORE_SALE", id, "20", approver("POS_RECEIPTS_RESTORE"));
        assertEquals(200, issued.getResponse().getStatus(), issued.getResponse().getContentAsString());
        String token = JsonPath.read(issued.getResponse().getContentAsString(), "$.token");
        MvcResult ok = restoreWith(id, "{\"approvalToken\":\"%s\"}".formatted(token));
        assertEquals(200, ok.getResponse().getStatus(), ok.getResponse().getContentAsString());
    }

    @Test
    void restoreWithTheLegacyVoidSaleApproverStillWorks() throws Exception {
        mode("ENFORCE");
        long id = plainSale("20");
        assertEquals(200, voidIt(id, as("POS_SALE", "VOID_SALE")).getResponse().getStatus());
        String legacy = approver("VOID_SALE");
        MvcResult ok = restoreWith(id, "{\"managerEmail\":\"%s\",\"managerPassword\":\"%s\"}".formatted(legacy, PASSWORD));
        assertEquals(200, ok.getResponse().getStatus(), ok.getResponse().getContentAsString());
    }

    // ── discounts ───────────────────────────────────────────────────────

    @Test
    void enforce_discountTiers_forTheNewNames() throws Exception {
        mode("ENFORCE");
        Product p = product("100");
        String[] withDiscount = concat(SELLER, "POS_REGISTER_DISCOUNT");
        assertEquals(200, sale(as(withDiscount), p, ", \"lineDiscount\": 10").getResponse().getStatus(), "10 % is within the 10 % limit");
        MvcResult over = sale(as(withDiscount), p, ", \"lineDiscount\": 50");
        assertEquals(403, over.getResponse().getStatus());
        assertEquals("DISCOUNT_OVER_LIMIT", action(over));
        assertEquals(200, sale(as(concat(SELLER, "POS_REGISTER_DISCOUNT_OVER_LIMIT")), p, ", \"lineDiscount\": 50").getResponse().getStatus());
        // no discount right at all: even a small discount is refused
        assertEquals(403, sale(as(SELLER), p, ", \"lineDiscount\": 5").getResponse().getStatus());
        // the legacy names behave identically
        assertEquals(200, sale(as("POS_SALE", "DISCOUNT_APPLY"), p, ", \"lineDiscount\": 10").getResponse().getStatus());
        assertEquals(403, sale(as("POS_SALE", "DISCOUNT_APPLY"), p, ", \"lineDiscount\": 50").getResponse().getStatus());
        assertEquals(200, sale(as("POS_SALE", "DISCOUNT_OVER_LIMIT"), p, ", \"lineDiscount\": 50").getResponse().getStatus());
    }

    // ── price override ──────────────────────────────────────────────────

    @Test
    void enforce_priceOverride_forTheNewAndTheLegacyName() throws Exception {
        mode("ENFORCE");
        Product p = product("100");
        MvcResult refused = sale(as(SELLER), p, ", \"unitPrice\": 80");
        assertEquals(403, refused.getResponse().getStatus());
        assertEquals("PRICE_OVERRIDE", action(refused));
        assertEquals(200, sale(as(concat(SELLER, "POS_REGISTER_PRICE_OVERRIDE")), p, ", \"unitPrice\": 80").getResponse().getStatus());
        assertEquals(200, sale(as("POS_SALE", "PRICE_OVERRIDE"), p, ", \"unitPrice\": 80").getResponse().getStatus());
        // the catalog price itself is no override
        assertEquals(200, sale(as(SELLER), p, ", \"unitPrice\": 100").getResponse().getStatus());
    }

    // ── approvers holding only the new names ────────────────────────────────

    /** A real, active user whose ONLY permissions are the given ones (their own role), with a known password. */
    private String approver(String... permissions) {
        String email = "approver-" + UUID.randomUUID().toString().substring(0, 8) + "@pos-new.test";
        User u = new User();
        u.setEmail(email);
        u.setPasswordHash(passwordEncoder.encode(PASSWORD));
        u.setFullName("Approver");
        u.setActive(true);
        u = userRepository.saveAndFlush(u);
        String role = "TMP_APPROVER_" + UUID.randomUUID().toString().substring(0, 8);
        jdbc.update("insert into roles (name, description, active) values (?, 't', true)", role);
        jdbc.update("insert into user_roles (user_id, role_id) select ?, id from roles where name = ?", u.getId(), role);
        for (String p : permissions) {
            jdbc.update("insert into role_permissions (role_id, permission_id) select r.id, p.id from roles r, permissions p where r.name = ? and p.name = ?", role, p);
        }
        return email;
    }

    private MvcResult approve(String action, long target, String amount, String approverEmail) throws Exception {
        String body = "{\"actionType\":\"%s\",\"targetId\":%d,\"amount\":%s,\"approverEmail\":\"%s\",\"approverPassword\":\"%s\",\"reason\":\"checked\"}"
                .formatted(action, target, amount, approverEmail, PASSWORD);
        return mockMvc.perform(post("/api/approvals").with(as("POS_REGISTER_VIEW")).contentType(MediaType.APPLICATION_JSON).content(body)).andReturn();
    }

    @Test
    void anApproverWithOnlyTheNewVoidRightIssuesATokenThatLetsACashierVoid() throws Exception {
        mode("ENFORCE");
        String boss = approver("POS_RECEIPTS_VOID");
        long id = plainSale("20");
        MvcResult issued = approve("VOID_SALE", id, "20", boss);
        assertEquals(200, issued.getResponse().getStatus(), issued.getResponse().getContentAsString());
        String token = JsonPath.read(issued.getResponse().getContentAsString(), "$.token");
        assertNotNull(token);
        MvcResult used = mockMvc.perform(put("/api/pos/sales/{id}/void", id).with(as("POS_RECEIPTS_VIEW")).contentType(MediaType.APPLICATION_JSON)
                .content("{\"reason\":\"approved\",\"approvalToken\":\"%s\"}".formatted(token))).andReturn();
        assertEquals(200, used.getResponse().getStatus(), used.getResponse().getContentAsString());
        assertEquals(1, jdbc.queryForObject("select count(*) from approval_tokens where used_at is not null and action_type = 'VOID_SALE' and target_id = ?",
                Integer.class, id));
    }

    @Test
    void approvalsAreRefusedForAnApproverWhoHoldsANeighbouringRightOnly() throws Exception {
        long id = plainSale("20");
        // may void, may not restore / approve a refund / approve a discount
        String voider = approver("POS_RECEIPTS_VOID");
        assertEquals(400, approve("RESTORE_SALE", id, "20", voider).getResponse().getStatus());
        assertEquals(400, approve("POS_REFUND", id, "20", voider).getResponse().getStatus());
        // may refund (do), may not approve someone else's refund
        String refunder = approver("POS_RECEIPTS_REFUND");
        assertEquals(400, approve("POS_REFUND", id, "20", refunder).getResponse().getStatus());
        // may approve a refund
        String refundApprover = approver("POS_RECEIPTS_REFUND_APPROVE");
        assertEquals(200, approve("POS_REFUND", id, "20", refundApprover).getResponse().getStatus());
        // discount / price rights
        assertEquals(400, approve("DISCOUNT_OVER_LIMIT", id, "20", approver("POS_REGISTER_DISCOUNT")).getResponse().getStatus());
        assertEquals(200, approve("DISCOUNT_OVER_LIMIT", id, "20", approver("POS_REGISTER_DISCOUNT_OVER_LIMIT")).getResponse().getStatus());
        assertEquals(200, approve("PRICE_OVERRIDE", id, "20", approver("POS_REGISTER_PRICE_OVERRIDE")).getResponse().getStatus());
        // the legacy permission still approves
        assertEquals(200, approve("VOID_SALE", id, "20", approver("VOID_SALE")).getResponse().getStatus());
        assertEquals(200, approve("RESTORE_SALE", id, "20", approver("VOID_SALE")).getResponse().getStatus());
        assertEquals(200, approve("POS_REFUND", id, "20", approver("POS_REFUND")).getResponse().getStatus());
    }

    private static String[] concat(String[] a, String... b) {
        String[] out = Arrays.copyOf(a, a.length + b.length);
        System.arraycopy(b, 0, out, a.length, b.length);
        return out;
    }
}
