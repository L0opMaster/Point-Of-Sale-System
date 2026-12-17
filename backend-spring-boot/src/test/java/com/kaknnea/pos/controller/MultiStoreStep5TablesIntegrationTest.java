package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import java.time.LocalDate;
import java.util.List;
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
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionTemplate;

/**
 * Multi-store step 5: tables and reservations belong to a store; table numbers are unique PER STORE; a table, reservation and dining
 * session are scoped by the caller's stores (AUDIT: allow + log; ENFORCE: 403 / filter); a QR order and a waiter order record the
 * table's store on arrival; the "Needs a store" list shows and assigns what has none.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class MultiStoreStep5TablesIntegrationTest {

    private static final String[] CASHIER = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_RESERVATION_MANAGE", "PERM_RESERVATION_VIEW",
            "PERM_DINING_SESSION_VIEW", "PERM_DINING_SESSION_MANAGE"};
    private static final String[] MANAGER = {"ROLE_MANAGER", "PERM_POS_SALE", "PERM_REPORTS_VIEW", "PERM_TABLE_MANAGE", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE",
            "PERM_RESERVATION_MANAGE", "PERM_RESERVATION_VIEW"};
    private static final String[] OWNER = {"ROLE_OWNER", "PERM_POS_SALE", "PERM_REPORTS_VIEW", "PERM_TABLE_MANAGE", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE",
            "PERM_RESERVATION_MANAGE", "PERM_RESERVATION_VIEW", "PERM_DINING_SESSION_VIEW", "PERM_DINING_SESSION_MANAGE"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private PlatformTransactionManager transactionManager;
    @Autowired private jakarta.persistence.EntityManager em;

    private Phase1Fixtures fx;
    private StoreTerminals terminals;
    private Store storeA;
    private Store storeB;
    private User onlyA;
    private User both;
    private User cashierNone;
    private User manager;
    private User owner;
    private Product product;
    private String deviceA;
    private String deviceB;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        terminals = new StoreTerminals(ctx.getBean(com.kaknnea.pos.repository.DeviceRepository.class),
                ctx.getBean(com.kaknnea.pos.repository.RegisterRepository.class), ctx.getBean(com.kaknnea.pos.repository.StoreRepository.class));
        storeA = fx.store("Ms5 A");
        storeB = fx.store("Ms5 B");
        onlyA = fx.member("onlyA", storeA);
        both = fx.member("both", storeA, storeB);
        cashierNone = fx.user("cashierNone");
        manager = fx.user("manager");
        owner = fx.user("owner");
        product = fx.product("Ms5 item", "2");
        jdbc.update("update products set track_inventory = 0 where id = ?", product.getId());
        // (the persisted flag above is not seen through the test's cached entity, and an order that carries a store is stock-checked since
        // Step 6) so the item is also in stock in both stores
        fx.stock(product, storeA, "100");
        fx.stock(product, storeB, "100");
        deviceA = terminals.forStore(storeA.getId());
        deviceB = terminals.forStore(storeB.getId());
    }

    @AfterEach
    void removeCommittedViolations() {
        TransactionTemplate tx = new TransactionTemplate(transactionManager);
        tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        tx.executeWithoutResult(s -> {
            for (Long id : jdbc.queryForList("select id from permission_violations where user_email like '%@phase1.test'", Long.class)) {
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
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, authorities.length == 0 ? CASHIER : authorities))).andReturn();
    }

    private MvcResult call(MockHttpServletRequestBuilder b, User who) throws Exception {
        return call(b, who, null);
    }

    private MvcResult asOwner(MockHttpServletRequestBuilder b) throws Exception {
        return call(b, owner, null, OWNER);
    }

    private MvcResult asManager(MockHttpServletRequestBuilder b) throws Exception {
        return call(b, manager, null, MANAGER);
    }

    private MockHttpServletRequestBuilder json(MockHttpServletRequestBuilder b, String body) {
        return b.contentType(MediaType.APPLICATION_JSON).content(body);
    }

    private MockHttpServletRequestBuilder newTable(String number, Long storeId) {
        return json(post("/api/tables"), "{ \"tableNumber\": \"%s\", \"capacity\": 4%s }".formatted(number, storeId == null ? "" : ", \"storeId\": " + storeId));
    }

    private long id(MvcResult r) throws Exception {
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.id")).longValue();
    }

    private long tableIn(Store store, String number) throws Exception {
        return id(asOwner(newTable(number, store.getId())));
    }

    /** A table that nobody has placed (as after V177 in a multi-store shop). */
    private long unassignedTable(String number) throws Exception {
        long t = id(asOwner(newTable(number, null)));
        jdbc.update("update tables set store_id = null where id = ?", t);
        return t;
    }

    private Long storeOfTable(long id) {
        em.flush();
        return jdbc.queryForObject("select store_id from tables where id = ?", Long.class, id);
    }

    private Long storeOfReservation(long id) {
        em.flush();
        return jdbc.queryForObject("select store_id from reservations where id = ?", Long.class, id);
    }

    private Long storeOfSale(long id) {
        em.flush();
        return jdbc.queryForObject("select store_id from sales where id = ?", Long.class, id);
    }

    private int violations(String who) {
        String sql = "select count(*) from permission_violations where `rule` = 'STORE_SCOPE_VIOLATION' and user_email = ?";
        TransactionTemplate tx = new TransactionTemplate(transactionManager);
        tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        return tx.execute(s -> jdbc.queryForObject(sql, Integer.class, who));
    }

    private int notices(String rule) {
        String sql = "select count(*) from permission_violations where `rule` = ? and created_at >= (NOW() - INTERVAL 1 MINUTE)";
        TransactionTemplate tx = new TransactionTemplate(transactionManager);
        tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        return tx.execute(s -> jdbc.queryForObject(sql, Integer.class, rule));
    }

    private List<Integer> ids(MvcResult r, String path) throws Exception {
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return JsonPath.read(r.getResponse().getContentAsString(), path);
    }

    private boolean has(List<Integer> ids, long id) {
        return ids.stream().anyMatch(i -> i.longValue() == id);
    }

    private String qrToken(long tableId) throws Exception {
        MvcResult r = asOwner(post("/api/tables/{id}/qr-token", tableId));
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return JsonPath.read(r.getResponse().getContentAsString(), "$.qrToken");
    }

    private MockHttpServletRequestBuilder qrOrder(String token) {
        return json(post("/api/public/qr/orders"), "{ \"tableToken\": \"%s\", \"roundId\": \"%s\", \"items\": [ { \"productId\": %d, \"quantity\": 1 } ] }"
                .formatted(token, UUID.randomUUID(), product.getId()));
    }

    private MockHttpServletRequestBuilder waiterOrder(long tableId) {
        return json(post("/api/pos/waiter-orders"), "{ \"tableId\": %d, \"roundId\": \"%s\", \"items\": [ { \"productId\": %d, \"quantity\": 1 } ] }"
                .formatted(tableId, UUID.randomUUID(), product.getId()));
    }

    private int reservationSlot = 0;

    private MockHttpServletRequestBuilder reservation(long tableId, Long storeId) {
        String time = (10 + 2 * (reservationSlot++ % 10)) + ":00"; // a different time for every call: one table cannot be booked twice at once
        return json(post("/api/pos/reservations"), ("{ \"tableId\": %d, \"customerName\": \"Guest\", \"customerPhone\": \"012345678\", "
                + "\"reservationDate\": \"%s\", \"reservationTime\": \"%s\", \"guestCount\": 2%s }")
                .formatted(tableId, LocalDate.now().plusDays(3), time, storeId == null ? "" : ", \"storeId\": " + storeId));
    }

    // ── table numbers are unique per store ──────────────────────────────

    @Test
    void twoStoresMayEachHaveATableNumberedOne_butNotTwiceInTheSameStore() throws Exception {
        long a = tableIn(storeA, "1");
        long b = tableIn(storeB, "1");
        assertEquals(storeA.getId(), storeOfTable(a));
        assertEquals(storeB.getId(), storeOfTable(b));
        MvcResult dup = asOwner(newTable("1", storeA.getId()));
        assertEquals(400, dup.getResponse().getStatus());
        assertTrue(dup.getResponse().getContentAsString().contains("already exists"));
    }

    @Test
    void renamingATableIsCheckedInItsOwnStoreOnly() throws Exception {
        long a2 = tableIn(storeA, "2");
        tableIn(storeB, "9");
        tableIn(storeA, "3");
        assertEquals(200, asOwner(json(put("/api/tables/{id}", a2), "{ \"tableNumber\": \"9\", \"capacity\": 4 }")).getResponse().getStatus());
        assertEquals(400, asOwner(json(put("/api/tables/{id}", a2), "{ \"tableNumber\": \"3\", \"capacity\": 4 }")).getResponse().getStatus());
    }

    @Test
    void aTableCreatedOnADevice_belongsToThatDevicesStore() throws Exception {
        MvcResult r = call(newTable("D1", null), both, deviceB, MANAGER);
        assertEquals(storeB.getId(), storeOfTable(id(r)));
    }

    // ── scoping ─────────────────────────────────────────────────────────

    @Test
    void theTableList_inEnforce_isTheCallersStore_inAudit_everythingLogged_ownerMayFilter() throws Exception {
        long a = tableIn(storeA, "S1");
        long b = tableIn(storeB, "S1");
        mode("ENFORCE");
        List<Integer> mine = ids(call(get("/api/tables/active"), onlyA), "$[*].id");
        assertTrue(has(mine, a) && !has(mine, b));
        List<Integer> onDeviceB = ids(call(get("/api/tables/active"), both, deviceB), "$[*].id");
        assertTrue(has(onDeviceB, b) && !has(onDeviceB, a));
        List<Integer> all = ids(asOwner(get("/api/tables/active")), "$[*].id");
        assertTrue(has(all, a) && has(all, b));
        List<Integer> onlyB = ids(asOwner(get("/api/tables/active").param("storeId", String.valueOf(storeB.getId()))), "$[*].id");
        assertTrue(has(onlyB, b) && !has(onlyB, a));
        assertEquals(403, call(get("/api/tables/active").param("storeId", String.valueOf(storeB.getId())), onlyA).getResponse().getStatus());
        mode("AUDIT");
        List<Integer> audit = ids(call(get("/api/tables/active"), onlyA), "$[*].id");
        assertTrue(has(audit, a) && has(audit, b));
        assertTrue(violations(onlyA.getEmail()) >= 1);
    }

    @Test
    void aStoreADevice_cannotOrderForAStoreBTable_inEnforce_andIsLoggedInAudit() throws Exception {
        long b = tableIn(storeB, "W1");
        mode("AUDIT");
        assertEquals(200, call(waiterOrder(b), both, deviceA).getResponse().getStatus());
        assertTrue(violations(both.getEmail()) >= 1);
        mode("ENFORCE");
        assertEquals(403, call(waiterOrder(b), both, deviceA).getResponse().getStatus());
    }

    @Test
    void aStoreADevice_cannotReserveAStoreBTable_inEnforce() throws Exception {
        long b = tableIn(storeB, "R1");
        mode("ENFORCE");
        assertEquals(403, call(reservation(b, null), both, deviceA).getResponse().getStatus());
        assertEquals(200, call(reservation(b, null), both, deviceB).getResponse().getStatus());
    }

    @Test
    void theReservationList_isScoped() throws Exception {
        long a = tableIn(storeA, "L1");
        long b = tableIn(storeB, "L1");
        long ra = id(call(reservation(a, null), both, deviceA));
        long rb = id(call(reservation(b, null), both, deviceB));
        mode("ENFORCE");
        List<Integer> mine = ids(call(get("/api/pos/reservations"), both, deviceA), "$[*].id");
        assertTrue(has(mine, ra) && !has(mine, rb));
        List<Integer> all = ids(asOwner(get("/api/pos/reservations")), "$[*].id");
        assertTrue(has(all, ra) && has(all, rb));
        List<Integer> onlyB = ids(asOwner(get("/api/pos/reservations").param("storeId", String.valueOf(storeB.getId()))), "$[*].id");
        assertTrue(has(onlyB, rb) && !has(onlyB, ra));
        assertEquals(403, call(get("/api/pos/reservations/{id}", rb), both, deviceA).getResponse().getStatus());
    }

    @Test
    void aReservationOnAStoreBTable_cannotBeSetToStoreA() throws Exception {
        long b = tableIn(storeB, "M1");
        MvcResult wrong = asOwner(reservation(b, storeA.getId()));
        assertEquals(400, wrong.getResponse().getStatus(), wrong.getResponse().getContentAsString());
        long ok = id(asOwner(reservation(b, storeB.getId())));
        assertEquals(storeB.getId(), storeOfReservation(ok));
        long inherited = id(asOwner(reservation(b, null)));
        assertEquals(storeB.getId(), storeOfReservation(inherited), "the table's store");
    }

    @Test
    void aTableWithNoStore_isForOwnersAndManagers_inEnforce() throws Exception {
        long t = unassignedTable("N1");
        mode("ENFORCE");
        assertTrue(!has(ids(call(get("/api/tables/active"), onlyA), "$[*].id"), t));
        assertTrue(has(ids(asManager(get("/api/tables/active")), "$[*].id"), t));
        assertTrue(has(ids(asOwner(get("/api/tables/active")), "$[*].id"), t));
        assertEquals(403, call(waiterOrder(t), cashierNone).getResponse().getStatus());
        mode("AUDIT");
        assertEquals(200, call(waiterOrder(t), cashierNone).getResponse().getStatus());
    }

    // ── QR and waiter orders ────────────────────────────────────────────

    @Test
    void aQrOrderOnAStoreBTable_arrivesWithStoreB() throws Exception {
        long b = tableIn(storeB, "Q1");
        String token = qrToken(b);
        MvcResult r = mockMvc.perform(qrOrder(token)).andReturn();
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        long saleId = ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.saleId")).longValue();
        assertEquals(storeB.getId(), storeOfSale(saleId), "recorded on arrival, not when staff accept it");
        MvcResult info = mockMvc.perform(get("/api/public/qr/tables/{token}", token)).andReturn();
        assertEquals(storeB.getId().longValue(), ((Number) JsonPath.read(info.getResponse().getContentAsString(), "$.storeId")).longValue());
    }

    @Test
    void aQrOrderOnATableWithNoStore_keepsTodaysBehaviour_andIsLogged() throws Exception {
        long t = unassignedTable("Q2");
        String token = qrToken(t);
        int before = notices("TABLE_WITHOUT_STORE");
        MvcResult r = mockMvc.perform(qrOrder(token)).andReturn();
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        long saleId = ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.saleId")).longValue();
        assertNull(storeOfSale(saleId));
        assertTrue(notices("TABLE_WITHOUT_STORE") > before);
    }

    @Test
    void aWaiterOrderOnAStoreBTable_recordsStoreB() throws Exception {
        long b = tableIn(storeB, "W2");
        MvcResult r = call(waiterOrder(b), both, deviceB);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        long saleId = ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.saleId")).longValue();
        assertEquals(storeB.getId(), storeOfSale(saleId));
    }

    @Test
    void aTicketHeldOnATable_takesTheTablesStore() throws Exception {
        long b = tableIn(storeB, "H1");
        String name = jdbc.queryForObject("select table_number from tables where id = ?", String.class, b);
        String cart = "[ { \"qty\": 1, \"unitPrice\": 2.50, \"product\": { \"id\": %d, \"price\": 2.50 } } ]".formatted(product.getId());
        MvcResult r = call(json(post("/api/pos/open-tickets"), "{ \"status\": \"open\", \"tableName\": \"" + name + "\", \"storeId\": " + storeB.getId() + ", \"cart\": " + cart + " }"),
                both, deviceB);
        assertEquals(storeB.getId(), storeOfSale(id(r)));
    }

    // ── assigning a table to a store ────────────────────────────────────

    @Test
    void aTableManagerAssignsAnUnassignedTable_andMovesItOnlyWithoutAnOpenSession() throws Exception {
        long t = unassignedTable("T1");
        MockHttpServletRequestBuilder assign = json(put("/api/tables/{id}/store", t), "{ \"storeId\": " + storeA.getId() + " }");
        assertEquals(403, call(assign, cashierNone).getResponse().getStatus(), "needs table management");
        assertEquals(200, asManager(json(put("/api/tables/{id}/store", t), "{ \"storeId\": " + storeA.getId() + " }")).getResponse().getStatus());
        assertEquals(storeA.getId(), storeOfTable(t));
        // an open session blocks moving it to another store
        assertEquals(200, asOwner(waiterOrder(t)).getResponse().getStatus());
        MvcResult blocked = asOwner(json(put("/api/tables/{id}/store", t), "{ \"storeId\": " + storeB.getId() + " }"));
        assertEquals(400, blocked.getResponse().getStatus(), blocked.getResponse().getContentAsString());
        assertEquals(storeA.getId(), storeOfTable(t));
        // a free table can move
        long free = tableIn(storeA, "T2");
        assertEquals(200, asOwner(json(put("/api/tables/{id}/store", free), "{ \"storeId\": " + storeB.getId() + " }")).getResponse().getStatus());
        assertEquals(storeB.getId(), storeOfTable(free));
    }

    // ── "Needs a store" ─────────────────────────────────────────────────

    @Test
    void theNeedsAStoreList_showsWhatHasNone_marksOldTickets_andAssigns() throws Exception {
        long table = unassignedTable("U1");
        long unassignedTicketId = id(call(json(post("/api/pos/open-tickets"), "{ \"status\": \"open\", \"cart\": [ { \"qty\": 1, \"unitPrice\": 2.50, \"product\": { \"id\": "
                + product.getId() + ", \"price\": 2.50 } } ] }"), both));
        assertNull(storeOfSale(unassignedTicketId));
        long old = id(call(json(post("/api/pos/open-tickets"), "{ \"status\": \"open\", \"cart\": [ { \"qty\": 1, \"unitPrice\": 2.50, \"product\": { \"id\": "
                + product.getId() + ", \"price\": 2.50 } } ] }"), both));
        jdbc.update("update sales set created_at = NOW() - INTERVAL 6 HOUR where id = ?", old);
        long res = id(asOwner(reservation(table, null)));
        assertNull(storeOfReservation(res));

        mode("ENFORCE");
        assertEquals(403, call(get("/api/pos/needs-store"), cashierNone).getResponse().getStatus(), "managers and owners only");
        MvcResult r = asManager(get("/api/pos/needs-store"));
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        String body = r.getResponse().getContentAsString();
        assertEquals(4, ((Number) JsonPath.read(body, "$.alertHours")).intValue());
        assertTrue(has(JsonPath.read(body, "$.tickets[*].id"), unassignedTicketId));
        assertEquals(Boolean.TRUE, ((List<Boolean>) JsonPath.read(body, "$.tickets[?(@.id == " + old + ")].overdue")).get(0));
        assertEquals(Boolean.FALSE, ((List<Boolean>) JsonPath.read(body, "$.tickets[?(@.id == " + unassignedTicketId + ")].overdue")).get(0));
        assertTrue(has(JsonPath.read(body, "$.tables[*].id"), table));
        assertTrue(has(JsonPath.read(body, "$.reservations[*].id"), res));
        assertTrue(has(JsonPath.read(body, "$.stores[*].id"), storeA.getId()) && has(JsonPath.read(body, "$.stores[*].id"), storeB.getId()), "the stores to place things in");

        // assign each
        String store = "{ \"storeId\": " + storeA.getId() + " }";
        assertEquals(200, asManager(json(post("/api/pos/needs-store/tickets/{id}/store", unassignedTicketId), store)).getResponse().getStatus());
        assertEquals(200, asManager(json(post("/api/pos/needs-store/tables/{id}/store", table), store)).getResponse().getStatus());
        assertEquals(200, asManager(json(post("/api/pos/needs-store/reservations/{id}/store", res), store)).getResponse().getStatus());
        assertEquals(storeA.getId(), storeOfSale(unassignedTicketId));
        assertEquals(storeA.getId(), storeOfTable(table));
        assertEquals(storeA.getId(), storeOfReservation(res));
        String after = asManager(get("/api/pos/needs-store")).getResponse().getContentAsString();
        assertTrue(!has(JsonPath.read(after, "$.tickets[*].id"), unassignedTicketId));
        assertTrue(!has(JsonPath.read(after, "$.tables[*].id"), table));
        assertTrue(!has(JsonPath.read(after, "$.reservations[*].id"), res));
        // unassigned tickets are never auto-voided
        assertEquals("HOLD", jdbc.queryForObject("select status from sales where id = ?", String.class, old));
    }
}
