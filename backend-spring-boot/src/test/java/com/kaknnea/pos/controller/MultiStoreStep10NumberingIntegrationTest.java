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
 * Multi-store step 10 (the helpers are those of step 7): company limits need access to every store wherever they are edited, every receipt
 * type shows the sale's store header, a new store gets its settings row.
 * (Step 7 summary: settings at three levels (company, store, device). A store value overrides the company value, "empty" means
 * inherit; limits, alert hours, held-ticket timeout, require-shift and the receipt header / footer are read through ONE resolver; the
 * store API is store-scoped (AUDIT logs, ENFORCE 403), the company API needs access to every store; /api/auth/me and the receipt use the
 * effective values of the current / the sale's store. Also: an unbound OWNER / all-stores realtime screen gets every store's events.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class MultiStoreStep10NumberingIntegrationTest {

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

    private long qrSale() throws Exception {
        return (Long) qrOrder(tokenOf(tableOf(storeA, "S10-" + UUID.randomUUID().toString().substring(0, 5))))[0];
    }

    @Test
    void searchFindsADocumentByTheNumberOfItsCreationYear() throws Exception {
        long withNumber = qrSale();
        long withoutNumber = qrSale();
        em.flush();
        jdbc.update("update sales set created_at = '2025-12-31 12:00:00' where id in (?, ?)", withNumber, withoutNumber);
        jdbc.update("update sales set sale_number = ? where id = ?", String.format("TKT-2025-%05d", withNumber), withNumber); // issued in 2025
        jdbc.update("update sales set sale_number = null where id = ?", withoutNumber);
        em.clear();
        String shown1 = String.format("TKT-2025-%05d", withNumber);
        String shown2 = String.format("INV-2025-%05d", withoutNumber);
        String body = ok(call(get("/api/pos/sales").param("status", "HOLD").param("query", shown1), owner, null, BOSS));
        assertTrue(((List<Integer>) JsonPath.read(body, "$[*].id")).stream().anyMatch(i -> i.longValue() == withNumber), "stored number, creation year");
        body = ok(call(get("/api/pos/sales").param("status", "HOLD").param("query", shown2), owner, null, BOSS));
        assertTrue(((List<Integer>) JsonPath.read(body, "$[*].id")).stream().anyMatch(i -> i.longValue() == withoutNumber), "a number that is only derived");
    }

    @Test
    void aTicketIssuedLastYear_stillShowsLastYearsNumber_onTheReceiptAndTheCustomersOrderStatus() throws Exception {
        String token = tokenOf(tableOf(storeA, "S10-Y1"));
        long sale = (Long) qrOrder(token)[0];
        em.flush();
        jdbc.update("update sales set created_at = '2025-12-31 12:00:00', sale_number = ? where id = ?", String.format("TKT-2025-%05d", sale), sale);
        em.clear();
        Phase1Fixtures.signInAs(owner, BOSS);
        assertEquals(String.format("TKT-2025-%05d", sale), JsonPath.read(ok(call(get("/api/pos/sales/{id}/receipt", sale), owner, null, BOSS)), "$.saleNumber"));
        MvcResult status = mockMvc.perform(get("/api/public/qr/orders/{id}", sale).param("token", token)).andReturn();
        assertEquals(String.format("TKT-2025-%05d", sale), JsonPath.read(ok(status), "$.saleNumber"), "the number does not take the year of the day it is read");
    }

    @Test
    void deliveryNotesTakeTheirNumberFromTheLockedCounter_continuingFromTheHighest() throws Exception {
        jdbc.update("insert into document_counters (prefix, doc_type, last_number) values ('DN-', 'DELIVERY_NOTE', 500) on duplicate key update last_number = 500");
        long saleA = qrSale();
        long saleB = qrSale();
        em.flush();
        jdbc.update("update sales set status = 'PAID' where id in (?, ?)", saleA, saleB);
        em.clear();
        String a = ok(call(json(post("/api/delivery-notes"), "{ \"saleId\": " + saleA + ", \"deliveryDate\": \"2026-10-20\" }"), owner, null, BOSS));
        String b = ok(call(json(post("/api/delivery-notes"), "{ \"saleId\": " + saleB + ", \"deliveryDate\": \"2026-10-20\" }"), owner, null, BOSS));
        assertEquals("DN-00501", JsonPath.read(a, "$.noteNumber"));
        assertEquals("DN-00502", JsonPath.read(b, "$.noteNumber"));
    }
}
