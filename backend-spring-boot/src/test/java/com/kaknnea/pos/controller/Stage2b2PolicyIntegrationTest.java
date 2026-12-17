package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.UserRepository;
import java.math.BigDecimal;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.test.context.support.WithMockUser;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * Stage 2B.2: line discounts survive a hold (both field names), a completed sale paid with two methods is voided by one refund per
 * method, non-cash refunds always need a second POS_REFUND user, and the V174 defaults.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
@WithMockUser(username = "cashier@kaknnea.local",
        authorities = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_DISCOUNT_APPLY", "PERM_CASH_EVENT", "PERM_SHIFT_OPEN"})
class Stage2b2PolicyIntegrationTest {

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
        jdbc.update("update business_settings set currency = 'USD', cash_out_limit = 100.00, discount_limit_percent = 10.00, refund_approval_limit = 50.00");
        em.clear();
        category = new Category();
        category.setNameEn("Policy");
        category.setNameKm("Policy");
        category.setActive(true);
        category = categoryRepository.save(category);
        shift = openShiftFor("cashier@kaknnea.local");
        openShiftFor(MANAGER);
        openShiftFor("owner@kaknnea.local");
    }

    private Shift openShiftFor(String email) {
        Shift s = new Shift();
        s.setOpenedBy(userRepository.findByEmail(email).orElseThrow());
        s.setStatus("OPEN");
        s.setOpeningCash(BigDecimal.ZERO);
        return shiftRepository.saveAndFlush(s);
    }

    private void mode(String value) {
        jdbc.update("update system_settings set setting_value = ? where setting_key = 'security.enforcement_mode'", value);
    }

    private Product product(String price, boolean track) {
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("S22-" + sfx);
        p.setBarcode("S22BC-" + sfx);
        p.setNameEn("Item " + sfx);
        p.setNameKm("Item");
        p.setPrice(new BigDecimal(price));
        p.setCost(new BigDecimal("1"));
        p.setTaxEnabled(false);
        p.setTaxRate(0);
        p.setActive(true);
        p.setSellable(true);
        p.setTrackInventory(track);
        p.setCategory(category);
        return productRepository.saveAndFlush(p);
    }

    private static RequestPostProcessor as(String email, String... permissions) {
        return user(email).authorities(java.util.Arrays.stream(permissions).map(SimpleGrantedAuthority::new).toList());
    }

    private static RequestPostProcessor manager() {
        return as(MANAGER, "PERM_POS_SALE", "PERM_VOID_SALE", "PERM_POS_REFUND", "PERM_DISCOUNT_APPLY", "PERM_DISCOUNT_OVER_LIMIT");
    }

    private long userId(String email) {
        return jdbc.queryForObject("select id from users where email = ?", Long.class, email);
    }

    // ── 5: line discounts on a hold ─────────────────────────────────────────

    private long hold(String lineJson) throws Exception {
        String body = "{ \"status\": \"open\", \"cart\": [ " + lineJson + " ] }";
        MvcResult r = mockMvc.perform(post("/api/pos/open-tickets").with(manager()).contentType(MediaType.APPLICATION_JSON).content(body)).andReturn();
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.id")).longValue();
    }

    private BigDecimal storedLineDiscount(long ticketId) {
        em.flush();
        return jdbc.queryForObject("select coalesce(sum(line_discount), 0) from sale_lines where sale_id = ?", BigDecimal.class, ticketId);
    }

    @Test
    void whatTheAppsSendToday_discountAmountPerUnit_isStoredAndReadBack() throws Exception {
        Product p = product("10", false);
        // exactly the shape CartItem.toJson() produces: qty 2, a per-unit discountAmount of 1.50
        long id = hold("{ \"id\": \"i1\", \"qty\": 2, \"addedAt\": 1, \"discountAmount\": 1.5, \"product\": { \"id\": " + p.getId() + ", \"price\": 10 } }");
        assertEquals(0, new BigDecimal("3.00").compareTo(storedLineDiscount(id)), "1.50 per unit x 2 = 3.00 stored on the line");
        String json = mockMvc.perform(get("/api/pos/open-tickets/{id}", id).with(manager())).andReturn().getResponse().getContentAsString();
        assertEquals(1.5, ((Number) JsonPath.read(json, "$.items[0].discountAmount")).doubleValue(), "read back per unit, under the name the app reads");
        assertEquals(3.0, ((Number) JsonPath.read(json, "$.items[0].discount")).doubleValue(), "and as the line total");
        assertEquals(17.0, ((Number) JsonPath.read(json, "$.total")).doubleValue());
    }

    @Test
    void theServersOwnName_discountAsLineTotal_stillWorks() throws Exception {
        Product p = product("10", false);
        long id = hold("{ \"qty\": 2, \"discount\": 4, \"product\": { \"id\": " + p.getId() + ", \"price\": 10 } }");
        assertEquals(0, new BigDecimal("4.00").compareTo(storedLineDiscount(id)));
        String json = mockMvc.perform(get("/api/pos/open-tickets/{id}", id).with(manager())).andReturn().getResponse().getContentAsString();
        assertEquals(4.0, ((Number) JsonPath.read(json, "$.items[0].discount")).doubleValue());
        assertEquals(2.0, ((Number) JsonPath.read(json, "$.items[0].discountAmount")).doubleValue());
    }

    @Test
    void whenBothNamesArrive_theLineTotalWins() throws Exception {
        Product p = product("10", false);
        long id = hold("{ \"qty\": 2, \"discount\": 4, \"discountAmount\": 1.5, \"product\": { \"id\": " + p.getId() + ", \"price\": 10 } }");
        assertEquals(0, new BigDecimal("4.00").compareTo(storedLineDiscount(id)));
    }

    @Test
    void aLineDiscountHeldAndHeldAgainAsIs_isStillThere() throws Exception {
        Product p = product("10", false);
        String line = "{ \"qty\": 2, \"discountAmount\": 1.5, \"product\": { \"id\": " + p.getId() + ", \"price\": 10 } }";
        long id = hold(line);
        String again = "{ \"id\": " + id + ", \"status\": \"open\", \"cart\": [ " + line + " ] }";
        assertEquals(200, mockMvc.perform(post("/api/pos/open-tickets").with(manager()).contentType(MediaType.APPLICATION_JSON).content(again)).andReturn().getResponse().getStatus());
        assertEquals(0, new BigDecimal("3.00").compareTo(storedLineDiscount(id)));
    }

    // ── helpers for sales ────────────────────────────────────────────────────

    private long paidSale(String price, String method) throws Exception {
        Product p = product(price, false);
        MvcResult c = mockMvc.perform(post("/api/pos/sales").contentType(MediaType.APPLICATION_JSON)
                .content("{ \"lines\": [ { \"productId\": %d, \"quantity\": 1 } ] }".formatted(p.getId()))).andReturn();
        assertEquals(200, c.getResponse().getStatus(), c.getResponse().getContentAsString());
        long id = ((Number) JsonPath.read(c.getResponse().getContentAsString(), "$.id")).longValue();
        jdbc.update("update sales set shift_id = ? where id = ?", shift.getId(), id);
        MvcResult pay = mockMvc.perform(post("/api/pos/sales/{id}/pay", id).contentType(MediaType.APPLICATION_JSON)
                .content("{ \"payments\": [ { \"method\": \"%s\", \"amount\": %s } ] }".formatted(method, price))).andReturn();
        assertEquals(200, pay.getResponse().getStatus(), pay.getResponse().getContentAsString());
        em.flush();
        em.clear();
        return id;
    }

    private MvcResult refund(long id, String amount, String method, String extra, RequestPostProcessor who) throws Exception {
        return mockMvc.perform(post("/api/pos/sales/{id}/refund", id).with(who).contentType(MediaType.APPLICATION_JSON)
                .content("{ \"amount\": %s, \"method\": \"%s\"%s }".formatted(amount, method, extra))).andReturn();
    }

    private String token(String action, Long target, String amount) throws Exception {
        String body = "{\"actionType\":\"%s\",\"targetId\":%s,\"amount\":%s,\"approverEmail\":\"%s\",\"approverPassword\":\"%s\",\"reason\":\"checked\"}"
                .formatted(action, target, amount, MANAGER, PASSWORD);
        MvcResult r = mockMvc.perform(post("/api/approvals").contentType(MediaType.APPLICATION_JSON).content(body)).andReturn();
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return JsonPath.read(r.getResponse().getContentAsString(), "$.token");
    }

    private RequestPostProcessor refunder() {
        return as("cashier@kaknnea.local", "PERM_POS_SALE", "PERM_POS_REFUND");
    }

    private String status(long id) {
        em.flush();
        return jdbc.queryForObject("select status from sales where id = ?", String.class, id);
    }

    // ── 3: cash under / over the limit, non-cash at any amount, owner ────────

    @Test
    void cashUnderTheLimit_aHolderRefundsAlone() throws Exception {
        mode("ENFORCE");
        long id = paidSale("40", "CASH");
        assertEquals(200, refund(id, "40", "CASH", "", refunder()).getResponse().getStatus());
        assertEquals("REFUNDED", status(id));
    }

    @Test
    void cashOverTheLimit_needsAnotherUser() throws Exception {
        mode("ENFORCE");
        long id = paidSale("80", "CASH");
        MvcResult r = refund(id, "80", "CASH", "", refunder());
        assertEquals(403, r.getResponse().getStatus());
        assertEquals("POS_REFUND", JsonPath.read(r.getResponse().getContentAsString(), "$.actionType"));
        assertEquals("PAID", status(id));
        assertEquals(200, refund(id, "80", "CASH", ", \"approvalToken\": \"" + token("POS_REFUND", id, "80") + "\"", refunder()).getResponse().getStatus());
    }

    @Test
    void nonCash_alwaysNeedsAnotherUser_evenForOneDollar() throws Exception {
        mode("ENFORCE");
        long id = paidSale("1", "KHQR");
        MvcResult r = refund(id, "1", "KHQR", "", refunder());
        assertEquals(403, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        String body = r.getResponse().getContentAsString();
        assertEquals("APPROVAL_REQUIRED", JsonPath.read(body, "$.code"));
        assertEquals("POS_REFUND", JsonPath.read(body, "$.actionType"));
        assertEquals(1.0, ((Number) JsonPath.read(body, "$.amount")).doubleValue());
        assertEquals("PAID", status(id));
    }

    @Test
    void nonCash_withAnotherUsersToken_orTheirCredentials_goesThrough() throws Exception {
        mode("ENFORCE");
        long a = paidSale("10", "KHQR");
        assertEquals(200, refund(a, "10", "KHQR", ", \"approvalToken\": \"" + token("POS_REFUND", a, "10") + "\"", refunder()).getResponse().getStatus());
        long b = paidSale("10", "CARD");
        MvcResult viaCreds = refund(b, "10", "CARD", ", \"managerEmail\": \"" + MANAGER + "\", \"managerPassword\": \"" + PASSWORD + "\"", refunder());
        assertEquals(200, viaCreds.getResponse().getStatus(), viaCreds.getResponse().getContentAsString());
    }

    @Test
    void nonCash_theSamePersonCannotApproveTheirOwnRefund() throws Exception {
        mode("ENFORCE");
        long id = paidSale("10", "KHQR");
        RequestPostProcessor mgr = as(MANAGER, "PERM_POS_SALE", "PERM_POS_REFUND");
        MvcResult r = refund(id, "10", "KHQR", ", \"managerEmail\": \"" + MANAGER + "\", \"managerPassword\": \"" + PASSWORD + "\"", mgr);
        assertEquals(400, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertTrue(r.getResponse().getContentAsString().contains("own refund"));
        // a manager refunding a non-cash sale also needs somebody else, not only a cashier
        assertEquals(403, refund(id, "10", "KHQR", "", mgr).getResponse().getStatus());
        assertEquals("PAID", status(id));
    }

    @Test
    void nonCash_theOwnerNeverNeedsApproval() throws Exception {
        mode("ENFORCE");
        long id = paidSale("700", "KHQR");
        RequestPostProcessor owner = as("owner@kaknnea.local", "ROLE_OWNER", "PERM_POS_SALE", "PERM_POS_REFUND");
        MvcResult r = refund(id, "700", "KHQR", "", owner);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
    }

    @Test
    void aCallerWithoutPosRefundStillNeedsATokenForCash() throws Exception {
        mode("ENFORCE");
        long id = paidSale("10", "CASH");
        assertEquals(403, refund(id, "10", "CASH", "", as("cashier@kaknnea.local", "PERM_POS_SALE")).getResponse().getStatus());
    }

    // ── 2: the V174 default for a fresh settings row ─────────────────────────

    @Test
    void theColumnDefaultIsFiftyInTheShopCurrency() {
        assertEquals(0, new BigDecimal("50.00").compareTo(jdbc.queryForObject(
                "select column_default+0 from information_schema.columns where table_schema = database() "
                        + "and table_name = 'business_settings' and column_name = 'refund_approval_limit'", BigDecimal.class)));
    }

    // ── 1: the receipt says it was a void ────────────────────────────────────

    @Test
    void theReceiptOfAVoidedSaleSaysVoidedWithTheReasonAndTheApprover() throws Exception {
        mode("ENFORCE");
        long id = paidSale("30", "CASH");
        String t = token("VOID_SALE", id, "30");
        MvcResult v = mockMvc.perform(put("/api/pos/sales/{id}/void", id).with(as("cashier@kaknnea.local", "PERM_POS_SALE", "PERM_PAYMENT_PROCESS"))
                .contentType(MediaType.APPLICATION_JSON).content("{ \"reason\": \"customer returned everything\", \"approvalToken\": \"" + t + "\" }")).andReturn();
        assertEquals(200, v.getResponse().getStatus(), v.getResponse().getContentAsString());
        em.flush();
        em.clear();
        String json = mockMvc.perform(get("/api/pos/sales/{id}/receipt", id).with(as("cashier@kaknnea.local", "PERM_POS_SALE", "PERM_REPORTS_VIEW")))
                .andReturn().getResponse().getContentAsString();
        assertEquals("REFUNDED", JsonPath.read(json, "$.status"));
        assertEquals(true, JsonPath.read(json, "$.voided"));
        assertEquals("customer returned everything", JsonPath.read(json, "$.voidReason"));
        assertNotNull(JsonPath.read(json, "$.voidedAt"));
        assertNotNull(JsonPath.read(json, "$.voidedBy"));
        assertNotNull(JsonPath.read(json, "$.voidApprover"));
    }

    @Test
    void aPlainRefundIsNotMarkedVoided() throws Exception {
        mode("ENFORCE");
        long id = paidSale("30", "CASH");
        assertEquals(200, refund(id, "30", "CASH", "", refunder()).getResponse().getStatus());
        em.flush();
        em.clear();
        String json = mockMvc.perform(get("/api/pos/sales/{id}/receipt", id).with(as("cashier@kaknnea.local", "PERM_POS_SALE", "PERM_REPORTS_VIEW")))
                .andReturn().getResponse().getContentAsString();
        assertEquals(false, JsonPath.read(json, "$.voided"));
        assertNull(JsonPath.read(json, "$.voidReason"));
    }
}
