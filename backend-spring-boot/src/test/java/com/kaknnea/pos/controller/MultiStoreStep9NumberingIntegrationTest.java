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
import com.kaknnea.pos.domain.Shift;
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
 * Multi-store step 9 (the helpers are those of step 7): company limits need access to every store wherever they are edited, every receipt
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
class MultiStoreStep9NumberingIntegrationTest {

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

    @Autowired private com.kaknnea.pos.service.SaleService saleService;
    @Autowired private com.kaknnea.pos.service.EmailService emailService;
    @Autowired private com.kaknnea.pos.repository.ShiftRepository shifts;
    @Autowired private com.kaknnea.pos.repository.DeviceRepository devices;

    private static final String[] BOSS = {"ROLE_OWNER", "PERM_POS_SALE", "PERM_SETTINGS_MANAGE", "PERM_REPORTS_VIEW", "PERM_TABLE_MANAGE", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE",
            "PERM_STORE_MANAGE", "PERM_DINING_SESSION_VIEW", "PERM_DINING_SESSION_MANAGE", "PERM_POS_REFUND"};

    private void prefix(Store store, String value) throws Exception {
        ok(call(putStore(store, "{ \"values\": { \"invoicePrefix\": \"" + value + "\" } }"), owner, null, BOSS));
    }

    private long tableOf(Store store, String number) throws Exception {
        return ((Number) JsonPath.read(ok(call(json(post("/api/tables"), "{ \"tableNumber\": \"" + number + "\", \"capacity\": 2, \"storeId\": "
                + store.getId() + " }"), owner, null, BOSS)), "$.id")).longValue();
    }

    private Product item;

    private Product item() {
        if (item == null) {
            item = fx.product("Ms9 item", "2");
            jdbc.update("update products set track_inventory = 0 where id = ?", item.getId());
            em.clear();
        }
        return item;
    }

    /** A QR order at a table: returns {saleId, saleNumber}. */
    private Object[] qrOrder(String token) throws Exception {
        MvcResult r = mockMvc.perform(json(post("/api/public/qr/orders"), "{ \"tableToken\": \"%s\", \"roundId\": \"%s\", \"items\": [ { \"productId\": %d, \"quantity\": 1 } ] }"
                .formatted(token, UUID.randomUUID(), item().getId()))).andReturn();
        String body = ok(r);
        return new Object[] {((Number) JsonPath.read(body, "$.saleId")).longValue(), JsonPath.read(body, "$.saleNumber")};
    }

    private String tokenOf(long table) throws Exception {
        return JsonPath.read(ok(call(post("/api/tables/{id}/qr-token", table), owner, null, BOSS)), "$.qrToken");
    }

    private String storedNumber(long saleId) {
        em.flush();
        return jdbc.queryForObject("select sale_number from sales where id = ?", String.class, saleId);
    }

    // ── data: prefix field ──────────────────────────────────────────────

    @Test
    void aStoreCreatedInAMultiStoreShop_getsADefaultPrefix_thatIsUniqueAndEditable() throws Exception {
        MvcResult created = call(json(post("/api/stores"), "{ \"name\": \"Ms9 New Branch\" }"), owner, null, BOSS);
        long id = ((Number) JsonPath.read(ok(created), "$.id")).longValue();
        String body = ok(call(get("/api/settings/stores/{id}", id), owner, null, BOSS));
        assertEquals("S" + id + "-", JsonPath.read(body, "$.fields.invoicePrefix.value"));
        prefix(storeA, "RIV-");
        assertEquals("RIV-", JsonPath.read(ok(call(get("/api/settings/stores/{id}", storeA.getId()), owner, null, BOSS)), "$.fields.invoicePrefix.effective"));
    }

    @Test
    void thePrefixIsValidated_unique_notALegacyOne_andCanBeCleared() throws Exception {
        prefix(storeA, "RIV-");
        assertEquals(400, call(putStore(storeB, "{ \"values\": { \"invoicePrefix\": \"riv-\" } }"), owner, null, BOSS).getResponse().getStatus(), "taken (any case)");
        for (String bad : new String[] {"INV-", "SR", "tkt-", "A B", "waytoolongprefix-1234567890", "x<y"}) {
            assertEquals(400, call(putStore(storeB, "{ \"values\": { \"invoicePrefix\": \"" + bad + "\" } }"), owner, null, BOSS).getResponse().getStatus(), bad);
        }
        prefix(storeB, "MNT-");
        ok(call(putStore(storeB, "{ \"clear\": [ \"invoicePrefix\" ] }"), owner, null, BOSS));
        assertTrue(JsonPath.read(ok(call(get("/api/settings/stores/{id}", storeB.getId()), owner, null, BOSS)), "$.fields.invoicePrefix.value") == null);
    }

    @Test
    void thePrefixChangeNeedsSettingsManageForThatStore() throws Exception {
        mode("ENFORCE");
        assertEquals(403, call(putStore(storeB, "{ \"values\": { \"invoicePrefix\": \"X1-\" } }"), mgrA, null).getResponse().getStatus());
        assertEquals(200, call(putStore(storeA, "{ \"values\": { \"invoicePrefix\": \"X1-\" } }"), mgrA, null).getResponse().getStatus());
        assertEquals(403, call(putStore(storeA, "{ \"values\": { \"invoicePrefix\": \"X2-\" } }"), mgrA, null, CASHIER).getResponse().getStatus());
    }

    // ── numbering: each store has its own prefix and counter ────────────

    @Test
    void twoStoresIssueTheirOwnNumbers_independently() throws Exception {
        prefix(storeA, "A-");
        prefix(storeB, "B-");
        String tokA = tokenOf(tableOf(storeA, "S9-A"));
        String tokB = tokenOf(tableOf(storeB, "S9-B"));
        assertEquals("A-00001", qrOrder(tokA)[1]);
        assertEquals("B-00001", qrOrder(tokB)[1]);
        assertEquals("A-00002", qrOrder(tokA)[1]);
        assertEquals("B-00002", qrOrder(tokB)[1]);
        assertEquals("A-00003", qrOrder(tokA)[1]);
    }

    @Test
    void theNumberIsStoredInFull_onTheSale_theReceipt_thePdfAndTheEmail() throws Exception {
        prefix(storeA, "A-");
        Object[] sale = qrOrder(tokenOf(tableOf(storeA, "S9-R")));
        long id = (Long) sale[0];
        assertEquals("A-00001", storedNumber(id));
        em.clear();
        Phase1Fixtures.signInAs(owner, BOSS);
        assertTrue(ok(call(get("/api/pos/sales/{id}/receipt", id), owner, null, BOSS)).contains("\"saleNumber\":\"A-00001\""));
        assertTrue(saleService.invoiceHtml(id, false).contains("A-00001"), "A4");
        assertTrue(saleService.invoiceHtml(id, true).contains("A-00001"), "80 mm");
        assertTrue(emailService.buildReceiptEmailHtml(saleService.receipt(id), "Guest").contains("A-00001"), "email");
    }

    @Test
    void aStoreWithoutAPrefix_keepsTheCurrentFormat_andNeverBorrowsAnotherStoresCounter() throws Exception {
        prefix(storeA, "A-");
        String tokA = tokenOf(tableOf(storeA, "S9-L1"));
        String tokB = tokenOf(tableOf(storeB, "S9-L2")); // store B has no prefix: today's format
        qrOrder(tokA);
        Object[] b = qrOrder(tokB);
        long id = (Long) b[0];
        assertEquals(String.format("TKT-%d-%05d", java.time.Year.now().getValue(), id), b[1]);
        assertEquals("A-00002", qrOrder(tokA)[1], "A's counter was not touched by B");
    }

    @Test
    void changingAPrefixAffectsOnlyNewDocuments_andACounterIsNeverReusedUnderTheSamePrefix() throws Exception {
        prefix(storeA, "A-");
        String tokA = tokenOf(tableOf(storeA, "S9-C1"));
        long first = (Long) qrOrder(tokA)[0];
        prefix(storeA, "AA-");
        assertEquals("A-00001", storedNumber(first), "the old document keeps its number");
        assertEquals("AA-00001", qrOrder(tokA)[1]);
        // another store takes the old prefix: it continues that prefix's sequence, so nothing can collide
        prefix(storeB, "A-");
        String tokB = tokenOf(tableOf(storeB, "S9-C2"));
        assertEquals("A-00002", qrOrder(tokB)[1]);
    }

    @Test
    void clearingAPrefix_returnsToTheCurrentFormat_forNewDocuments() throws Exception {
        prefix(storeA, "A-");
        String tokA = tokenOf(tableOf(storeA, "S9-D1"));
        qrOrder(tokA);
        ok(call(putStore(storeA, "{ \"clear\": [ \"invoicePrefix\" ] }"), owner, null, BOSS));
        Object[] n = qrOrder(tokA);
        assertEquals(String.format("TKT-%d-%05d", java.time.Year.now().getValue(), (Long) n[0]), n[1]);
    }

    @Test
    void aHeldTicketOfAPrefixedStore_isNumberedFromItsStoresCounter() throws Exception {
        prefix(storeB, "B-");
        MvcResult r = call(json(post("/api/pos/open-tickets"), "{ \"status\": \"open\", \"cart\": [ { \"qty\": 1, \"unitPrice\": 2.50, \"product\": { \"id\": "
                + item().getId() + ", \"price\": 2.50 } } ] }"), both, deviceB, CASHIER);
        long id = ((Number) JsonPath.read(ok(r), "$.id")).longValue();
        assertEquals("B-00001", storedNumber(id));
    }

    // ── bills and refunds ───────────────────────────────────────────────

    private Shift openShift(User who, Store store) {
        Shift s = new Shift();
        s.setOpenedBy(who);
        s.setStore(store);
        s.setStatus("OPEN");
        s.setOpeningCash(BigDecimal.ZERO);
        return shifts.saveAndFlush(s);
    }

    /** Orders at a table of {@code store}, accepted, and paid in cash by the owner on a shift of that store; returns {sessionId, saleId, billNumber}. */
    private Object[] paidBill(Store store, String tableNumber) throws Exception {
        long table = tableOf(store, tableNumber);
        Object[] order = qrOrder(tokenOf(table));
        long saleId = (Long) order[0];
        em.flush();
        jdbc.update("update sales set acceptance_status = 'ACCEPTED' where id = ?", saleId);
        em.clear();
        Shift shift = shifts.findByOpenedByIdAndStatus(owner.getId(), "OPEN").stream().filter(s -> s.getStore().getId().equals(store.getId())).findFirst()
                .orElseGet(() -> openShift(owner, store));
        long session = ((Number) JsonPath.read(ok(call(get("/api/pos/dining-sessions/active").param("tableId", String.valueOf(table)), owner, null, BOSS)), "$.id")).longValue();
        String body = ok(call(json(post("/api/pos/dining-sessions/{id}/pay", session), "{ \"payments\": [ { \"method\": \"CASH\", \"amount\": 50 } ] }"), owner, null, BOSS));
        // the shift is closed again so the next store's bill uses its own shift
        shift.setStatus("CLOSED");
        shifts.saveAndFlush(shift);
        return new Object[] {session, saleId, JsonPath.read(body, "$.billNumber")};
    }

    @Test
    void billNumbersAreNumberedPerStore_andAStoreWithoutAPrefixKeepsTheCurrentFormat() throws Exception {
        prefix(storeA, "A-");
        prefix(storeB, "B-");
        assertEquals("A-B00001", paidBill(storeA, "S9-B1")[2]);
        assertEquals("B-B00001", paidBill(storeB, "S9-B2")[2]);
        assertEquals("A-B00002", paidBill(storeA, "S9-B3")[2]);
        ok(call(putStore(storeB, "{ \"clear\": [ \"invoicePrefix\" ] }"), owner, null, BOSS));
        Object[] legacy = paidBill(storeB, "S9-B4");
        assertEquals(String.format("BILL-%d-%05d", java.time.Year.now().getValue(), (Long) legacy[0]), legacy[2]);
    }

    @Test
    void refundsAreNumberedPerStore() throws Exception {
        prefix(storeA, "A-");
        prefix(storeB, "B-");
        Object[] billA = paidBill(storeA, "S9-F1");
        Object[] billB = paidBill(storeB, "S9-F2");
        Shift shiftA = openShift(owner, storeA);
        ok(call(json(post("/api/pos/sales/{id}/refund", billA[1]), "{ \"amount\": 10, \"method\": \"CASH\", \"reason\": \"test\" }"), owner, null, BOSS));
        shiftA.setStatus("CLOSED");
        shifts.saveAndFlush(shiftA);
        openShift(owner, storeB);
        ok(call(json(post("/api/pos/sales/{id}/refund", billB[1]), "{ \"amount\": 10, \"method\": \"CASH\", \"reason\": \"test\" }"), owner, null, BOSS));
        em.flush();
        assertEquals("A-R00001", jdbc.queryForObject("select reference_number from payments where sale_id = ? and amount < 0", String.class, billA[1]));
        assertEquals("B-R00001", jdbc.queryForObject("select reference_number from payments where sale_id = ? and amount < 0", String.class, billB[1]));
    }

    // ── searching by number ─────────────────────────────────────────────

    @Test
    void receiptsCanBeFoundByNumber_withAndWithoutThePrefix() throws Exception {
        prefix(storeA, "A-");
        Object[] bill = paidBill(storeA, "S9-S1");
        long saleId = (Long) bill[1];
        em.flush();
        String number = jdbc.queryForObject("select sale_number from sales where id = ?", String.class, saleId);
        assertEquals("A-00001", number);
        for (String q : new String[] {"A-00001", "a-00001", "00001"}) {
            String body = ok(call(get("/api/pos/sales").param("query", q).param("status", "PAID"), owner, null, BOSS));
            List<Integer> ids = JsonPath.read(body, "$[*].id");
            assertTrue(ids.stream().anyMatch(i -> i.longValue() == saleId), "query " + q);
        }
    }
}
