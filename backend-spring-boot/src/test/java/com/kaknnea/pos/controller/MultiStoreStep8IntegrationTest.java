package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import com.kaknnea.pos.testsupport.LegacyAuditMode;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.exception.ApprovalRequiredException;
import com.kaknnea.pos.security.JwtUtil;
import com.kaknnea.pos.service.HeldTicketService;
import com.kaknnea.pos.service.PolicyGate;
import com.kaknnea.pos.service.SecurityPolicyService;
import com.kaknnea.pos.service.SettingsResolver;
import com.kaknnea.pos.websocket.QrOrderBroadcastWebSocketHandler;
import java.math.BigDecimal;
import java.net.URI;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CopyOnWriteArrayList;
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
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;

/**
 * Multi-store step 8 (the helpers are those of step 7): company limits need access to every store wherever they are edited, every receipt
 * type shows the sale's store header, a new store gets its settings row.
 * (Step 7 summary: settings at three levels (company, store, device). A store value overrides the company value, "empty" means
 * inherit; limits, alert hours, held-ticket timeout, require-shift and the receipt header / footer are read through ONE resolver; the
 * store API is store-scoped (AUDIT logs, ENFORCE 403), the company API needs access to every store; /api/auth/me and the receipt use the
 * effective values of the current / the sale's store. Also: an unbound OWNER / all-stores realtime screen gets every store's events.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@LegacyAuditMode
@TestPropertySource(locations = "classpath:application-test.properties")
class MultiStoreStep8IntegrationTest {

    private static final String[] CASHIER = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_DISCOUNT_APPLY"};
    private static final String[] MANAGER = {"ROLE_MANAGER", "PERM_POS_SALE", "PERM_SETTINGS_MANAGE", "PERM_REPORTS_VIEW"};
    private static final String[] OWNER = {"ROLE_OWNER", "PERM_POS_SALE", "PERM_SETTINGS_MANAGE", "PERM_REPORTS_VIEW", "PERM_TABLE_MANAGE",
            "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private PlatformTransactionManager transactionManager;
    @Autowired private jakarta.persistence.EntityManager em;
    @Autowired private SettingsResolver resolver;
    @Autowired private SecurityPolicyService policy;
    @Autowired private PolicyGate gate;
    @Autowired private HeldTicketService heldTickets;
    @Autowired private JwtUtil jwtUtil;
    @Autowired private QrOrderBroadcastWebSocketHandler wsHandler;

    private Phase1Fixtures fx;
    private StoreTerminals terminals;
    private Store storeA;
    private Store storeB;
    private User mgrA;
    private User mgrB;
    private User both;
    private User owner;
    private User everywhere;
    private String deviceA;
    private String deviceB;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        terminals = new StoreTerminals(ctx.getBean(com.kaknnea.pos.repository.DeviceRepository.class),
                ctx.getBean(com.kaknnea.pos.repository.RegisterRepository.class), ctx.getBean(com.kaknnea.pos.repository.StoreRepository.class));
        storeA = fx.store("Ms7 A");
        storeB = fx.store("Ms7 B");
        mgrA = fx.member("s7mgrA", storeA);
        mgrB = fx.member("s7mgrB", storeB);
        both = fx.member("s7both", storeA, storeB);
        owner = fx.user("s7owner");
        List<Store> all = ctx.getBean(com.kaknnea.pos.repository.StoreRepository.class).findAll();
        everywhere = fx.member("s7all", all.toArray(new Store[0]));
        deviceA = terminals.forStore(storeA.getId());
        deviceB = terminals.forStore(storeB.getId());
        // company values the stores inherit
        jdbc.update("update business_settings set discount_limit_percent = 10, cash_out_limit = 100, refund_approval_limit = 50, "
                + "unassigned_ticket_alert_hours = 4, held_ticket_stale_timeout_minutes = 30, require_shift_for_sales = 1, "
                + "business_name = 'Company Cafe', address = 'Company street 1', phone = '011 111', receipt_footer = 'Company thanks'");
        em.clear();
        SecurityContextHolder.clearContext();
    }

    @AfterEach
    void cleanUp() {
        SecurityContextHolder.clearContext();
        TransactionTemplate tx = new TransactionTemplate(transactionManager);
        tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        tx.executeWithoutResult(s -> {
            for (Long id : jdbc.queryForList("select id from permission_violations where user_email like '%@phase1.test' or detail like 'realtime feed:%'", Long.class)) {
                jdbc.update("delete from permission_violations where id = ?", id);
            }
        });
    }

    // ── helpers ─────────────────────────────────────────────────────────

    private void mode(String value) {
        jdbc.update("update system_settings set setting_value = ? where setting_key = 'security.enforcement_mode'", value);
    }

    private MvcResult call(MockHttpServletRequestBuilder b, User who, String terminal, String... authorities) throws Exception {
        if (terminal != null) {
            b = b.header(StoreTerminals.HEADER, terminal);
        }
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, authorities.length == 0 ? MANAGER : authorities))).andReturn();
    }

    private MvcResult asOwner(MockHttpServletRequestBuilder b) throws Exception {
        return call(b, owner, null, OWNER);
    }

    private MockHttpServletRequestBuilder json(MockHttpServletRequestBuilder b, String body) {
        return b.contentType(MediaType.APPLICATION_JSON).content(body);
    }

    private String ok(MvcResult r) throws Exception {
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return r.getResponse().getContentAsString();
    }

    private MockHttpServletRequestBuilder putStore(Store s, String body) {
        return json(put("/api/settings/stores/{id}", s.getId()), body);
    }

    private int violations(String who) {
        String sql = "select count(*) from permission_violations where `rule` = 'STORE_SCOPE_VIOLATION' and user_email = ?";
        TransactionTemplate tx = new TransactionTemplate(transactionManager);
        tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        return tx.execute(s -> jdbc.queryForObject(sql, Integer.class, who));
    }

    private BigDecimal dec(Object o) {
        return new BigDecimal(o.toString());
    }

    // ── A. company limits need access to every store ────────────────────

    private MockHttpServletRequestBuilder putPos(String body) {
        return json(put("/api/settings/pos"), body);
    }

    @Test
    void changingACompanyLimit_onPutPos_needsAccessToEveryStore_enforce403_audit_loggedAndAllowed() throws Exception {
        mode("ENFORCE");
        MvcResult refused = call(putPos("{ \"discountLimitPercent\": 15 }"), mgrA, null);
        assertEquals(403, refused.getResponse().getStatus(), refused.getResponse().getContentAsString());
        assertEquals(403, call(putPos("{ \"cashOutLimit\": 500 }"), both, null).getResponse().getStatus(), "two stores is not all of them");
        assertEquals(403, call(putPos("{ \"refundApprovalLimit\": 80 }"), mgrA, null).getResponse().getStatus());
        assertEquals(0, new BigDecimal("10").compareTo(resolver.discountLimitPercent(null)), "nothing changed");
        mode("AUDIT");
        int before = violations(mgrA.getEmail());
        assertEquals(200, call(putPos("{ \"discountLimitPercent\": 15 }"), mgrA, null).getResponse().getStatus());
        assertTrue(violations(mgrA.getEmail()) > before, "AUDIT logs it");
        assertEquals(0, new BigDecimal("15").compareTo(resolver.discountLimitPercent(null)), "and allows it");
    }

    @Test
    void anAllStoresUser_mayChangeACompanyLimit_onPutPos() throws Exception {
        mode("ENFORCE");
        assertEquals(200, asOwner(putPos("{ \"discountLimitPercent\": 12, \"cashOutLimit\": 150 }")).getResponse().getStatus());
        assertEquals(200, call(putPos("{ \"refundApprovalLimit\": 70 }"), everywhere, null).getResponse().getStatus());
        assertEquals(0, new BigDecimal("12").compareTo(resolver.discountLimitPercent(null)));
        assertEquals(0, new BigDecimal("70").compareTo(resolver.refundApprovalLimit(null)));
    }

    @Test
    void otherPosFields_keepSettingsManageOnly_andSendingTheUnchangedLimitIsNotAChange() throws Exception {
        mode("ENFORCE");
        assertEquals(200, call(putPos("{ \"saleScreenLayout\": \"LIST\" }"), mgrA, null).getResponse().getStatus());
        // a form that sends every field back, limits as they are today: no limit changed, so no all-stores right is needed
        assertEquals(200, call(putPos("{ \"saleScreenLayout\": \"GRID\", \"discountLimitPercent\": 10, \"cashOutLimit\": 100, \"refundApprovalLimit\": 50 }"),
                mgrA, null).getResponse().getStatus());
    }

    @Test
    void changingRequireShiftOnTheOlderCompanyEndpoints_isAlsoACompanyLimit() throws Exception {
        mode("ENFORCE");
        MvcResult refused = call(json(put("/api/settings/general"), "{ \"requireShiftForSales\": false }"), mgrA, null);
        assertEquals(403, refused.getResponse().getStatus(), refused.getResponse().getContentAsString());
        assertTrue(resolver.requireShift(null));
        assertEquals(200, asOwner(json(put("/api/settings/general"), "{ \"requireShiftForSales\": false }")).getResponse().getStatus());
    }

    // ── C. receipts everywhere ──────────────────────────────────────────

    @Autowired private com.kaknnea.pos.service.SaleService saleService;
    @Autowired private com.kaknnea.pos.service.EmailService emailService;

    private long qrSaleAt(Store store, String tableNumber) throws Exception {
        long table = ((Number) JsonPath.read(ok(asOwner(json(post("/api/tables"), "{ \"tableNumber\": \"" + tableNumber + "\", \"capacity\": 2, \"storeId\": "
                + store.getId() + " }"))), "$.id")).longValue();
        String token = JsonPath.read(ok(asOwner(post("/api/tables/{id}/qr-token", table))), "$.qrToken");
        Product p = fx.product("Ms8 item", "2");
        jdbc.update("update products set track_inventory = 0 where id = ?", p.getId());
        em.clear();
        MvcResult r = mockMvc.perform(json(post("/api/public/qr/orders"), "{ \"tableToken\": \"%s\", \"roundId\": \"%s\", \"items\": [ { \"productId\": %d, \"quantity\": 1 } ] }"
                .formatted(token, UUID.randomUUID(), p.getId()))).andReturn();
        return ((Number) JsonPath.read(ok(r), "$.saleId")).longValue();
    }

    private void headers() throws Exception {
        ok(asOwner(putStore(storeA, "{ \"values\": { \"displayName\": \"Cafe Riverside\", \"address\": \"A road 7\", \"phone\": \"012 000 111\", "
                + "\"taxIdLine\": \"VAT A-123\", \"receiptFooter\": \"See you at the river\" } }")));
    }

    @Test
    void thePdfOfAStoreASale_carriesStoreAsHeaderAndTaxId_andStoreBInheritsTheCompanyHeaderWithNoTaxId() throws Exception {
        headers();
        long saleA = qrSaleAt(storeA, "S8-A");
        long saleB = qrSaleAt(storeB, "S8-B");
        Phase1Fixtures.signInAs(owner, OWNER);
        for (boolean thermal : new boolean[] {false, true}) {
            String a = saleService.invoiceHtml(saleA, thermal);
            assertTrue(a.contains("Cafe Riverside") && a.contains("A road 7") && a.contains("012 000 111") && a.contains("VAT A-123") && a.contains("See you at the river"),
                    (thermal ? "80 mm " : "A4 ") + a);
            assertFalse(a.contains("Company street 1") || a.contains("Company thanks"));
            String b = saleService.invoiceHtml(saleB, thermal);
            assertTrue(b.contains("Company Cafe") && b.contains("Company street 1") && b.contains("011 111") && b.contains("Company thanks"));
            assertFalse(b.contains("VAT") || b.contains("Riverside"), "a store with no tax-id prints no tax-id line");
        }
        assertTrue(saleService.invoicePdf(saleA, false).length > 100, "the PDF itself still renders");
    }

    @Test
    void theEmailOfAStoreASale_carriesStoreAsHeaderAndTaxId_andStoreBTheCompanyHeader() throws Exception {
        headers();
        long saleA = qrSaleAt(storeA, "S8-EA");
        long saleB = qrSaleAt(storeB, "S8-EB");
        Phase1Fixtures.signInAs(owner, OWNER);
        String a = emailService.buildReceiptEmailHtml(saleService.receipt(saleA), "Guest");
        assertTrue(a.contains("Cafe Riverside") && a.contains("A road 7") && a.contains("012 000 111") && a.contains("VAT A-123") && a.contains("See you at the river"), a);
        assertFalse(a.contains("Company Cafe") || a.contains("Company street 1"));
        String b = emailService.buildReceiptEmailHtml(saleService.receipt(saleB), "Guest");
        assertTrue(b.contains("Company Cafe") && b.contains("Company street 1") && b.contains("011 111") && b.contains("Company thanks"));
        assertFalse(b.contains("VAT") || b.contains("Riverside"));
        assertEquals("Cafe Riverside", emailService.receiptBusinessName(saleService.receipt(saleA)));
    }

    @Test
    void theReceiptEndpoint_carriesTheTaxIdLineOnlyWhenTheStoreHasOne() throws Exception {
        headers();
        long saleA = qrSaleAt(storeA, "S8-RA");
        long saleB = qrSaleAt(storeB, "S8-RB");
        assertEquals("VAT A-123", JsonPath.read(ok(asOwner(get("/api/pos/sales/{id}/receipt", saleA))), "$.taxIdLine"));
        assertTrue(JsonPath.read(ok(asOwner(get("/api/pos/sales/{id}/receipt", saleB))), "$.taxIdLine") == null);
    }

    @Test
    void aCallerWithNoKnownStore_getsTheCompanyHeader_andItIsLogged() throws Exception {
        headers();
        int before = notices("RECEIPT_HEADER_WITHOUT_STORE");
        // several stores, no device, nothing sent: the company header, as before
        String body = ok(call(get("/api/settings/business"), both, null, CASHIER));
        assertEquals("Company street 1", JsonPath.read(body, "$.address"));
        assertTrue(notices("RECEIPT_HEADER_WITHOUT_STORE") > before, "logged");
        int mid = notices("RECEIPT_HEADER_WITHOUT_STORE");
        ok(call(get("/api/settings/business"), both, deviceA, CASHIER));
        assertEquals(mid, notices("RECEIPT_HEADER_WITHOUT_STORE"), "a device with a store is not logged");
        // an admin screen (no POS right) reading the company values is not a receipt: not logged
        ok(call(get("/api/settings/business"), owner, null, OWNER_NO_POS));
        assertEquals(mid, notices("RECEIPT_HEADER_WITHOUT_STORE"));
    }

    private static final String[] OWNER_NO_POS = {"PERM_SETTINGS_MANAGE"};

    private int notices(String rule) {
        String sql = "select count(*) from permission_violations where `rule` = ?";
        TransactionTemplate tx = new TransactionTemplate(transactionManager);
        tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        return tx.execute(s -> jdbc.queryForObject(sql, Integer.class, rule));
    }

    // ── D. a new store gets its settings row ────────────────────────────

    @Test
    void creatingAStore_createsItsSettingsRow_ofNulls_soItInheritsEverything() throws Exception {
        MvcResult created = call(json(post("/api/stores"), "{ \"name\": \"Ms8 New Branch\" }"), owner, null, "ROLE_OWNER", "PERM_STORE_MANAGE");
        long id = ((Number) JsonPath.read(ok(created), "$.id")).longValue();
        em.flush();
        assertEquals(1, jdbc.queryForObject("select count(*) from store_settings where store_id = ?", Integer.class, id));
        assertEquals(0, jdbc.queryForObject("select count(*) from store_settings where store_id = ? and (discount_limit_percent is not null or cash_out_limit is not null "
                + "or refund_approval_limit is not null or unassigned_ticket_alert_hours is not null or held_ticket_stale_timeout_minutes is not null "
                + "or require_shift_for_sales is not null or display_name is not null or address is not null or phone is not null or tax_id_line is not null "
                + "or receipt_footer is not null)", Integer.class, id));
        String body = ok(asOwner(get("/api/settings/stores/{id}", id)));
        assertEquals(Boolean.TRUE, JsonPath.read(body, "$.fields.discountLimitPercent.inherited"));
        // saving a value for it afterwards still works (the row exists, no duplicate)
        ok(asOwner(json(put("/api/settings/stores/{id}", id), "{ \"values\": { \"cashOutLimit\": 33 } }")));
        assertEquals(1, jdbc.queryForObject("select count(*) from store_settings where store_id = ?", Integer.class, id));
    }
}
