package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import com.kaknnea.pos.testsupport.LegacyAuditMode;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import java.util.List;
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
 * Multi-store step 4: every held ticket belongs to a store (device -> register -> store first); list, get, update, resume,
 * delete / void and the predefined slots are scoped by the caller's stores with the AUDIT / ENFORCE setting; an owner sees both
 * stores and can filter; a ticket with no store is for owners and managers only.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@LegacyAuditMode
@TestPropertySource(locations = "classpath:application-test.properties")
class MultiStoreStep4HeldTicketsIntegrationTest {

    private static final String[] CASHIER = {"ROLE_CASHIER", "PERM_POS_SALE"};
    private static final String[] MANAGER = {"ROLE_MANAGER", "PERM_POS_SALE", "PERM_REPORTS_VIEW"};
    private static final String[] OWNER = {"ROLE_OWNER", "PERM_POS_SALE", "PERM_REPORTS_VIEW", "PERM_HELD_TICKET_RELEASE"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private PlatformTransactionManager transactionManager;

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
        storeA = fx.store("Ms4 A");
        storeB = fx.store("Ms4 B");
        onlyA = fx.member("onlyA", storeA);
        both = fx.member("both", storeA, storeB);
        cashierNone = fx.user("cashierNone");
        manager = fx.user("manager");
        owner = fx.user("owner");
        product = fx.product("Ms4 item", "2");
        // a held ticket that carries a store is stock-checked against that store (Step 6), so the item is in stock in both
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

    private String cart() {
        return "[ { \"qty\": 1, \"unitPrice\": 2.50, \"product\": { \"id\": %d, \"price\": 2.50 } } ]".formatted(product.getId());
    }

    private MockHttpServletRequestBuilder hold(Long storeId) {
        return post("/api/pos/open-tickets").contentType(MediaType.APPLICATION_JSON).content(
                "{ \"status\": \"open\", %s\"cart\": %s }".formatted(storeId == null ? "" : "\"storeId\": " + storeId + ", ", cart()));
    }

    private long id(MvcResult r) throws Exception {
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.id")).longValue();
    }

    private long ticket(User by, String device, Long sentStore) throws Exception {
        return id(call(hold(sentStore), by, device));
    }

    private Long storeOf(long saleId) {
        return jdbc.queryForObject("select store_id from sales where id = ?", Long.class, saleId);
    }

    private int violations(String who) {
        String sql = "select count(*) from permission_violations where `rule` = 'STORE_SCOPE_VIOLATION' and user_email = ?";
        TransactionTemplate tx = new TransactionTemplate(transactionManager);
        tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        return tx.execute(s -> jdbc.queryForObject(sql, Integer.class, who));
    }

    private List<Integer> listed(MockHttpServletRequestBuilder b, User who, String terminal, String... authorities) throws Exception {
        MvcResult r = call(b, who, terminal, authorities);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return JsonPath.read(r.getResponse().getContentAsString(), "$[*].id");
    }

    private boolean has(List<Integer> ids, long id) {
        return ids.stream().anyMatch(i -> i.longValue() == id);
    }

    // ── a ticket records its store ──────────────────────────────────────

    @Test
    void aTicketHeldOnAStoreBDevice_belongsToStoreB_evenForAMemberOfBoth() throws Exception {
        long a = ticket(both, deviceA, null);
        long b = ticket(both, deviceB, null);
        assertEquals(storeA.getId(), storeOf(a));
        assertEquals(storeB.getId(), storeOf(b));
        MvcResult r = call(get("/api/pos/open-tickets/{id}", b), both, deviceB);
        assertEquals(storeB.getId().longValue(), ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.storeId")).longValue());
    }

    @Test
    void aTicketHeldByAUserWithOneStore_belongsToThatStore() throws Exception {
        assertEquals(storeA.getId(), storeOf(ticket(onlyA, null, null)));
    }

    @Test
    void aMemberOfSeveralStoresWithNoDevice_canStillHold_butMustNameTheStoreToHaveOne() throws Exception {
        long unassigned = ticket(both, null, null);
        assertNull(storeOf(unassigned), "nothing is guessed: the ticket is held without a store");
        long named = ticket(both, null, storeB.getId());
        assertEquals(storeB.getId(), storeOf(named));
    }

    @Test
    void holdingForAnotherStore_isLoggedInAudit_andRefusedInEnforce() throws Exception {
        mode("AUDIT");
        long t = ticket(onlyA, null, storeB.getId());
        assertEquals(storeB.getId(), storeOf(t));
        assertEquals(1, violations(onlyA.getEmail()));
        mode("ENFORCE");
        assertEquals(403, call(hold(storeB.getId()), onlyA).getResponse().getStatus());
    }

    // ── list ────────────────────────────────────────────────────────────

    @Test
    void theList_inEnforce_isTheCallersStore_inAudit_everythingWithTheExcessLogged() throws Exception {
        long a = ticket(both, deviceA, null);
        long b = ticket(both, deviceB, null);
        mode("ENFORCE");
        List<Integer> mine = listed(get("/api/pos/open-tickets"), onlyA, null);
        assertTrue(has(mine, a) && !has(mine, b));
        List<Integer> onDeviceB = listed(get("/api/pos/open-tickets"), both, deviceB);
        assertTrue(has(onDeviceB, b) && !has(onDeviceB, a), "a store-B device lists only store B, though the user is a member of both");
        mode("AUDIT");
        List<Integer> all = listed(get("/api/pos/open-tickets"), onlyA, null);
        assertTrue(has(all, a) && has(all, b));
        assertTrue(violations(onlyA.getEmail()) >= 1);
    }

    @Test
    void anOwner_seesBothStores_andMayFilterByStore() throws Exception {
        long a = ticket(both, deviceA, null);
        long b = ticket(both, deviceB, null);
        mode("ENFORCE");
        List<Integer> all = listed(get("/api/pos/open-tickets"), owner, null, OWNER);
        assertTrue(has(all, a) && has(all, b));
        List<Integer> onlyB = listed(get("/api/pos/open-tickets").param("storeId", String.valueOf(storeB.getId())), owner, null, OWNER);
        assertTrue(has(onlyB, b) && !has(onlyB, a));
        assertEquals(0, violations(owner.getEmail()));
        assertEquals(403, call(get("/api/pos/open-tickets").param("storeId", String.valueOf(storeB.getId())), onlyA).getResponse().getStatus());
    }

    // ── get / update / resume / void / delete ───────────────────────────

    private MockHttpServletRequestBuilder resume(long id) {
        return patch("/api/pos/open-tickets/{id}", id).contentType(MediaType.APPLICATION_JSON)
                .content("{ \"status\": \"in_progress\", \"cart\": " + cart() + " }");
    }

    private MockHttpServletRequestBuilder update(long id) {
        return patch("/api/pos/open-tickets/{id}", id).contentType(MediaType.APPLICATION_JSON)
                .content("{ \"status\": \"open\", \"displayName\": \"hijack\", \"cart\": " + cart() + " }");
    }

    @Test
    void aStoreADevice_cannotSeeResumeUpdateOrVoidAStoreBTicket_inEnforce() throws Exception {
        long b = ticket(both, deviceB, null);
        mode("ENFORCE");
        // (a request builder is built per call: reusing one would add a second terminal header)
        assertEquals(403, call(get("/api/pos/open-tickets/{id}", b), both, deviceA).getResponse().getStatus());
        assertEquals(403, call(resume(b), both, deviceA).getResponse().getStatus());
        assertEquals(403, call(update(b), both, deviceA).getResponse().getStatus());
        assertEquals(403, call(post("/api/pos/open-tickets/{id}/void", b), both, deviceA).getResponse().getStatus());
        assertEquals(403, call(delete("/api/pos/open-tickets/{id}", b), both, deviceA).getResponse().getStatus());
        assertEquals("HOLD", jdbc.queryForObject("select status from sales where id = ?", String.class, b), "nothing was changed");
        assertTrue(!"hijack".equals(jdbc.queryForObject("select display_name from sales where id = ?", String.class, b)));
        // its own store's device may
        assertEquals(200, call(get("/api/pos/open-tickets/{id}", b), both, deviceB).getResponse().getStatus());
        MvcResult resumed = call(resume(b), both, deviceB);
        assertEquals(200, resumed.getResponse().getStatus(), resumed.getResponse().getContentAsString());
    }

    @Test
    void theSameCalls_inAudit_areAllowedAndLogged() throws Exception {
        long b = ticket(both, deviceB, null);
        mode("AUDIT");
        assertEquals(200, call(get("/api/pos/open-tickets/{id}", b), both, deviceA).getResponse().getStatus());
        assertTrue(violations(both.getEmail()) >= 1);
        int before = violations(both.getEmail());
        assertEquals(200, call(post("/api/pos/open-tickets/{id}/void", b), both, deviceA).getResponse().getStatus());
        assertTrue(violations(both.getEmail()) > before);
    }

    @Test
    void anOwnerMayWorkOnAnyStoresTicket() throws Exception {
        long b = ticket(both, deviceB, null);
        mode("ENFORCE");
        assertEquals(200, call(get("/api/pos/open-tickets/{id}", b), owner, null, OWNER).getResponse().getStatus());
        assertEquals(0, violations(owner.getEmail()));
    }

    // ── a ticket with no store ──────────────────────────────────────────

    @Test
    void aTicketWithNoStore_isForOwnersAndManagersOnly_inEnforce() throws Exception {
        long orphan = ticket(both, null, null);
        assertNull(storeOf(orphan));
        mode("ENFORCE");
        assertTrue(!has(listed(get("/api/pos/open-tickets"), onlyA, null), orphan));
        assertEquals(403, call(get("/api/pos/open-tickets/{id}", orphan), cashierNone).getResponse().getStatus());
        assertEquals(403, call(post("/api/pos/open-tickets/{id}/void", orphan), onlyA).getResponse().getStatus());
        assertTrue(has(listed(get("/api/pos/open-tickets"), manager, null, MANAGER), orphan));
        assertEquals(200, call(get("/api/pos/open-tickets/{id}", orphan), manager, null, MANAGER).getResponse().getStatus());
        assertTrue(has(listed(get("/api/pos/open-tickets"), owner, null, OWNER), orphan));
        mode("AUDIT");
        assertEquals(200, call(get("/api/pos/open-tickets/{id}", orphan), cashierNone).getResponse().getStatus());
    }

    @Test
    void updatingAnUnassignedTicketOnADevice_assignsItsStore() throws Exception {
        long orphan = ticket(both, null, null);
        MockHttpServletRequestBuilder update = patch("/api/pos/open-tickets/{id}", orphan).contentType(MediaType.APPLICATION_JSON)
                .content("{ \"status\": \"open\", \"cart\": " + cart() + " }");
        assertEquals(200, call(update, both, deviceB).getResponse().getStatus());
        assertEquals(storeB.getId(), storeOf(orphan));
    }

    // ── predefined slots ────────────────────────────────────────────────

    private MockHttpServletRequestBuilder slot(long storeId, String name) {
        return post("/api/pos/predefined-tickets").contentType(MediaType.APPLICATION_JSON)
                .content("{ \"storeId\": %d, \"name\": \"%s\", \"sortOrder\": 1 }".formatted(storeId, name));
    }

    @Test
    void predefinedSlotsArePerStore() throws Exception {
        mode("ENFORCE");
        assertEquals(200, call(slot(storeA.getId(), "A1"), onlyA).getResponse().getStatus());
        assertEquals(403, call(slot(storeB.getId(), "B-hijack"), onlyA).getResponse().getStatus());
        MvcResult b = call(slot(storeB.getId(), "B1"), owner, null, OWNER);
        assertEquals(200, b.getResponse().getStatus(), b.getResponse().getContentAsString());
        assertEquals(storeB.getId().longValue(), ((Number) JsonPath.read(b.getResponse().getContentAsString(), "$.storeId")).longValue());
        List<String> mine = JsonPath.read(call(get("/api/pos/predefined-tickets"), onlyA).getResponse().getContentAsString(), "$[*].name");
        assertTrue(mine.contains("A1") && !mine.contains("B1"));
        List<String> forB = JsonPath.read(call(get("/api/pos/predefined-tickets").param("storeId", String.valueOf(storeB.getId())), owner, null, OWNER)
                .getResponse().getContentAsString(), "$[*].name");
        assertTrue(forB.contains("B1") && !forB.contains("A1"));
        long slotB = ((Number) JsonPath.read(b.getResponse().getContentAsString(), "$.id")).longValue();
        assertEquals(403, call(delete("/api/pos/predefined-tickets/{id}", slotB), onlyA).getResponse().getStatus());
        assertEquals(403, call(get("/api/pos/predefined-tickets/occupancy").param("storeId", String.valueOf(storeB.getId())), onlyA).getResponse().getStatus());
    }
}
