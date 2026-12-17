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
 * Multi-store step 6, in a ONE-STORE database (the shared test database holds exactly one committed store, "Main Store", and these tests
 * add none): a shop that never configured a second branch behaves exactly as before - nobody has a membership or a device, and in
 * AUDIT and in ENFORCE mode stock, catalogs, kitchen tickets, the live feed, the table search and table-bill payment work for everyone.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class MultiStoreStep6SingleStoreIntegrationTest {

    private static final String[] CASHIER = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_DINING_SESSION_VIEW", "PERM_DINING_SESSION_MANAGE"};
    private static final String[] OWNER = {"ROLE_OWNER", "PERM_POS_SALE", "PERM_REPORTS_VIEW", "PERM_TABLE_MANAGE", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE",
            "PERM_DINING_SESSION_VIEW", "PERM_DINING_SESSION_MANAGE", "PERM_RESERVATION_VIEW"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private jakarta.persistence.EntityManager em;
    @Autowired private PlatformTransactionManager transactionManager;
    @Autowired private JwtUtil jwtUtil;
    @Autowired private QrOrderBroadcastWebSocketHandler wsHandler;
    @Autowired private KitchenTicketService kitchenTickets;
    @Autowired private ShiftRepository shifts;

    private Phase1Fixtures fx;
    private Store main;
    private User cashier;
    private User owner;
    private Product product;
    private long table;
    private String token;

    @BeforeEach
    void setUp() throws Exception {
        fx = new Phase1Fixtures(ctx);
        List<Store> all = ctx.getBean(com.kaknnea.pos.repository.StoreRepository.class).findAll();
        assertEquals(1, all.size(), "this class needs a database with exactly one store (leftover stores from another test?)");
        main = all.get(0);
        cashier = fx.user("s6one-cashier"); // no membership, no device
        owner = fx.user("s6one-owner");
        product = fx.product("Ms6 one-store item", "2");
        fx.stock(product, main, "5");
        table = id(as(owner, OWNER, json(post("/api/tables"), "{ \"tableNumber\": \"ONE-1\", \"capacity\": 4 }")));
        token = JsonPath.read(as(owner, OWNER, post("/api/tables/{id}/qr-token", table)).getResponse().getContentAsString(), "$.qrToken");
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

    private MvcResult as(User who, String[] authorities, MockHttpServletRequestBuilder b) throws Exception {
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, authorities))).andReturn();
    }

    private MockHttpServletRequestBuilder json(MockHttpServletRequestBuilder b, String body) {
        return b.contentType(MediaType.APPLICATION_JSON).content(body);
    }

    private long id(MvcResult r) throws Exception {
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.id")).longValue();
    }

    private void mode(String value) {
        jdbc.update("update system_settings set setting_value = ? where setting_key = 'security.enforcement_mode'", value);
    }

    private MockHttpServletRequestBuilder qrOrder(int qty) {
        return json(post("/api/public/qr/orders"), "{ \"tableToken\": \"%s\", \"roundId\": \"%s\", \"items\": [ { \"productId\": %d, \"quantity\": %d } ] }"
                .formatted(token, UUID.randomUUID(), product.getId(), qty));
    }

    private BigDecimal available(MvcResult r) throws Exception {
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        List<Object> v = JsonPath.read(r.getResponse().getContentAsString(), "$[?(@.id==" + product.getId() + ")].availableSaleQty");
        return new BigDecimal(v.get(0).toString());
    }

    private long saleId(MvcResult r) throws Exception {
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.saleId")).longValue();
    }

    @Test
    void theTestDatabaseReallyHasOneStore() {
        assertEquals(1, jdbc.queryForObject("select count(*) from stores", Integer.class));
    }

    @Test
    void orderStockAndCatalogs_areTheSameAsBefore_inAuditAndEnforce() throws Exception {
        for (String m : List.of("AUDIT", "ENFORCE")) {
            mode(m);
            // catalogs: with and without a table token / table id, for a user with no membership and no device
            assertEquals(0, new BigDecimal("5").compareTo(available(mockMvc.perform(get("/api/public/qr/products")).andReturn())), m);
            assertEquals(0, new BigDecimal("5").compareTo(available(mockMvc.perform(get("/api/public/qr/products").param("tableToken", token)).andReturn())), m);
            assertEquals(0, new BigDecimal("5").compareTo(available(as(cashier, CASHIER, get("/api/products/pos-catalog")))), m);
            assertEquals(0, new BigDecimal("5").compareTo(available(as(cashier, CASHIER, get("/api/products/pos-catalog").param("tableId", String.valueOf(table))))), m);
        }
        mode("ENFORCE");
        assertEquals(400, mockMvc.perform(qrOrder(6)).andReturn().getResponse().getStatus(), "more than the shop holds is still refused");
        long sale = saleId(mockMvc.perform(qrOrder(3)).andReturn());
        // the open order reserves its stock, for every caller
        assertEquals(0, new BigDecimal("2").compareTo(available(mockMvc.perform(get("/api/public/qr/products").param("tableToken", token)).andReturn())));
        assertEquals(0, new BigDecimal("2").compareTo(available(as(cashier, CASHIER, get("/api/products/pos-catalog")))));
        assertEquals(400, mockMvc.perform(qrOrder(3)).andReturn().getResponse().getStatus());
        assertEquals(200, mockMvc.perform(qrOrder(2)).andReturn().getResponse().getStatus());
        assertTrue(sale > 0);
    }

    @Test
    void aTableWithNoStoreInAOneStoreShop_isStillOrderable() throws Exception {
        em.flush();
        jdbc.update("update tables set store_id = null where id = ?", table);
        em.clear();
        mode("ENFORCE");
        MvcResult first = mockMvc.perform(qrOrder(5)).andReturn();
        assertEquals(200, first.getResponse().getStatus(), first.getResponse().getContentAsString());
        assertEquals(400, mockMvc.perform(qrOrder(1)).andReturn().getResponse().getStatus());
    }

    @Test
    void kitchenTickets_andTheLiveFeed_areUnfiltered_inAuditAndEnforce() throws Exception {
        // an unidentified-by-device, membership-less kitchen user: the only store identifies the connection
        WebSocketSession session = mock(WebSocketSession.class);
        List<String> frames = new CopyOnWriteArrayList<>();
        when(session.getId()).thenReturn("one-store");
        when(session.isOpen()).thenReturn(true);
        org.mockito.Mockito.doAnswer(inv -> {
            frames.add(((TextMessage) inv.getArgument(0)).getPayload());
            return null;
        }).when(session).sendMessage(any());
        String jwt = jwtUtil.generateToken(cashier.getEmail(), List.of("CASHIER"), List.of("POS_SALE"), null);
        when(session.getUri()).thenReturn(new URI("ws://localhost/ws/qr-orders?token=" + jwt));
        wsHandler.afterConnectionEstablished(session);
        for (String m : List.of("AUDIT", "ENFORCE")) {
            mode(m);
            frames.clear();
            long sale = saleId(as(owner, OWNER, json(post("/api/pos/waiter-orders"),
                    "{ \"tableId\": %d, \"roundId\": \"%s\", \"items\": [ { \"productId\": %d, \"quantity\": 1 } ] }".formatted(table, UUID.randomUUID(), product.getId()))));
            em.flush();
            jdbc.update("update sales set acceptance_status = 'ACCEPTED' where id = ?", sale);
            em.clear();
            kitchenTickets.create(sale);
            em.flush();
            em.clear();
            for (TransactionSynchronization s : new ArrayList<>(TransactionSynchronizationManager.getSynchronizations())) {
                s.afterCommit();
            }
            String needle = "\"saleId\":" + sale + ",";
            assertTrue(frames.stream().anyMatch(f -> f.contains("NEW_ORDER") && f.contains(needle)), m + " " + frames);
            assertTrue(frames.stream().anyMatch(f -> f.contains("KITCHEN_TICKET_CREATED") && f.contains(needle)), m);
            // a ticket whose table has no store (a one-store shop never assigned it) is still seen by everyone
            MvcResult list = as(cashier, CASHIER, get("/api/pos/kitchen-tickets"));
            List<Integer> ids = JsonPath.read(list.getResponse().getContentAsString(), "$[*].saleId");
            assertTrue(ids.stream().anyMatch(i -> i.longValue() == sale), m);
        }
        wsHandler.afterConnectionClosed(session, org.springframework.web.socket.CloseStatus.NORMAL);
    }

    @Test
    void theTableSearch_countsEveryTable_inAuditAndEnforce() throws Exception {
        for (int i = 0; i < 12; i++) {
            id(as(owner, OWNER, json(post("/api/tables"), "{ \"tableNumber\": \"T%02d\", \"capacity\": 2 }".formatted(i))));
        }
        long expected = jdbc.queryForObject("select count(*) from tables", Long.class);
        for (String m : List.of("AUDIT", "ENFORCE")) {
            mode(m);
            String body = as(cashier, CASHIER, get("/api/tables").param("page", "0").param("size", "5")).getResponse().getContentAsString();
            assertEquals(expected, ((Number) JsonPath.read(body, "$.totalElements")).longValue(), m);
            assertEquals((int) Math.ceil(expected / 5.0), ((Number) JsonPath.read(body, "$.totalPages")).intValue(), m);
            assertEquals(5, ((List<?>) JsonPath.read(body, "$.content")).size(), m);
        }
    }

    @Test
    void payingATableBill_worksForACashierWithNoMembership_inAuditAndEnforce() throws Exception {
        for (String m : List.of("AUDIT", "ENFORCE")) {
            mode(m);
            long sale = saleId(as(owner, OWNER, json(post("/api/pos/waiter-orders"),
                    "{ \"tableId\": %d, \"roundId\": \"%s\", \"items\": [ { \"productId\": %d, \"quantity\": 1 } ] }".formatted(table, UUID.randomUUID(), product.getId()))));
            em.flush();
            jdbc.update("update sales set acceptance_status = 'ACCEPTED' where id = ?", sale);
            em.clear();
            Shift shift = new Shift();
            shift.setOpenedBy(cashier);
            shift.setStore(main);
            shift.setStatus("OPEN");
            shift.setOpeningCash(BigDecimal.ZERO);
            shifts.saveAndFlush(shift);
            long session = ((Number) JsonPath.read(as(owner, OWNER, get("/api/pos/dining-sessions/active").param("tableId", String.valueOf(table)))
                    .getResponse().getContentAsString(), "$.id")).longValue();
            MvcResult paid = as(cashier, CASHIER, json(post("/api/pos/dining-sessions/{id}/pay", session),
                    "{ \"payments\": [ { \"method\": \"CASH\", \"amount\": 50 } ] }"));
            assertEquals(200, paid.getResponse().getStatus(), m + " " + paid.getResponse().getContentAsString());
            shift.setStatus("CLOSED");
            shifts.saveAndFlush(shift);
        }
    }
}
