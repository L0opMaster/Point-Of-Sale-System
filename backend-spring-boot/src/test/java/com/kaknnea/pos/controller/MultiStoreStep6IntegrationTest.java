package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.security.JwtUtil;
import com.kaknnea.pos.service.KitchenTicketService;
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
import org.mockito.invocation.InvocationOnMock;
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
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketMessage;
import org.springframework.web.socket.WebSocketSession;

/**
 * Multi-store step 6: stock for QR / waiter orders and the catalogs is the TABLE'S store, open orders reserve stock only in their own
 * store, kitchen tickets and the kitchen / POS WebSocket feed are per store, a dining-session payment checks the table's store, and the
 * paged table search scopes before it pages.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class MultiStoreStep6IntegrationTest {

    private static final String[] CASHIER = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_DINING_SESSION_VIEW", "PERM_DINING_SESSION_MANAGE",
            "PERM_PAY_DINING_SESSION"};
    private static final String[] OWNER = {"ROLE_OWNER", "PERM_POS_SALE", "PERM_REPORTS_VIEW", "PERM_TABLE_MANAGE", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE",
            "PERM_DINING_SESSION_VIEW", "PERM_DINING_SESSION_MANAGE", "PERM_RESERVATION_VIEW"};

    /** The store switcher's caller: holds SYSTEM_GLOBAL_ACCESS, so it may read any store (a role name alone grants nothing). */
    private static final String[] OWNER_ALL_STORES = {"ROLE_OWNER", "PERM_SYSTEM_GLOBAL_ACCESS", "PERM_POS_SALE", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE"};

    /** A branch manager: reads the item and stock lists, holds no all-stores access. */
    private static final String[] BRANCH_MANAGER = {"ROLE_MANAGER", "PERM_CATALOG_ITEMS_VIEW", "PERM_INV_STOCK_LEVELS_VIEW", "PERM_INV_PURCHASES_VIEW"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private PlatformTransactionManager transactionManager;
    @Autowired private jakarta.persistence.EntityManager em;
    @Autowired private JwtUtil jwtUtil;
    @Autowired private QrOrderBroadcastWebSocketHandler wsHandler;
    @Autowired private KitchenTicketService kitchenTickets;
    @Autowired private ShiftRepository shifts;
    @Autowired private DeviceRepository devices;

    private Phase1Fixtures fx;
    private StoreTerminals terminals;
    private Store storeA;
    private Store storeB;
    private User onlyA;
    private User onlyB;
    private User both;
    private User owner;
    private Product onlyInA;
    private Product inBoth;
    private String deviceA;
    private String deviceB;
    private long tableA;
    private long tableB;
    private String tokenA;
    private String tokenB;

    @BeforeEach
    void setUp() throws Exception {
        fx = new Phase1Fixtures(ctx);
        terminals = new StoreTerminals(devices, ctx.getBean(com.kaknnea.pos.repository.RegisterRepository.class),
                ctx.getBean(com.kaknnea.pos.repository.StoreRepository.class));
        storeA = fx.store("Ms6 A");
        storeB = fx.store("Ms6 B");
        onlyA = fx.member("s6onlyA", storeA);
        onlyB = fx.member("s6onlyB", storeB);
        both = fx.member("s6both", storeA, storeB);
        owner = fx.user("s6owner");
        onlyInA = fx.product("Ms6 only in A", "2");
        inBoth = fx.product("Ms6 in both", "2");
        fx.stock(onlyInA, storeA, "5");
        fx.stock(inBoth, storeA, "5");
        fx.stock(inBoth, storeB, "3");
        deviceA = terminals.forStore(storeA.getId());
        deviceB = terminals.forStore(storeB.getId());
        tableA = tableIn(storeA, "S6-1");
        tableB = tableIn(storeB, "S6-1");
        tokenA = qrToken(tableA);
        tokenB = qrToken(tableB);
    }

    @AfterEach
    void removeCommittedViolations() {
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
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, authorities.length == 0 ? CASHIER : authorities))).andReturn();
    }

    private MvcResult call(MockHttpServletRequestBuilder b, User who) throws Exception {
        return call(b, who, null);
    }

    private MvcResult asOwner(MockHttpServletRequestBuilder b) throws Exception {
        return call(b, owner, null, OWNER);
    }

    private MockHttpServletRequestBuilder json(MockHttpServletRequestBuilder b, String body) {
        return b.contentType(MediaType.APPLICATION_JSON).content(body);
    }

    private long id(MvcResult r) throws Exception {
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.id")).longValue();
    }

    private long tableIn(Store store, String number) throws Exception {
        return id(asOwner(json(post("/api/tables"), "{ \"tableNumber\": \"%s\", \"capacity\": 4, \"storeId\": %d }".formatted(number, store.getId()))));
    }

    private String qrToken(long tableId) throws Exception {
        MvcResult r = asOwner(post("/api/tables/{id}/qr-token", tableId));
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return JsonPath.read(r.getResponse().getContentAsString(), "$.qrToken");
    }

    private MockHttpServletRequestBuilder qrOrder(String token, Product p, int qty) {
        return json(post("/api/public/qr/orders"), "{ \"tableToken\": \"%s\", \"roundId\": \"%s\", \"items\": [ { \"productId\": %d, \"quantity\": %d } ] }"
                .formatted(token, UUID.randomUUID(), p.getId(), qty));
    }

    private MockHttpServletRequestBuilder waiterOrder(long tableId, Product p, int qty) {
        return json(post("/api/pos/waiter-orders"), "{ \"tableId\": %d, \"roundId\": \"%s\", \"items\": [ { \"productId\": %d, \"quantity\": %d } ] }"
                .formatted(tableId, UUID.randomUUID(), p.getId(), qty));
    }

    private long saleId(MvcResult r) throws Exception {
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.saleId")).longValue();
    }

    private BigDecimal available(MvcResult r, Product p) throws Exception {
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        List<Object> v = JsonPath.read(r.getResponse().getContentAsString(), "$[?(@.id==" + p.getId() + ")].availableSaleQty");
        assertEquals(1, v.size(), "product " + p.getId() + " missing from the catalog");
        return new BigDecimal(v.get(0).toString());
    }

    private int violations(String who) {
        String sql = "select count(*) from permission_violations where `rule` = 'STORE_SCOPE_VIOLATION' and user_email = ?";
        TransactionTemplate tx = new TransactionTemplate(transactionManager);
        tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        return tx.execute(s -> jdbc.queryForObject(sql, Integer.class, who));
    }

    private void accept(long saleId) {
        em.flush();
        jdbc.update("update sales set acceptance_status = 'ACCEPTED' where id = ?", saleId);
        em.clear();
    }

    // ── 1. stock for QR and waiter orders is the table's store ──────────

    @Test
    void qrOrder_forAnItemInStockInStoreAOnly_isAcceptedAtAStoreATable_andRefusedAtAStoreBTable() throws Exception {
        assertEquals(200, mockMvc.perform(qrOrder(tokenA, onlyInA, 1)).andReturn().getResponse().getStatus());
        MvcResult refused = mockMvc.perform(qrOrder(tokenB, onlyInA, 1)).andReturn();
        assertEquals(400, refused.getResponse().getStatus(), refused.getResponse().getContentAsString());
        assertTrue(refused.getResponse().getContentAsString().toLowerCase().contains("stock"), refused.getResponse().getContentAsString());
    }

    @Test
    void waiterOrder_forAnItemInStockInStoreAOnly_isAcceptedAtAStoreATable_andRefusedAtAStoreBTable() throws Exception {
        assertEquals(200, asOwner(waiterOrder(tableA, onlyInA, 1)).getResponse().getStatus());
        MvcResult refused = asOwner(waiterOrder(tableB, onlyInA, 1));
        assertEquals(400, refused.getResponse().getStatus(), refused.getResponse().getContentAsString());
        assertTrue(refused.getResponse().getContentAsString().toLowerCase().contains("stock"), refused.getResponse().getContentAsString());
    }

    @Test
    void anOrderAskingForMoreThanTheTablesStoreHolds_isRefused_evenWhenAllStoresTogetherHoldEnough() throws Exception {
        // 4 > B's 3 but < A + B (8)
        MvcResult refused = mockMvc.perform(qrOrder(tokenB, inBoth, 4)).andReturn();
        assertEquals(400, refused.getResponse().getStatus(), refused.getResponse().getContentAsString());
        assertEquals(200, mockMvc.perform(qrOrder(tokenA, inBoth, 4)).andReturn().getResponse().getStatus());
    }

    // ── 2. catalogs show the table's store ──────────────────────────────

    @Test
    void qrMenu_showsTheTablesStoresAvailability_notTheSum() throws Exception {
        assertEquals(0, new BigDecimal("5").compareTo(available(mockMvc.perform(get("/api/public/qr/products").param("tableToken", tokenA)).andReturn(), inBoth)));
        assertEquals(0, new BigDecimal("3").compareTo(available(mockMvc.perform(get("/api/public/qr/products").param("tableToken", tokenB)).andReturn(), inBoth)));
        assertEquals(0, BigDecimal.ZERO.compareTo(available(mockMvc.perform(get("/api/public/qr/products").param("tableToken", tokenB)).andReturn(), onlyInA)));
        // no table token (an older menu app): today's behaviour, everything together
        assertEquals(0, new BigDecimal("8").compareTo(available(mockMvc.perform(get("/api/public/qr/products")).andReturn(), inBoth)));
    }

    @Test
    void qrMenu_withAnUnknownTableToken_stillAnswersWithTodaysBehaviour() throws Exception {
        assertEquals(0, new BigDecimal("8").compareTo(available(mockMvc.perform(get("/api/public/qr/products").param("tableToken", "nope")).andReturn(), inBoth)));
    }

    @Test
    void waiterCatalog_forATable_showsThatTablesStore() throws Exception {
        assertEquals(0, new BigDecimal("3").compareTo(available(call(get("/api/products/pos-catalog").param("tableId", String.valueOf(tableB)), both), inBoth)));
        assertEquals(0, new BigDecimal("5").compareTo(available(call(get("/api/products/pos-catalog").param("tableId", String.valueOf(tableA)), both), inBoth)));
    }

    @Test
    void waiterCatalog_withNoTable_showsTheCallersOnlyStore() throws Exception {
        assertEquals(0, new BigDecimal("3").compareTo(available(call(get("/api/products/pos-catalog"), onlyB), inBoth)));
        assertEquals(0, new BigDecimal("5").compareTo(available(call(get("/api/products/pos-catalog"), onlyA), inBoth)));
    }

    @Test
    void posRegisterGrid_showsTheDevicesStore_notTheSum() throws Exception {
        assertEquals(0, new BigDecimal("3").compareTo(available(call(get("/api/products/pos-catalog"), both, deviceB), inBoth)));
        assertEquals(0, new BigDecimal("5").compareTo(available(call(get("/api/products/pos-catalog"), both, deviceA), inBoth)));
        assertEquals(0, BigDecimal.ZERO.compareTo(available(call(get("/api/products/pos-catalog"), both, deviceB), onlyInA)));
    }

    @Test
    void aCashierCannotAskTheCatalogForAnotherBranchesStock() throws Exception {
        String other = String.valueOf(storeB.getId());
        for (String m : new String[] {"ENFORCE", "AUDIT"}) {
            mode(m);
            // a register bound to A is fixed to A, whatever the cashier is a member of
            assertEquals(403, call(get("/api/products/pos-catalog").param("storeId", other), both, deviceA).getResponse().getStatus(), m);
            // a cashier of A only, on no register, cannot name B either
            assertEquals(403, call(get("/api/products/pos-catalog").param("storeId", other), onlyA).getResponse().getStatus(), m);
        }
        // their own store is still fine
        assertEquals(0, new BigDecimal("5").compareTo(
                available(call(get("/api/products/pos-catalog").param("storeId", String.valueOf(storeA.getId())), onlyA), inBoth)));
    }

    @Test
    void anOwnerMayPointTheCatalogAtAnotherStore_evenOnARegisterBoundToAnother() throws Exception {
        // the store switcher: SYSTEM_GLOBAL_ACCESS may name any existing store
        assertEquals(0, new BigDecimal("3").compareTo(available(
                call(get("/api/products/pos-catalog").param("storeId", String.valueOf(storeB.getId())), owner, deviceA, OWNER_ALL_STORES), inBoth)));
        int status = call(get("/api/products/pos-catalog").param("storeId", "999999999"), owner, null, OWNER_ALL_STORES).getResponse().getStatus();
        assertTrue(status >= 400 && status < 500, "an unknown store is refused, not shown as empty: " + status);
    }

    @Test
    void aCashierCannotReadAnotherBranchesStockThroughItsTableId() throws Exception {
        String tableOfB = String.valueOf(tableB);
        for (String m : new String[] {"ENFORCE", "AUDIT"}) {
            mode(m);
            // a cashier of store A only, on no register: the table of store B is not theirs - a 403, not B's stock
            assertEquals(403, call(get("/api/products/pos-catalog").param("tableId", tableOfB), onlyA).getResponse().getStatus(), m);
            // a member of both stores on a register bound to A is fixed to A
            assertEquals(403, call(get("/api/products/pos-catalog").param("tableId", tableOfB), both, deviceA).getResponse().getStatus(), m);
        }
        // a table of their own branch is fine and shows that store's stock
        assertEquals(0, new BigDecimal("5").compareTo(
                available(call(get("/api/products/pos-catalog").param("tableId", String.valueOf(tableA)), onlyA), inBoth)));
    }

    @Test
    void topManagementReadsAnyTablesStock_andAnUnknownTableStillFallsBackToTheCallersOwnStore() throws Exception {
        // SYSTEM_GLOBAL_ACCESS (the store switcher) may read any branch's tables, even from a register bound to another
        assertEquals(0, new BigDecimal("3").compareTo(available(
                call(get("/api/products/pos-catalog").param("tableId", String.valueOf(tableB)), owner, deviceA, OWNER_ALL_STORES), inBoth)));
        // unchanged: a table id that matches no table names no store, so the caller's own store is shown (not an error)
        assertEquals(0, new BigDecimal("5").compareTo(
                available(call(get("/api/products/pos-catalog").param("tableId", "999999999"), onlyA), inBoth)));
    }

    @Test
    void theCatalogSearchShowsTheCallersStore_notEveryStoreAddedTogether() throws Exception {
        String search = "/api/products";
        // no store sent: the caller's own (bound register, or single membership) - never 5 + 3
        assertEquals(0, new BigDecimal("3").compareTo(searchAvailable(call(get(search).param("q", "Ms6 in both"), onlyB), inBoth)));
        assertEquals(0, new BigDecimal("5").compareTo(searchAvailable(call(get(search).param("q", "Ms6 in both"), onlyA), inBoth)));
        assertEquals(0, new BigDecimal("3").compareTo(searchAvailable(call(get(search).param("q", "Ms6 in both"), both, deviceB), inBoth)));
        // a store that is sent follows the same rule as the catalog: refused for a cashier of another branch, allowed for the owner
        assertEquals(403, call(get(search).param("q", "Ms6 in both").param("storeId", String.valueOf(storeB.getId())), both, deviceA).getResponse().getStatus());
        assertEquals(0, new BigDecimal("3").compareTo(searchAvailable(
                call(get(search).param("q", "Ms6 in both").param("storeId", String.valueOf(storeB.getId())), owner, deviceA, OWNER_ALL_STORES), inBoth)));
    }

    private static final String[] INVENTORY_AND_PURCHASABLE = {"/api/products/inventory-catalog", "/api/products/purchasable-catalog"};

    @Test
    void aBranchManagerCannotAskTheInventoryOrPurchasableCatalogForAnotherBranchesStock() throws Exception {
        String other = String.valueOf(storeB.getId());
        for (String path : INVENTORY_AND_PURCHASABLE) {
            for (String m : new String[] {"ENFORCE", "AUDIT"}) {
                mode(m);
                // a register bound to A is fixed to A, whatever the manager is a member of
                assertEquals(403, call(get(path).param("storeId", other), both, deviceA, BRANCH_MANAGER).getResponse().getStatus(), path + " " + m);
                // a manager of A only, on no register, cannot name B either
                assertEquals(403, call(get(path).param("storeId", other), onlyA, null, BRANCH_MANAGER).getResponse().getStatus(), path + " " + m);
            }
            // their own store is still fine
            assertEquals(0, new BigDecimal("5").compareTo(available(
                    call(get(path).param("storeId", String.valueOf(storeA.getId())), onlyA, null, BRANCH_MANAGER), inBoth)), path);
        }
    }

    @Test
    void anOwnerMayPointTheInventoryAndPurchasableCatalogAtAnotherStore() throws Exception {
        for (String path : INVENTORY_AND_PURCHASABLE) {
            assertEquals(0, new BigDecimal("3").compareTo(available(
                    call(get(path).param("storeId", String.valueOf(storeB.getId())), owner, deviceA, OWNER_ALL_STORES), inBoth)), path);
            int status = call(get(path).param("storeId", "999999999"), owner, null, OWNER_ALL_STORES).getResponse().getStatus();
            assertTrue(status >= 400 && status < 500, path + ": an unknown store is refused, not shown as empty: " + status);
        }
    }

    @Test
    void theInventoryAndPurchasableCatalogsShowTheCallersStore_whenNoStoreIsSent() throws Exception {
        for (String path : INVENTORY_AND_PURCHASABLE) {
            // the caller's own (single membership, or the bound register's) - never 5 + 3
            assertEquals(0, new BigDecimal("3").compareTo(available(call(get(path), onlyB, null, BRANCH_MANAGER), inBoth)), path);
            assertEquals(0, new BigDecimal("5").compareTo(available(call(get(path), onlyA, null, BRANCH_MANAGER), inBoth)), path);
            assertEquals(0, new BigDecimal("3").compareTo(available(call(get(path), both, deviceB, BRANCH_MANAGER), inBoth)), path);
            assertEquals(0, BigDecimal.ZERO.compareTo(available(call(get(path), both, deviceB, BRANCH_MANAGER), onlyInA)), path);
        }
    }

    private BigDecimal searchAvailable(MvcResult r, Product p) throws Exception {
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        List<Object> v = JsonPath.read(r.getResponse().getContentAsString(), "$.content[?(@.id==" + p.getId() + ")].availableSaleQty");
        assertEquals(1, v.size(), "product " + p.getId() + " missing from the search");
        return new BigDecimal(v.get(0).toString());
    }

    // ── 3. open orders reserve stock only in their own store ────────────

    @Test
    void anOpenQrOrder_reservesStockOnlyInItsOwnStore() throws Exception {
        assertEquals(200, mockMvc.perform(qrOrder(tokenA, inBoth, 2)).andReturn().getResponse().getStatus());
        assertEquals(0, new BigDecimal("3").compareTo(available(call(get("/api/products/pos-catalog").param("storeId", String.valueOf(storeA.getId())), both), inBoth)));
        assertEquals(0, new BigDecimal("3").compareTo(available(call(get("/api/products/pos-catalog").param("storeId", String.valueOf(storeB.getId())), both), inBoth)));
    }

    @Test
    void anOpenQrOrderInStoreA_doesNotUseUpStoreBsStockWhenAnotherOrderIsPlaced() throws Exception {
        assertEquals(200, mockMvc.perform(qrOrder(tokenA, inBoth, 5)).andReturn().getResponse().getStatus());
        // store A is now fully reserved; store B still has its 3
        assertEquals(400, mockMvc.perform(qrOrder(tokenA, inBoth, 1)).andReturn().getResponse().getStatus());
        assertEquals(200, mockMvc.perform(qrOrder(tokenB, inBoth, 3)).andReturn().getResponse().getStatus());
    }

    // ── 4. kitchen tickets per store ────────────────────────────────────

    private long kitchenTicketFor(long table) throws Exception {
        long sale = saleId(asOwner(waiterOrder(table, inBoth, 1)));
        accept(sale);
        long ticket = kitchenTickets.create(sale).getId();
        em.flush();
        em.clear(); // the ticket's lines were built as an immutable list; later requests should load the ticket as a request would
        return ticket;
    }

    private List<Integer> ticketIds(MvcResult r) {
        return JsonPath.read(statusOk(r), "$[*].id");
    }

    private String statusOk(MvcResult r) {
        try {
            assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
            return r.getResponse().getContentAsString();
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    private boolean has(List<Integer> ids, long id) {
        return ids.stream().anyMatch(i -> i.longValue() == id);
    }

    @Test
    void kitchenTicketList_inEnforce_isTheCallersStore_inAudit_everythingLogged_ownerMayFilter() throws Exception {
        long a = kitchenTicketFor(tableA);
        long b = kitchenTicketFor(tableB);
        mode("ENFORCE");
        List<Integer> mine = ticketIds(call(get("/api/pos/kitchen-tickets"), onlyA));
        assertTrue(has(mine, a) && !has(mine, b));
        List<Integer> onDeviceB = ticketIds(call(get("/api/pos/kitchen-tickets"), both, deviceB));
        assertTrue(has(onDeviceB, b) && !has(onDeviceB, a));
        List<Integer> all = ticketIds(asOwner(get("/api/pos/kitchen-tickets")));
        assertTrue(has(all, a) && has(all, b));
        List<Integer> onlyB = ticketIds(asOwner(get("/api/pos/kitchen-tickets").param("storeId", String.valueOf(storeB.getId()))));
        assertTrue(has(onlyB, b) && !has(onlyB, a));
        assertEquals(403, call(get("/api/pos/kitchen-tickets").param("storeId", String.valueOf(storeB.getId())), onlyA).getResponse().getStatus());
        mode("AUDIT");
        List<Integer> audit = ticketIds(call(get("/api/pos/kitchen-tickets"), onlyA));
        assertTrue(has(audit, a) && has(audit, b));
        assertTrue(violations(onlyA.getEmail()) >= 1);
    }

    @Test
    void kitchenTicketPaging_scopesBeforeItPages() throws Exception {
        long b = kitchenTicketFor(tableB); // oldest: first row of an unscoped page
        long a1 = kitchenTicketFor(tableA);
        long a2 = kitchenTicketFor(tableA);
        mode("ENFORCE");
        List<Integer> page = ticketIds(call(get("/api/pos/kitchen-tickets").param("page", "0").param("size", "2"), onlyA));
        assertEquals(2, page.size(), "a scoped caller still gets a full page");
        assertTrue(has(page, a1) && has(page, a2) && !has(page, b));
    }

    @Test
    void aKitchenTicketCarriesItsStore() throws Exception {
        long a = kitchenTicketFor(tableA);
        MvcResult r = asOwner(get("/api/pos/kitchen-tickets/{id}", a));
        assertEquals(storeA.getId().intValue(), (Integer) JsonPath.read(statusOk(r), "$.storeId"));
        assertEquals(storeA.getName(), JsonPath.read(r.getResponse().getContentAsString(), "$.storeName"));
    }

    @Test
    void changingAnotherStoresKitchenTicket_isLoggedInAudit_andRefusedInEnforce() throws Exception {
        long b = kitchenTicketFor(tableB);
        int before = violations(onlyA.getEmail());
        mode("ENFORCE");
        assertEquals(403, call(post("/api/pos/kitchen-tickets/{id}/start-cooking", b), onlyA).getResponse().getStatus());
        mode("AUDIT");
        assertEquals(200, call(post("/api/pos/kitchen-tickets/{id}/start-cooking", b), onlyA).getResponse().getStatus());
        assertTrue(violations(onlyA.getEmail()) > before);
    }

    // ── 5. WebSocket routing ────────────────────────────────────────────

    /** A fake client; remembers every text frame it was sent. */
    private static final class Client {
        final WebSocketSession session = mock(WebSocketSession.class);
        final List<String> frames = new CopyOnWriteArrayList<>();

        Client(String id) throws Exception {
            when(session.getId()).thenReturn(id);
            when(session.isOpen()).thenReturn(true);
            org.mockito.Mockito.doAnswer((InvocationOnMock inv) -> {
                WebSocketMessage<?> m = inv.getArgument(0);
                frames.add(m instanceof TextMessage t ? t.getPayload() : String.valueOf(m.getPayload()));
                return null;
            }).when(session).sendMessage(any());
        }

        boolean closed() {
            try {
                org.mockito.Mockito.verify(session).close(any(org.springframework.web.socket.CloseStatus.class));
                return true;
            } catch (AssertionError | Exception e) {
                return false;
            }
        }

        boolean got(String type, long saleId) {
            return frames.stream().anyMatch(f -> f.contains("\"type\":\"" + type + "\"") && f.contains("\"saleId\":" + saleId + ","));
        }
    }

    private Client connect(User user, String terminal, Long sentStore, String... roles) throws Exception {
        Client c = new Client("c-" + UUID.randomUUID());
        List<String> perms = List.of("POS_SALE");
        String token = jwtUtil.generateToken(user.getEmail(), List.of(roles), perms, terminal);
        when(c.session.getUri()).thenReturn(new URI("ws://localhost/ws/qr-orders?token=" + token + (sentStore == null ? "" : "&storeId=" + sentStore)));
        wsHandler.afterConnectionEstablished(c.session);
        return c;
    }

    /** The events were queued for "after commit"; the test transaction never commits, so run them. */
    private void commit() {
        for (TransactionSynchronization s : new ArrayList<>(TransactionSynchronizationManager.getSynchronizations())) {
            s.afterCommit();
        }
    }

    @Test
    void kitchenEvents_reachOnlyTheSameStoresConnections() throws Exception {
        Client kitchenA = connect(onlyA, null, null, "CASHIER");          // single membership
        Client kitchenB = connect(both, deviceB, null, "CASHIER");        // bound device
        Client ownerB = connect(owner, null, storeB.getId(), "OWNER");    // owner who picked store B
        long saleA = saleId(asOwner(waiterOrder(tableA, inBoth, 1)));
        accept(saleA);
        kitchenTickets.create(saleA);
        commit();
        assertTrue(kitchenA.got("KITCHEN_TICKET_CREATED", saleA), kitchenA.frames.toString());
        assertFalse(kitchenB.got("KITCHEN_TICKET_CREATED", saleA));
        assertFalse(ownerB.got("KITCHEN_TICKET_CREATED", saleA));
        for (Client c : List.of(kitchenA, kitchenB, ownerB)) {
            wsHandler.afterConnectionClosed(c.session, org.springframework.web.socket.CloseStatus.NORMAL);
        }
    }

    @Test
    void posQrOrderNotifications_reachOnlyThePosOfTheTablesStore() throws Exception {
        Client posA = connect(onlyA, null, null, "CASHIER");
        Client posB = connect(both, deviceB, null, "CASHIER");
        long sale = saleId(mockMvc.perform(qrOrder(tokenB, inBoth, 1)).andReturn());
        commit();
        assertTrue(posB.got("NEW_QR_ORDER", sale), posB.frames.toString());
        assertTrue(posB.got("NEW_ORDER", sale));
        assertFalse(posA.got("NEW_QR_ORDER", sale));
        assertFalse(posA.got("NEW_ORDER", sale));
        for (Client c : List.of(posA, posB)) {
            wsHandler.afterConnectionClosed(c.session, org.springframework.web.socket.CloseStatus.NORMAL);
        }
    }

    @Test
    void aConnectionWhoseStoreIsUnknown_getsEverythingInAudit_andNothingInEnforce() throws Exception {
        Client unknown = connect(both, null, null, "CASHIER"); // two stores, no device, no store sent
        mode("AUDIT");
        long s1 = saleId(mockMvc.perform(qrOrder(tokenA, inBoth, 1)).andReturn());
        commit();
        assertTrue(unknown.got("NEW_ORDER", s1), "AUDIT keeps sending everything");
        unknown.frames.clear();
        mode("ENFORCE");
        long s2 = saleId(mockMvc.perform(qrOrder(tokenB, inBoth, 1)).andReturn());
        commit();
        assertFalse(unknown.got("NEW_ORDER", s2), "ENFORCE sends nothing to a connection with no store");
        wsHandler.afterConnectionClosed(unknown.session, org.springframework.web.socket.CloseStatus.NORMAL);
    }

    @Test
    void anEventWithNoStore_inAMultiStoreShop_goesToEveryoneInAudit_andNobodyInEnforce() throws Exception {
        long noStoreTable = id(asOwner(json(post("/api/tables"), "{ \"tableNumber\": \"S6-NS\", \"capacity\": 2 }")));
        jdbc.update("update tables set store_id = null where id = ?", noStoreTable);
        String token = qrToken(noStoreTable);
        Client posA = connect(onlyA, null, null, "CASHIER");
        mode("AUDIT");
        long s1 = saleId(mockMvc.perform(qrOrder(token, inBoth, 1)).andReturn());
        commit();
        assertTrue(posA.got("NEW_ORDER", s1));
        posA.frames.clear();
        mode("ENFORCE");
        long s2 = saleId(mockMvc.perform(qrOrder(token, inBoth, 1)).andReturn());
        commit();
        assertFalse(posA.got("NEW_ORDER", s2));
        wsHandler.afterConnectionClosed(posA.session, org.springframework.web.socket.CloseStatus.NORMAL);
    }

    @Test
    void theReplayOfPendingOrders_isScopedToTheCallersStore() throws Exception {
        long sa = saleId(mockMvc.perform(qrOrder(tokenA, inBoth, 1)).andReturn());
        long sb = saleId(mockMvc.perform(qrOrder(tokenB, inBoth, 1)).andReturn());
        mode("ENFORCE");
        List<Integer> ids = JsonPath.read(statusOk(call(get("/api/pos/sales/pending-review-notifications"), onlyA)), "$[*].saleId");
        assertTrue(has(ids, sa) && !has(ids, sb), ids.toString());
        List<Integer> everything = JsonPath.read(statusOk(asOwner(get("/api/pos/sales/pending-review-notifications"))), "$[*].saleId");
        assertTrue(has(everything, sa) && has(everything, sb));
    }

    // ── 6. step 5 gaps: dining-session payment ──────────────────────────

    private Shift openShift(User who, Store store, String terminal) {
        Register register = terminal == null ? null : devices.findByTerminalId(terminal).orElseThrow().getRegister();
        Shift s = new Shift();
        s.setOpenedBy(who);
        s.setStore(store);
        s.setRegister(register);
        s.setStatus("OPEN");
        s.setOpeningCash(BigDecimal.ZERO);
        return shifts.saveAndFlush(s);
    }

    /** A table-B bill of one 50.00 item, accepted and ready to pay. */
    private long billOnTableB() throws Exception {
        long sale = saleId(asOwner(waiterOrder(tableB, inBoth, 1)));
        accept(sale);
        MvcResult r = asOwner(get("/api/pos/dining-sessions/active").param("tableId", String.valueOf(tableB)));
        return ((Number) JsonPath.read(statusOk(r), "$.id")).longValue();
    }

    private MockHttpServletRequestBuilder pay(long session) {
        return json(post("/api/pos/dining-sessions/{id}/pay", session), "{ \"payments\": [ { \"method\": \"CASH\", \"amount\": 50 } ] }");
    }

    @Test
    void payingATableOfAnotherStore_isLoggedInAudit_andRefusedInEnforce() throws Exception {
        long session = billOnTableB();
        openShift(onlyA, storeA, deviceA);
        mode("ENFORCE");
        MvcResult refused = call(pay(session), onlyA, deviceA);
        assertEquals(403, refused.getResponse().getStatus(), refused.getResponse().getContentAsString());
        mode("AUDIT");
        int before = violations(onlyA.getEmail());
        MvcResult ok = call(pay(session), onlyA, deviceA);
        assertEquals(200, ok.getResponse().getStatus(), ok.getResponse().getContentAsString());
        assertTrue(violations(onlyA.getEmail()) > before);
    }

    @Test
    void theMoneyGoesToAShiftOfTheTablesStore_inEnforce_aShiftOfAnotherStoreIsRefused() throws Exception {
        long session = billOnTableB();
        // may use both stores, but the only shift they have open belongs to store A
        openShift(both, storeA, null);
        mode("ENFORCE");
        MvcResult refused = call(pay(session), both);
        assertEquals(403, refused.getResponse().getStatus(), refused.getResponse().getContentAsString());
        mode("AUDIT");
        int before = violations(both.getEmail());
        assertEquals(200, call(pay(session), both).getResponse().getStatus());
        assertTrue(violations(both.getEmail()) > before, "AUDIT logs the shift of another store");
    }

    @Test
    void payingWithAShiftOfTheTablesStore_isAllowedInEnforce() throws Exception {
        long session = billOnTableB();
        openShift(both, storeB, null);
        mode("ENFORCE");
        MvcResult ok = call(pay(session), both);
        assertEquals(200, ok.getResponse().getStatus(), ok.getResponse().getContentAsString());
        assertEquals(storeB.getId(), jdbc.queryForObject(
                "select sh.store_id from payments p join sales s on s.id = p.sale_id join shifts sh on sh.id = p.shift_id where s.dining_session_id = ? limit 1",
                Long.class, session));
    }

    @Test
    void creditingATableOfAnotherStore_isLoggedInAudit_andRefusedInEnforce() throws Exception {
        long session = billOnTableB();
        openShift(onlyA, storeA, deviceA);
        mode("ENFORCE");
        com.kaknnea.pos.domain.Customer customer = new com.kaknnea.pos.domain.Customer();
        customer.setCustomerCode("S6-" + UUID.randomUUID().toString().substring(0, 8));
        customer.setNameEn("Ms6 customer");
        customer.setNameKm("Ms6 customer");
        customer.setCreditLimit(new BigDecimal("1000"));
        customer = ctx.getBean(com.kaknnea.pos.repository.CustomerRepository.class).saveAndFlush(customer);
        String body = "{ \"customerId\": " + customer.getId() + " }";
        mode("ENFORCE");
        MvcResult refused = call(json(post("/api/pos/dining-sessions/{id}/credit", session), body), onlyA, deviceA);
        assertEquals(403, refused.getResponse().getStatus(), refused.getResponse().getContentAsString());
        mode("AUDIT");
        int before = violations(onlyA.getEmail());
        MvcResult logged = call(json(post("/api/pos/dining-sessions/{id}/credit", session), body), onlyA, deviceA);
        assertTrue(violations(onlyA.getEmail()) > before, logged.getResponse().getContentAsString());
    }

    @Test
    void payingSeveralTablesTogether_checksEveryTablesStore() throws Exception {
        long sessionB = billOnTableB();
        openShift(onlyA, storeA, deviceA);
        mode("ENFORCE");
        MvcResult refused = call(json(post("/api/pos/dining-sessions/pay-combined"),
                "{ \"sessionIds\": [ %d ], \"payments\": [ { \"method\": \"CASH\", \"amount\": 50 } ] }".formatted(sessionB)), onlyA, deviceA);
        assertEquals(403, refused.getResponse().getStatus(), refused.getResponse().getContentAsString());
    }

    // ── 7. step 5 gap: paged table search ───────────────────────────────

    @Test
    void thePagedTableSearch_scopesBeforeItPages_soCountsAreRight() throws Exception {
        for (int i = 0; i < 24; i++) {
            tableIn(storeA, "P%02d".formatted(i));
        }
        for (int i = 0; i < 6; i++) {
            tableIn(storeB, "Q%02d".formatted(i));
        }
        mode("ENFORCE");
        // store A now has 25 tables (24 + S6-1), store B has 7
        MvcResult page0 = call(get("/api/tables").param("page", "0").param("size", "10"), onlyA);
        String body = statusOk(page0);
        assertEquals(25, ((Number) JsonPath.read(body, "$.totalElements")).intValue());
        assertEquals(3, ((Number) JsonPath.read(body, "$.totalPages")).intValue());
        assertEquals(10, ((List<?>) JsonPath.read(body, "$.content")).size());
        String last = statusOk(call(get("/api/tables").param("page", "2").param("size", "10"), onlyA));
        assertEquals(5, ((List<?>) JsonPath.read(last, "$.content")).size());
        String ownerB = statusOk(asOwner(get("/api/tables").param("storeId", String.valueOf(storeB.getId())).param("page", "0").param("size", "5")));
        assertEquals(7, ((Number) JsonPath.read(ownerB, "$.totalElements")).intValue());
        assertEquals(2, ((Number) JsonPath.read(ownerB, "$.totalPages")).intValue());
        assertEquals(403, call(get("/api/tables").param("storeId", String.valueOf(storeB.getId())), onlyA).getResponse().getStatus());
    }

    @Test
    void thePagedTableSearch_inAudit_countsEverything_andLogsTheExcess() throws Exception {
        for (int i = 0; i < 4; i++) {
            tableIn(storeB, "R%02d".formatted(i));
        }
        mode("AUDIT");
        int before = violations(onlyA.getEmail());
        String body = statusOk(call(get("/api/tables").param("page", "0").param("size", "500"), onlyA));
        List<String> numbers = JsonPath.read(body, "$.content[*].tableNumber");
        assertTrue(numbers.contains("R00") && numbers.contains("S6-1"));
        assertTrue(violations(onlyA.getEmail()) > before);
    }

    @Test
    void thePagedTableSearch_keepsItsFilters() throws Exception {
        long t = tableIn(storeA, "FIND-ME");
        mode("ENFORCE");
        String body = statusOk(call(get("/api/tables").param("search", "find-me").param("page", "0").param("size", "10"), onlyA));
        List<Integer> found = JsonPath.read(body, "$.content[*].id");
        assertEquals(List.of((int) t), found);
        assertEquals(1, ((Number) JsonPath.read(body, "$.totalElements")).intValue());
    }
}
