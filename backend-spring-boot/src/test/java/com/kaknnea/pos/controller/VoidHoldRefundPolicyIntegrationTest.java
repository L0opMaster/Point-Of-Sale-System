package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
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
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.transaction.annotation.Transactional;

/**
 * Stage 2B.1: deleting a held ticket that was sent to the kitchen or paid on, voiding a completed sale, the discount limit when a
 * ticket is HELD, and the refund approval limit. Real filter chain, real DB; AUDIT and ENFORCE modes.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
@WithMockUser(username = "cashier@kaknnea.local",
        authorities = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_DISCOUNT_APPLY", "PERM_CASH_EVENT", "PERM_SHIFT_OPEN"})
class VoidHoldRefundPolicyIntegrationTest {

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
        // a refund is recorded on the refunder's own open shift, so the people who refund or void need one too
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

    // ── helpers ─────────────────────────────────────────────────────────────

    private void mode(String value) {
        jdbc.update("update system_settings set setting_value = ? where setting_key = 'security.enforcement_mode'", value);
    }

    private Product product(String price) {
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("VHR-" + sfx);
        p.setBarcode("VHRBC-" + sfx);
        p.setNameEn("Item " + sfx);
        p.setNameKm("Item");
        p.setPrice(new BigDecimal(price));
        p.setCost(new BigDecimal("1"));
        p.setTaxEnabled(false);
        p.setTaxRate(0);
        p.setActive(true);
        p.setSellable(true);
        p.setTrackInventory(false);
        p.setCategory(category);
        return productRepository.saveAndFlush(p);
    }

    private static RequestPostProcessor as(String email, String... permissions) {
        return user(email).authorities(java.util.Arrays.stream(permissions).map(SimpleGrantedAuthority::new).toList());
    }

    private static RequestPostProcessor manager() {
        return as(MANAGER, "PERM_POS_SALE", "PERM_VOID_SALE", "PERM_POS_REFUND", "PERM_DISCOUNT_APPLY", "PERM_DISCOUNT_OVER_LIMIT");
    }

    private String cart(Product p, int qty, String discount) {
        return "[ { \"qty\": %d, \"unitPrice\": %s, %s \"product\": { \"id\": %d, \"price\": %s } } ]"
                .formatted(qty, p.getPrice(), discount.isEmpty() ? "" : "\"discount\": " + discount + ",", p.getId(), p.getPrice());
    }

    private MvcResult hold(String body, RequestPostProcessor who) throws Exception {
        return mockMvc.perform(post("/api/pos/open-tickets").with(who).contentType(MediaType.APPLICATION_JSON).content(body)).andReturn();
    }

    private long ticket(Product p, int qty) throws Exception {
        MvcResult r = hold("{ \"status\": \"open\", \"cart\": " + cart(p, qty, "") + " }", as("cashier@kaknnea.local", "PERM_POS_SALE"));
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.id")).longValue();
    }

    private void sendToKitchen(long saleId) throws Exception {
        MvcResult r = mockMvc.perform(post("/api/pos/sales/{id}/kitchen-ticket", saleId)).andReturn();
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
    }

    private MvcResult approve(String action, Long target, String amount) throws Exception {
        String body = "{\"actionType\":\"%s\",\"targetId\":%s,\"amount\":%s,\"approverEmail\":\"%s\",\"approverPassword\":\"%s\",\"reason\":\"checked\"}"
                .formatted(action, target, amount, MANAGER, PASSWORD);
        return mockMvc.perform(post("/api/approvals").contentType(MediaType.APPLICATION_JSON).content(body)).andReturn();
    }

    private String token(String action, Long target, String amount) throws Exception {
        MvcResult r = approve(action, target, amount);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return JsonPath.read(r.getResponse().getContentAsString(), "$.token");
    }

    private MvcResult deleteTicket(long id, String reason, String token, RequestPostProcessor who) throws Exception {
        StringBuilder b = new StringBuilder("{");
        if (reason != null) {
            b.append("\"reason\":\"").append(reason).append("\"");
        }
        if (token != null) {
            b.append(reason != null ? "," : "").append("\"approvalToken\":\"").append(token).append("\"");
        }
        b.append("}");
        return mockMvc.perform(delete("/api/pos/open-tickets/{id}", id).with(who).contentType(MediaType.APPLICATION_JSON).content(b.toString())).andReturn();
    }

    private RequestPostProcessor cashier() {
        return as("cashier@kaknnea.local", "PERM_POS_SALE", "PERM_PAYMENT_PROCESS");
    }

    private int violations(String rule, String mode) {
        return jdbc.queryForObject("select count(*) from permission_violations where `rule` = ? and mode = ?", Integer.class, rule, mode);
    }

    private Map<String, Object> saleRow(long id) {
        em.flush();
        return jdbc.queryForMap("select status, voided_at, voided_by_id, void_reason, void_approver_id, paid_amount from sales where id = ?", id);
    }

    private long userId(String email) {
        return jdbc.queryForObject("select id from users where email = ?", Long.class, email);
    }

    // ── 2: deleting a held ticket ───────────────────────────────────────────

    @Test
    void anEmptyOrNeverSentTicketCanBeDeletedFreely_andIsKeptAsAVoidedRecord() throws Exception {
        mode("ENFORCE");
        long id = ticket(product("10"), 1);
        MvcResult r = deleteTicket(id, "customer left", null, cashier());
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        Map<String, Object> row = saleRow(id);
        assertEquals("VOID", row.get("status"));
        assertNotNull(row.get("voided_at"));
        assertEquals(userId("cashier@kaknnea.local"), ((Number) row.get("voided_by_id")).longValue());
        assertEquals("customer left", row.get("void_reason"));
        assertNull(row.get("void_approver_id"));
        assertEquals(1, jdbc.queryForObject("select count(*) from sales where id = ?", Integer.class, id), "never hard-deleted");
    }

    @Test
    void aNeverSentTicketNeedsNoReasonEither() throws Exception {
        mode("ENFORCE");
        long id = ticket(product("10"), 1);
        assertEquals(200, deleteTicket(id, null, null, cashier()).getResponse().getStatus());
        assertEquals("VOID", saleRow(id).get("status"));
    }

    @Test
    void aTicketSentToTheKitchenNeedsApproval_enforceRefusesAndNamesTheAction() throws Exception {
        mode("ENFORCE");
        Product p = product("20");
        long id = ticket(p, 1);
        sendToKitchen(id);
        MvcResult r = deleteTicket(id, "wrong order", null, cashier());
        assertEquals(403, r.getResponse().getStatus());
        String body = r.getResponse().getContentAsString();
        assertEquals("APPROVAL_REQUIRED", JsonPath.read(body, "$.code"));
        assertEquals("VOID_SALE", JsonPath.read(body, "$.actionType"));
        assertEquals((int) id, (int) JsonPath.read(body, "$.targetId"));
        assertEquals(20.0, ((Number) JsonPath.read(body, "$.amount")).doubleValue());
        assertEquals("HOLD", saleRow(id).get("status"), "nothing was voided");
    }

    @Test
    void withTheManagersTokenAndAReasonItIsVoided_andTheApproverIsRecorded() throws Exception {
        mode("ENFORCE");
        long id = ticket(product("20"), 1);
        sendToKitchen(id);
        String t = token("VOID_SALE", id, "20");
        MvcResult r = deleteTicket(id, "customer changed mind", t, cashier());
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        Map<String, Object> row = saleRow(id);
        assertEquals("VOID", row.get("status"));
        assertEquals("customer changed mind", row.get("void_reason"));
        assertEquals(userId(MANAGER), ((Number) row.get("void_approver_id")).longValue());
        assertNotNull(row.get("voided_at"));
        assertEquals(userId("cashier@kaknnea.local"), ((Number) row.get("voided_by_id")).longValue());
        // a token works once
        long second = ticket(product("20"), 1);
        sendToKitchen(second);
        assertEquals(403, deleteTicket(second, "again", t, cashier()).getResponse().getStatus());
    }

    @Test
    void enforceModeRefusesAGuardedDeleteWithoutAReason_evenWithAToken() throws Exception {
        mode("ENFORCE");
        long id = ticket(product("20"), 1);
        sendToKitchen(id);
        String t = token("VOID_SALE", id, "20");
        MvcResult r = deleteTicket(id, null, t, cashier());
        assertEquals(400, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals("HOLD", saleRow(id).get("status"));
    }

    @Test
    void aTicketWithAPaymentNeedsApprovalToo() throws Exception {
        mode("ENFORCE");
        long id = ticket(product("20"), 1);
        jdbc.update("update sales set paid_amount = 5.00 where id = ?", id);
        em.clear();
        assertEquals(403, deleteTicket(id, "x", null, cashier()).getResponse().getStatus());
    }

    @Test
    void aHolderOfVoidSaleDeletesWithoutAToken_butStillGivesAReason() throws Exception {
        mode("ENFORCE");
        long id = ticket(product("20"), 1);
        sendToKitchen(id);
        assertEquals(400, deleteTicket(id, null, null, manager()).getResponse().getStatus(), "a reason is required");
        MvcResult r = deleteTicket(id, "manager decision", null, manager());
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertNull(saleRow(id).get("void_approver_id"));
        assertEquals(userId(MANAGER), ((Number) saleRow(id).get("voided_by_id")).longValue());
    }

    @Test
    void auditModeLetsAGuardedDeleteThroughAndLogsBothViolations() throws Exception {
        mode("AUDIT");
        long id = ticket(product("20"), 1);
        sendToKitchen(id);
        MvcResult r = deleteTicket(id, null, null, cashier());
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals("VOID", saleRow(id).get("status"));
        assertEquals(1, violations("VOID_WITHOUT_APPROVAL", "AUDIT"));
        assertEquals(1, violations("VOID_NO_REASON", "AUDIT"));
    }

    @Test
    void theHeldTicketSaysWhetherDeletingItNeedsApproval_soTheAppCanAskFirst() throws Exception {
        long id = ticket(product("20"), 1);
        String before = mockMvc.perform(get("/api/pos/open-tickets/{id}", id).with(cashier())).andReturn().getResponse().getContentAsString();
        assertEquals(false, JsonPath.read(before, "$.voidNeedsApproval"));
        sendToKitchen(id);
        String after = mockMvc.perform(get("/api/pos/open-tickets/{id}", id).with(cashier())).andReturn().getResponse().getContentAsString();
        assertEquals(true, JsonPath.read(after, "$.voidNeedsApproval"));
    }

    @Test
    void takingEveryLineOffASentTicketIsAVoidToo_enforceNeedsTheApproval() throws Exception {
        mode("ENFORCE");
        Product p = product("20");
        long id = ticket(p, 1);
        sendToKitchen(id);
        String emptied = "{ \"id\": " + id + ", \"status\": \"open\", \"cart\": [] }";
        // lines of a ticket whose stock/kitchen history exists may be refused first; either way it is not silently voided
        MvcResult r = hold(emptied, cashier());
        assertTrue(r.getResponse().getStatus() == 403 || r.getResponse().getStatus() == 400, "status " + r.getResponse().getStatus());
        assertEquals("HOLD", saleRow(id).get("status"));
    }

    // ── 2: void on a completed sale ─────────────────────────────────────────

    private long paidSale(String price) throws Exception {
        Product p = product(price);
        MvcResult c = mockMvc.perform(post("/api/pos/sales").contentType(MediaType.APPLICATION_JSON)
                .content("{ \"lines\": [ { \"productId\": %d, \"quantity\": 1 } ] }".formatted(p.getId()))).andReturn();
        assertEquals(200, c.getResponse().getStatus(), c.getResponse().getContentAsString());
        long id = ((Number) JsonPath.read(c.getResponse().getContentAsString(), "$.id")).longValue();
        jdbc.update("update sales set shift_id = ? where id = ?", shift.getId(), id);
        MvcResult pay = mockMvc.perform(post("/api/pos/sales/{id}/pay", id).contentType(MediaType.APPLICATION_JSON)
                .content("{ \"payments\": [ { \"method\": \"CASH\", \"amount\": %s } ] }".formatted(price))).andReturn();
        assertEquals(200, pay.getResponse().getStatus(), pay.getResponse().getContentAsString());
        em.flush();
        em.clear();
        return id;
    }

    private MvcResult voidSale(long id, String reason, String token, RequestPostProcessor who) throws Exception {
        StringBuilder b = new StringBuilder("{");
        if (reason != null) {
            b.append("\"reason\":\"").append(reason).append("\"");
        }
        if (token != null) {
            b.append(reason != null ? "," : "").append("\"approvalToken\":\"").append(token).append("\"");
        }
        b.append("}");
        return mockMvc.perform(put("/api/pos/sales/{id}/void", id).with(who).contentType(MediaType.APPLICATION_JSON).content(b.toString())).andReturn();
    }

    @Test
    void aCashierCannotVoidACompletedSaleWithoutAManager_enforce() throws Exception {
        mode("ENFORCE");
        long id = paidSale("30");
        MvcResult r = voidSale(id, "mistake", null, cashier());
        assertEquals(403, r.getResponse().getStatus());
        assertEquals("PAID", saleRow(id).get("status"));
    }

    @Test
    void withApprovalAndAReasonACompletedSaleIsVoidedByAFullRefund() throws Exception {
        mode("ENFORCE");
        long id = paidSale("30");
        String t = token("VOID_SALE", id, "30");
        MvcResult r = voidSale(id, "customer returned everything", t, cashier());
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        Map<String, Object> row = saleRow(id);
        assertEquals("REFUNDED", row.get("status"));
        assertEquals(0, new BigDecimal("0").compareTo((BigDecimal) row.get("paid_amount")));
        assertEquals("customer returned everything", row.get("void_reason"));
        assertEquals(userId(MANAGER), ((Number) row.get("void_approver_id")).longValue());
        assertEquals(userId("cashier@kaknnea.local"), ((Number) row.get("voided_by_id")).longValue());
        assertNotNull(row.get("voided_at"));
        assertEquals(1, jdbc.queryForObject("select count(*) from payments where sale_id = ? and amount < 0", Integer.class, id), "the money went back");
        assertEquals(1, jdbc.queryForObject("select count(*) from cash_events where type = 'REFUND_CASH' and shift_id = ?", Integer.class, shift.getId()));
        assertEquals(1, jdbc.queryForObject("select count(*) from audit_logs where action = 'SALE_VOID' and entity_id = ?", Integer.class, String.valueOf(id)));
    }

    @Test
    void aCompletedSaleVoidNeedsAReasonInEnforceMode() throws Exception {
        mode("ENFORCE");
        long id = paidSale("30");
        String t = token("VOID_SALE", id, "30");
        assertEquals(400, voidSale(id, null, t, cashier()).getResponse().getStatus());
        assertEquals("PAID", saleRow(id).get("status"));
    }

    @Test
    void aHolderOfVoidSaleVoidsACompletedSaleDirectly() throws Exception {
        mode("ENFORCE");
        long id = paidSale("30");
        MvcResult r = voidSale(id, "manager void", null, manager());
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals("REFUNDED", saleRow(id).get("status"));
        assertNull(saleRow(id).get("void_approver_id"));
    }

    @Test
    void auditModeAllowsTheVoidAndLogsTheMissingApproval() throws Exception {
        mode("AUDIT");
        long id = paidSale("30");
        assertEquals(200, voidSale(id, "audit", null, cashier()).getResponse().getStatus());
        assertEquals(1, violations("VOID_WITHOUT_APPROVAL", "AUDIT"));
        assertEquals("REFUNDED", saleRow(id).get("status"));
    }

    @Test
    void aSaleAlreadyRefundedIsNotVoidedAgain() throws Exception {
        mode("ENFORCE");
        long id = paidSale("30");
        assertEquals(200, voidSale(id, "first", null, manager()).getResponse().getStatus());
        MvcResult r = voidSale(id, "second", null, manager());
        assertEquals(400, r.getResponse().getStatus());
    }

    @Test
    void theApprovalsReportListsVoidedTicketsAndSales() throws Exception {
        mode("ENFORCE");
        long ticketId = ticket(product("20"), 1);
        sendToKitchen(ticketId);
        assertEquals(200, deleteTicket(ticketId, "kitchen error", token("VOID_SALE", ticketId, "20"), cashier()).getResponse().getStatus());
        em.flush();
        String report = java.nio.file.Files.readString(java.nio.file.Path.of("../release-prep/roles_approvals_report_readonly.sql"));
        String a08 = java.util.Arrays.stream(report.split(";")).filter(s -> s.contains("'A08'")).findFirst().orElseThrow();
        a08 = a08.substring(a08.indexOf("SELECT 'A08'")).replace("(NOW() - INTERVAL 30 DAY)", "(NOW() - INTERVAL 1 DAY)");
        List<Map<String, Object>> rows = jdbc.queryForList(a08);
        Map<String, Object> mine = rows.stream().filter(r -> ((Number) r.get("sale_id")).longValue() == ticketId).findFirst().orElseThrow();
        assertEquals("cashier@kaknnea.local", mine.get("voided_by"));
        assertEquals(MANAGER, mine.get("approver"));
        assertEquals("kitchen error", mine.get("void_reason"));
        assertEquals(1L, ((Number) mine.get("kitchen_tickets")).longValue());
    }

    // ── 3: hold with a discount ─────────────────────────────────────────────

    @Test
    void holdingATicketWithADiscountOverTheLimitNeedsApproval_enforce() throws Exception {
        mode("ENFORCE");
        Product p = product("100");
        // 10% limit: 50 off a 100 bill
        MvcResult r = hold("{ \"status\": \"open\", \"invoiceDiscount\": 50, \"cart\": " + cart(p, 1, "") + " }", as("cashier@kaknnea.local", "PERM_POS_SALE", "PERM_DISCOUNT_APPLY"));
        assertEquals(403, r.getResponse().getStatus());
        String body = r.getResponse().getContentAsString();
        assertEquals("DISCOUNT_OVER_LIMIT", JsonPath.read(body, "$.actionType"));
        assertEquals(50.0, ((Number) JsonPath.read(body, "$.amount")).doubleValue());
        assertEquals(0, jdbc.queryForObject("select count(*) from sales where status = 'HOLD' and invoice_discount = 50", Integer.class), "no ticket was created");
    }

    @Test
    void withAManagersTokenTheDiscountedTicketIsHeld_andHoldingItAgainAsIsNeedsNothing() throws Exception {
        mode("ENFORCE");
        Product p = product("100");
        RequestPostProcessor who = as("cashier@kaknnea.local", "PERM_POS_SALE", "PERM_DISCOUNT_APPLY");
        String t = token("DISCOUNT_OVER_LIMIT", null, "50");
        MvcResult r = hold("{ \"status\": \"open\", \"invoiceDiscount\": 50, \"approvalTokens\": [\"" + t + "\"], \"cart\": " + cart(p, 1, "") + " }", who);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        long id = ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.id")).longValue();
        // the same discount again (resume and hold): already approved, nothing new is asked
        MvcResult again = hold("{ \"id\": " + id + ", \"status\": \"open\", \"invoiceDiscount\": 50, \"cart\": " + cart(p, 1, "") + " }", who);
        assertEquals(200, again.getResponse().getStatus(), again.getResponse().getContentAsString());
        // raising it needs a new approval
        MvcResult more = hold("{ \"id\": " + id + ", \"status\": \"open\", \"invoiceDiscount\": 60, \"cart\": " + cart(p, 1, "") + " }", who);
        assertEquals(403, more.getResponse().getStatus());
        // lowering it needs none
        MvcResult less = hold("{ \"id\": " + id + ", \"status\": \"open\", \"invoiceDiscount\": 5, \"cart\": " + cart(p, 1, "") + " }", who);
        assertEquals(200, less.getResponse().getStatus(), less.getResponse().getContentAsString());
    }

    @Test
    void aDiscountWithinTheLimitIsHeldFreely_andLineDiscountsCount() throws Exception {
        mode("ENFORCE");
        Product p = product("100");
        RequestPostProcessor who = as("cashier@kaknnea.local", "PERM_POS_SALE", "PERM_DISCOUNT_APPLY");
        assertEquals(200, hold("{ \"status\": \"open\", \"invoiceDiscount\": 10, \"cart\": " + cart(p, 1, "") + " }", who).getResponse().getStatus());
        // 6 invoice + 6 line = 12 > 10% of 100
        assertEquals(403, hold("{ \"status\": \"open\", \"invoiceDiscount\": 6, \"cart\": " + cart(p, 1, "6") + " }", who).getResponse().getStatus());
    }

    @Test
    void aUserWithoutDiscountApplyCannotHoldAnyDiscount_andAManagerCan() throws Exception {
        mode("ENFORCE");
        Product p = product("100");
        assertEquals(403, hold("{ \"status\": \"open\", \"invoiceDiscount\": 1, \"cart\": " + cart(p, 1, "") + " }", as("cashier@kaknnea.local", "PERM_POS_SALE")).getResponse().getStatus());
        assertEquals(200, hold("{ \"status\": \"open\", \"invoiceDiscount\": 60, \"cart\": " + cart(p, 1, "") + " }", manager()).getResponse().getStatus());
    }

    @Test
    void auditModeHoldsItAndLogsTheViolation() throws Exception {
        mode("AUDIT");
        Product p = product("100");
        MvcResult r = hold("{ \"status\": \"open\", \"invoiceDiscount\": 50, \"cart\": " + cart(p, 1, "") + " }", as("cashier@kaknnea.local", "PERM_POS_SALE", "PERM_DISCOUNT_APPLY"));
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(1, violations("DISCOUNT_OVER_LIMIT", "AUDIT"));
    }

    // ── 5: refund approval limit ────────────────────────────────────────────

    private RequestPostProcessor refunder() {
        return as("cashier@kaknnea.local", "PERM_POS_SALE", "PERM_POS_REFUND");
    }

    private MvcResult refund(long id, String amount, String extra, RequestPostProcessor who) throws Exception {
        return mockMvc.perform(post("/api/pos/sales/{id}/refund", id).with(who).contentType(MediaType.APPLICATION_JSON)
                .content("{ \"amount\": %s, \"method\": \"CASH\"%s }".formatted(amount, extra))).andReturn();
    }

    @Test
    void aHolderOfPosRefundRefundsAloneUpToTheStoreLimit() throws Exception {
        mode("ENFORCE");
        long id = paidSale("40");
        MvcResult r = refund(id, "40", "", refunder());
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals("REFUNDED", saleRow(id).get("status"));
    }

    @Test
    void aboveTheLimitAnotherPosRefundHolderMustApprove_403NamesTheActionAndAmount() throws Exception {
        mode("ENFORCE");
        long id = paidSale("80");
        MvcResult r = refund(id, "80", "", refunder());
        assertEquals(403, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        String body = r.getResponse().getContentAsString();
        assertEquals("APPROVAL_REQUIRED", JsonPath.read(body, "$.code"));
        assertEquals("POS_REFUND", JsonPath.read(body, "$.actionType"));
        assertEquals(80.0, ((Number) JsonPath.read(body, "$.amount")).doubleValue());
        assertEquals("PAID", saleRow(id).get("status"));
    }

    @Test
    void aboveTheLimitWithAnotherUsersToken_orTheirCredentials_itGoesThrough() throws Exception {
        mode("ENFORCE");
        long id = paidSale("80");
        String t = token("POS_REFUND", id, "80");
        MvcResult viaToken = refund(id, "80", ", \"approvalToken\": \"" + t + "\"", refunder());
        assertEquals(200, viaToken.getResponse().getStatus(), viaToken.getResponse().getContentAsString());
        long id2 = paidSale("80");
        MvcResult viaCreds = refund(id2, "80", ", \"managerEmail\": \"" + MANAGER + "\", \"managerPassword\": \"" + PASSWORD + "\"", refunder());
        assertEquals(200, viaCreds.getResponse().getStatus(), viaCreds.getResponse().getContentAsString());
    }

    @Test
    void theSamePersonCannotApproveTheirOwnRefund() throws Exception {
        mode("ENFORCE");
        long id = paidSale("80");
        // the caller IS the manager (holds POS_REFUND) and types their own credentials: refused
        RequestPostProcessor mgr = as(MANAGER, "PERM_POS_SALE", "PERM_POS_REFUND");
        MvcResult r = refund(id, "80", ", \"managerEmail\": \"" + MANAGER + "\", \"managerPassword\": \"" + PASSWORD + "\"", mgr);
        assertEquals(400, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertTrue(r.getResponse().getContentAsString().contains("own refund"));
        assertEquals("PAID", saleRow(id).get("status"));
        // and the token route refuses self-approval too
        MvcResult own = mockMvc.perform(post("/api/approvals").with(mgr).contentType(MediaType.APPLICATION_JSON)
                .content("{\"actionType\":\"POS_REFUND\",\"targetId\":%d,\"amount\":80,\"approverEmail\":\"%s\",\"approverPassword\":\"%s\"}".formatted(id, MANAGER, PASSWORD))).andReturn();
        assertEquals(400, own.getResponse().getStatus());
    }

    @Test
    void theOwnerNeverNeedsApproval() throws Exception {
        mode("ENFORCE");
        long id = paidSale("500");
        RequestPostProcessor owner = as("owner@kaknnea.local", "ROLE_OWNER", "PERM_POS_SALE", "PERM_POS_REFUND");
        MvcResult r = refund(id, "500", "", owner);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
    }

    @Test
    void aCallerWithoutPosRefundStillNeedsAToken_whateverTheAmount() throws Exception {
        mode("ENFORCE");
        long id = paidSale("10");
        assertEquals(403, refund(id, "10", "", as("cashier@kaknnea.local", "PERM_POS_SALE")).getResponse().getStatus());
    }

    @Test
    void theLimitIsAStoreSetting_raiseItAndTheBigRefundNeedsNoOne() throws Exception {
        mode("ENFORCE");
        jdbc.update("update business_settings set refund_approval_limit = 1000.00");
        long id = paidSale("80");
        assertEquals(200, refund(id, "80", "", refunder()).getResponse().getStatus());
    }

    @Test
    void theSettingIsEditableWithSettingsManage_validated_andShownByMe() throws Exception {
        RequestPostProcessor admin = as("owner@kaknnea.local", "PERM_SETTINGS_MANAGE");
        String before = mockMvc.perform(get("/api/settings/pos").with(admin)).andReturn().getResponse().getContentAsString();
        assertEquals(50.0, ((Number) JsonPath.read(before, "$.refundApprovalLimit")).doubleValue());
        assertEquals(200, mockMvc.perform(put("/api/settings/pos").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"refundApprovalLimit\": 75}")).andReturn().getResponse().getStatus());
        assertEquals(400, mockMvc.perform(put("/api/settings/pos").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"refundApprovalLimit\": -1}")).andReturn().getResponse().getStatus());
        assertEquals(403, mockMvc.perform(put("/api/settings/pos").with(as("cashier@kaknnea.local", "PERM_POS_SALE")).contentType(MediaType.APPLICATION_JSON)
                .content("{\"refundApprovalLimit\": 1}")).andReturn().getResponse().getStatus());
        String me = mockMvc.perform(get("/api/auth/me").with(as("cashier@kaknnea.local", "ROLE_CASHIER", "PERM_POS_SALE"))).andReturn().getResponse().getContentAsString();
        assertEquals(75.0, ((Number) JsonPath.read(me, "$.refundApprovalLimit")).doubleValue());
        assertFalse((Boolean) JsonPath.read(me, "$.refundApprovalExempt"));
        String owner = mockMvc.perform(get("/api/auth/me").with(as("owner@kaknnea.local", "ROLE_OWNER", "PERM_POS_SALE"))).andReturn().getResponse().getContentAsString();
        assertTrue((Boolean) JsonPath.read(owner, "$.refundApprovalExempt"));
    }
}
