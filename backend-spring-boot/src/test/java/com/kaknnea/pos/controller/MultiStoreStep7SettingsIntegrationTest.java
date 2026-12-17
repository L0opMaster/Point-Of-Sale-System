package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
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
 * Multi-store step 7: settings at three levels (company, store, device). A store value overrides the company value, "empty" means
 * inherit; limits, alert hours, held-ticket timeout, require-shift and the receipt header / footer are read through ONE resolver; the
 * store API is store-scoped (AUDIT logs, ENFORCE 403), the company API needs access to every store; /api/auth/me and the receipt use the
 * effective values of the current / the sale's store. Also: an unbound OWNER / all-stores realtime screen gets every store's events.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class MultiStoreStep7SettingsIntegrationTest {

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

    // ── the store API: set, inherit, clear ──────────────────────────────

    @Test
    void aFreshStoreInheritsEveryCompanyValue() throws Exception {
        String body = ok(asOwner(get("/api/settings/stores/{id}", storeA.getId())));
        for (String key : List.of("discountLimitPercent", "cashOutLimit", "refundApprovalLimit", "unassignedTicketAlertHours",
                "heldTicketStaleTimeoutMinutes", "requireShiftForSales", "displayName", "address", "phone", "taxIdLine", "receiptFooter")) {
            assertEquals(Boolean.TRUE, JsonPath.read(body, "$.fields." + key + ".inherited"), key);
        }
        assertEquals(0, new BigDecimal("10").compareTo(dec(JsonPath.read(body, "$.fields.discountLimitPercent.effective"))));
        assertEquals("Company street 1", JsonPath.read(body, "$.fields.address.effective"));
        assertEquals(storeA.getName(), JsonPath.read(body, "$.storeName"));
    }

    @Test
    void aStoreValueOverrides_andClearingItReturnsToTheCompanyValue() throws Exception {
        ok(asOwner(putStore(storeA, "{ \"values\": { \"discountLimitPercent\": 5, \"address\": \"A road 7\", \"receiptFooter\": \"A thanks\" } }")));
        String body = ok(asOwner(get("/api/settings/stores/{id}", storeA.getId())));
        assertEquals(Boolean.FALSE, JsonPath.read(body, "$.fields.discountLimitPercent.inherited"));
        assertEquals(0, new BigDecimal("5").compareTo(dec(JsonPath.read(body, "$.fields.discountLimitPercent.effective"))));
        assertEquals(0, new BigDecimal("10").compareTo(dec(JsonPath.read(body, "$.fields.discountLimitPercent.company"))));
        assertEquals("A road 7", JsonPath.read(body, "$.fields.address.effective"));
        assertEquals(Boolean.TRUE, JsonPath.read(body, "$.fields.phone.inherited"), "untouched fields stay inherited");

        ok(asOwner(putStore(storeA, "{ \"clear\": [ \"discountLimitPercent\", \"address\" ] }")));
        body = ok(asOwner(get("/api/settings/stores/{id}", storeA.getId())));
        assertEquals(Boolean.TRUE, JsonPath.read(body, "$.fields.discountLimitPercent.inherited"));
        assertEquals(0, new BigDecimal("10").compareTo(dec(JsonPath.read(body, "$.fields.discountLimitPercent.effective"))));
        assertEquals("Company street 1", JsonPath.read(body, "$.fields.address.effective"));
        assertEquals("A thanks", JsonPath.read(body, "$.fields.receiptFooter.effective"), "what was not cleared stays");
    }

    @Test
    void anEmptyTextMeansInherit() throws Exception {
        ok(asOwner(putStore(storeA, "{ \"values\": { \"phone\": \"012 222\" } }")));
        ok(asOwner(putStore(storeA, "{ \"values\": { \"phone\": \"  \" } }")));
        String body = ok(asOwner(get("/api/settings/stores/{id}", storeA.getId())));
        assertEquals(Boolean.TRUE, JsonPath.read(body, "$.fields.phone.inherited"));
        assertEquals("011 111", JsonPath.read(body, "$.fields.phone.effective"));
    }

    @Test
    void badValuesAreRefused() throws Exception {
        assertEquals(400, asOwner(putStore(storeA, "{ \"values\": { \"discountLimitPercent\": 150 } }")).getResponse().getStatus());
        assertEquals(400, asOwner(putStore(storeA, "{ \"values\": { \"cashOutLimit\": -1 } }")).getResponse().getStatus());
        assertEquals(400, asOwner(putStore(storeA, "{ \"values\": { \"heldTicketStaleTimeoutMinutes\": 0 } }")).getResponse().getStatus());
        assertEquals(400, asOwner(putStore(storeA, "{ \"values\": { \"nonsense\": 1 } }")).getResponse().getStatus());
    }

    // ── scope: store managers, company settings ─────────────────────────

    @Test
    void aStoreAManager_cannotEditStoreB_inEnforce_andIsLoggedInAudit() throws Exception {
        mode("ENFORCE");
        assertEquals(200, call(putStore(storeA, "{ \"values\": { \"cashOutLimit\": 20 } }"), mgrA, null).getResponse().getStatus());
        assertEquals(403, call(putStore(storeB, "{ \"values\": { \"cashOutLimit\": 20 } }"), mgrA, null).getResponse().getStatus());
        assertEquals(403, call(get("/api/settings/stores/{id}", storeB.getId()), mgrA, null).getResponse().getStatus());
        mode("AUDIT");
        int before = violations(mgrA.getEmail());
        assertEquals(200, call(putStore(storeB, "{ \"values\": { \"cashOutLimit\": 30 } }"), mgrA, null).getResponse().getStatus());
        assertTrue(violations(mgrA.getEmail()) > before, "AUDIT logs it");
    }

    @Test
    void aDeviceOfStoreA_cannotEditStoreB_evenForAMemberOfBoth_inEnforce() throws Exception {
        mode("ENFORCE");
        assertEquals(403, call(putStore(storeB, "{ \"values\": { \"cashOutLimit\": 20 } }"), both, deviceA).getResponse().getStatus());
        assertEquals(200, call(putStore(storeB, "{ \"values\": { \"cashOutLimit\": 20 } }"), both, deviceB).getResponse().getStatus());
    }

    @Test
    void settingsNeedThePermission() throws Exception {
        assertEquals(403, call(putStore(storeA, "{ \"values\": { \"cashOutLimit\": 20 } }"), mgrA, null, CASHIER).getResponse().getStatus());
        assertEquals(403, call(get("/api/settings/company"), mgrA, null, CASHIER).getResponse().getStatus());
    }

    @Test
    void companySettings_needAccessToAllStores() throws Exception {
        mode("ENFORCE");
        assertEquals(403, call(get("/api/settings/company"), mgrA, null).getResponse().getStatus());
        assertEquals(403, call(json(put("/api/settings/company"), "{ \"values\": { \"cashOutLimit\": 90 } }"), both, null).getResponse().getStatus(),
                "two of the stores is not all of them");
        assertEquals(200, call(get("/api/settings/company"), everywhere, null).getResponse().getStatus());
        MvcResult r = asOwner(json(put("/api/settings/company"), "{ \"values\": { \"cashOutLimit\": 90, \"unassignedTicketAlertHours\": 8 } }"));
        String body = ok(r);
        assertEquals(0, new BigDecimal("90").compareTo(dec(JsonPath.read(body, "$.values.cashOutLimit"))));
        assertEquals(8, ((Number) JsonPath.read(body, "$.values.unassignedTicketAlertHours")).intValue());
        mode("AUDIT");
        int before = violations(mgrA.getEmail());
        assertEquals(200, call(get("/api/settings/company"), mgrA, null).getResponse().getStatus());
        assertTrue(violations(mgrA.getEmail()) > before, "AUDIT logs it");
    }

    @Test
    void aCompanyChangeReachesEveryStoreThatInherits_butNotOneThatOverrides() throws Exception {
        ok(asOwner(putStore(storeA, "{ \"values\": { \"cashOutLimit\": 20 } }")));
        ok(asOwner(json(put("/api/settings/company"), "{ \"values\": { \"cashOutLimit\": 90 } }")));
        assertEquals(0, new BigDecimal("20").compareTo(resolver.cashOutLimit(storeA.getId())));
        assertEquals(0, new BigDecimal("90").compareTo(resolver.cashOutLimit(storeB.getId())));
        assertEquals(0, new BigDecimal("90").compareTo(resolver.cashOutLimit(null)), "no store: the company value");
    }

    // ── the resolver is what the policies read ──────────────────────────

    @Test
    void aSevenPercentDiscount_needsApprovalInStoreAWith5_andNotInStoreBWhichInherits10() throws Exception {
        ok(asOwner(putStore(storeA, "{ \"values\": { \"discountLimitPercent\": 5 } }")));
        mode("ENFORCE");
        Phase1Fixtures.signInAs(mgrA, CASHIER);
        assertThrows(ApprovalRequiredException.class,
                () -> gate.requireDiscount(new BigDecimal("7"), new BigDecimal("100"), null, storeA.getId(), null, "test"));
        gate.requireDiscount(new BigDecimal("7"), new BigDecimal("100"), null, storeB.getId(), null, "test"); // no exception: within 10%
        gate.requireDiscount(new BigDecimal("5"), new BigDecimal("100"), null, storeA.getId(), null, "test"); // exactly the limit
        assertEquals(0, new BigDecimal("5").compareTo(policy.discountLimitPercent(storeA.getId())));
        assertEquals(0, new BigDecimal("10").compareTo(policy.discountLimitPercent(storeB.getId())));
    }

    @Test
    void cashRefundAndOtherPolicyValues_areResolvedPerStore() throws Exception {
        ok(asOwner(putStore(storeA, "{ \"values\": { \"cashOutLimit\": 20, \"refundApprovalLimit\": 15, \"unassignedTicketAlertHours\": 1, "
                + "\"heldTicketStaleTimeoutMinutes\": 5, \"requireShiftForSales\": false } }")));
        em.clear();
        assertEquals(0, new BigDecimal("20").compareTo(policy.cashEventLimit(storeA.getId())));
        assertEquals(0, new BigDecimal("100").compareTo(policy.cashEventLimit(storeB.getId())));
        assertEquals(0, new BigDecimal("15").compareTo(policy.refundApprovalLimit(storeA.getId())));
        assertEquals(0, new BigDecimal("50").compareTo(policy.refundApprovalLimit(storeB.getId())));
        assertEquals(1, resolver.unassignedTicketAlertHours(storeA.getId()));
        assertEquals(4, resolver.unassignedTicketAlertHours(storeB.getId()));
        assertEquals(5, heldTickets.staleTimeoutMinutes(storeA.getId()));
        assertEquals(30, heldTickets.staleTimeoutMinutes(storeB.getId()));
        assertFalse(resolver.requireShift(storeA.getId()));
        assertTrue(resolver.requireShift(storeB.getId()));
    }

    @Test
    void authMe_returnsTheEffectiveLimitsOfTheCurrentStore() throws Exception {
        ok(asOwner(putStore(storeA, "{ \"values\": { \"discountLimitPercent\": 5, \"cashOutLimit\": 20, \"refundApprovalLimit\": 15 } }")));
        String a = ok(call(get("/api/auth/me"), both, deviceA));
        assertEquals(0, new BigDecimal("5").compareTo(dec(JsonPath.read(a, "$.discountLimitPercent"))));
        assertEquals(0, new BigDecimal("20").compareTo(dec(JsonPath.read(a, "$.cashEventLimit"))));
        assertEquals(0, new BigDecimal("15").compareTo(dec(JsonPath.read(a, "$.refundApprovalLimit"))));
        String b = ok(call(get("/api/auth/me"), both, deviceB));
        assertEquals(0, new BigDecimal("10").compareTo(dec(JsonPath.read(b, "$.discountLimitPercent"))));
        String single = ok(call(get("/api/auth/me"), mgrA, null));
        assertEquals(0, new BigDecimal("5").compareTo(dec(JsonPath.read(single, "$.discountLimitPercent"))), "a user of one store");
        String several = ok(call(get("/api/auth/me"), both, null));
        assertEquals(0, new BigDecimal("10").compareTo(dec(JsonPath.read(several, "$.discountLimitPercent"))), "several stores, no device: the company value");
    }

    @Test
    void theCurrentStoreEndpoint_resolvesTheDevicesStore_orTheStoreSent_orAsksToChoose() throws Exception {
        ok(call(putStore(storeA, "{ \"values\": { \"address\": \"A road 7\" } }"), owner, null, OWNER));
        String onA = ok(call(get("/api/settings/store"), both, deviceA));
        assertEquals(storeA.getId().intValue(), (Integer) JsonPath.read(onA, "$.storeId"));
        assertEquals("A road 7", JsonPath.read(onA, "$.fields.address.effective"));
        String sent = ok(call(get("/api/settings/store").param("storeId", String.valueOf(storeB.getId())), both, null));
        assertEquals(storeB.getId().intValue(), (Integer) JsonPath.read(sent, "$.storeId"));
        String single = ok(call(get("/api/settings/store"), mgrA, null));
        assertEquals(storeA.getId().intValue(), (Integer) JsonPath.read(single, "$.storeId"));
        assertEquals(400, call(get("/api/settings/store"), both, null).getResponse().getStatus(), "two stores, no device, none sent: choose");
        ok(call(json(put("/api/settings/store"), "{ \"values\": { \"phone\": \"012 777\" } }"), both, deviceB));
        assertEquals("012 777", JsonPath.read(ok(asOwner(get("/api/settings/stores/{id}", storeB.getId()))), "$.fields.phone.effective"));
        mode("ENFORCE");
        assertEquals(403, call(get("/api/settings/store").param("storeId", String.valueOf(storeB.getId())), mgrA, null).getResponse().getStatus());
    }

    @Test
    void authMe_tellsWhoMayEditTheCompanySettings() throws Exception {
        assertTrue((Boolean) JsonPath.read(ok(asOwner(get("/api/auth/me"))), "$.allStoresAccess"), "SYSTEM_GLOBAL_ACCESS (the OWNER role holds it)");
        assertFalse((Boolean) JsonPath.read(ok(call(get("/api/auth/me"), everywhere, null)), "$.allStoresAccess"),
                "membership of every store is not Top Management in the app (12.1)");
        assertFalse((Boolean) JsonPath.read(ok(call(get("/api/auth/me"), mgrA, null)), "$.allStoresAccess"));
        assertFalse((Boolean) JsonPath.read(ok(call(get("/api/auth/me"), both, null)), "$.allStoresAccess"));
    }

    // ── receipts ────────────────────────────────────────────────────────

    private long qrSaleAt(Store store, String tableNumber) throws Exception {
        long table = ((Number) JsonPath.read(ok(asOwner(json(post("/api/tables"), "{ \"tableNumber\": \"" + tableNumber + "\", \"capacity\": 2, \"storeId\": "
                + store.getId() + " }"))), "$.id")).longValue();
        String token = JsonPath.read(ok(asOwner(post("/api/tables/{id}/qr-token", table))), "$.qrToken");
        Product p = fx.product("Ms7 item", "2");
        jdbc.update("update products set track_inventory = 0 where id = ?", p.getId());
        em.clear();
        MvcResult r = mockMvc.perform(json(post("/api/public/qr/orders"), "{ \"tableToken\": \"%s\", \"roundId\": \"%s\", \"items\": [ { \"productId\": %d, \"quantity\": 1 } ] }"
                .formatted(token, UUID.randomUUID(), p.getId()))).andReturn();
        return ((Number) JsonPath.read(ok(r), "$.saleId")).longValue();
    }

    @Test
    void receiptsOfStoreAAndStoreB_showTheirOwnHeaderAndFooter_andInheritTheRest() throws Exception {
        ok(asOwner(putStore(storeA, "{ \"values\": { \"displayName\": \"Cafe Riverside\", \"address\": \"A road 7\", \"phone\": \"012 000 111\", "
                + "\"taxIdLine\": \"VAT A-123\", \"receiptFooter\": \"See you at the river\" } }")));
        ok(asOwner(putStore(storeB, "{ \"values\": { \"address\": \"B street 9\", \"receiptFooter\": \"Mountain thanks\" } }")));
        long saleA = qrSaleAt(storeA, "S7-A");
        long saleB = qrSaleAt(storeB, "S7-B");
        String ra = ok(asOwner(get("/api/pos/sales/{id}/receipt", saleA)));
        assertEquals("Cafe Riverside", JsonPath.read(ra, "$.businessName"));
        assertEquals("A road 7", JsonPath.read(ra, "$.address"));
        assertEquals("012 000 111", JsonPath.read(ra, "$.phone"));
        assertEquals("VAT A-123", JsonPath.read(ra, "$.taxIdLine"));
        assertEquals("See you at the river", JsonPath.read(ra, "$.footer"));
        String rb = ok(asOwner(get("/api/pos/sales/{id}/receipt", saleB)));
        assertEquals("Company Cafe", JsonPath.read(rb, "$.businessName"), "B inherits the company name");
        assertEquals("B street 9", JsonPath.read(rb, "$.address"));
        assertEquals("011 111", JsonPath.read(rb, "$.phone"), "B inherits the company phone");
        assertEquals("Mountain thanks", JsonPath.read(rb, "$.footer"));
        assertTrue(JsonPath.read(rb, "$.taxIdLine") == null);
    }

    @Test
    void theBusinessEndpoint_givesADeviceItsOwnStoresHeader_andAnAdminTheCompanyValues() throws Exception {
        ok(asOwner(putStore(storeA, "{ \"values\": { \"address\": \"A road 7\", \"receiptFooter\": \"A thanks\" } }")));
        String onA = ok(call(get("/api/settings/business"), both, deviceA, CASHIER));
        assertEquals("A road 7", JsonPath.read(onA, "$.address"));
        assertEquals("A thanks", JsonPath.read(onA, "$.receiptFooter"));
        assertEquals("Company Cafe", JsonPath.read(onA, "$.businessName"));
        String onB = ok(call(get("/api/settings/business"), both, deviceB, CASHIER));
        assertEquals("Company street 1", JsonPath.read(onB, "$.address"));
        String sent = ok(call(get("/api/settings/business").param("storeId", String.valueOf(storeA.getId())), both, null, CASHIER));
        assertEquals("A road 7", JsonPath.read(sent, "$.address"));
        String admin = ok(call(get("/api/settings/business"), owner, null, OWNER));
        assertEquals("Company street 1", JsonPath.read(admin, "$.address"), "an admin form that saves this back must not copy a store value into the company");
    }

    // ── realtime: OWNER / all-stores screens (decision 23) ──────────────

    private static final class Client {
        final WebSocketSession session = mock(WebSocketSession.class);
        final List<String> frames = new CopyOnWriteArrayList<>();

        Client() throws Exception {
            when(session.getId()).thenReturn("c-" + UUID.randomUUID());
            when(session.isOpen()).thenReturn(true);
            org.mockito.Mockito.doAnswer(inv -> {
                frames.add(((TextMessage) inv.getArgument(0)).getPayload());
                return null;
            }).when(session).sendMessage(any());
        }

        boolean got(long saleId) {
            return frames.stream().anyMatch(f -> f.contains("\"type\":\"NEW_ORDER\"") && f.contains("\"saleId\":" + saleId + ","));
        }
    }

    private Client connect(User user, String... roles) throws Exception {
        Client c = new Client();
        String token = jwtUtil.generateToken(user.getEmail(), List.of(roles), List.of("POS_SALE"), null);
        when(c.session.getUri()).thenReturn(new URI("ws://localhost/ws/qr-orders?token=" + token));
        wsHandler.afterConnectionEstablished(c.session);
        return c;
    }

    private void commit() {
        for (TransactionSynchronization s : new ArrayList<>(TransactionSynchronizationManager.getSynchronizations())) {
            s.afterCommit();
        }
    }

    @Test
    void anUnboundOwnerOrAllStoresScreen_getsEveryStoresEventsInEnforce_otherUnidentifiedScreensGetNothing() throws Exception {
        Integer ownerRole = jdbc.queryForObject("select id from roles where name = 'OWNER'", Integer.class);
        jdbc.update("insert into user_roles (user_id, role_id) values (?, ?)", owner.getId(), ownerRole);
        em.flush();
        mode("ENFORCE");
        Client ownerScreen = connect(owner, "OWNER");
        Client allStores = connect(everywhere, "MANAGER");
        Client twoStores = connect(both, "MANAGER");
        Client storeAScreen = connect(mgrA, "CASHIER");
        long saleA = qrSaleAt(storeA, "S7-RT-A");
        long saleB = qrSaleAt(storeB, "S7-RT-B");
        commit();
        for (long sale : new long[] {saleA, saleB}) {
            assertTrue(ownerScreen.got(sale), "owner, sale " + sale);
            assertTrue(allStores.got(sale), "all-stores user, sale " + sale);
            assertFalse(twoStores.got(sale), "two of three stores and no device: unidentified, so nothing");
        }
        assertTrue(storeAScreen.got(saleA));
        assertFalse(storeAScreen.got(saleB));
        for (Client c : List.of(ownerScreen, allStores, twoStores, storeAScreen)) {
            wsHandler.afterConnectionClosed(c.session, org.springframework.web.socket.CloseStatus.NORMAL);
        }
    }
}
