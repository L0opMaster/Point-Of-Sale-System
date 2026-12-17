package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.security.JwtUtil;
import com.kaknnea.pos.service.RealtimeStoreResolver;
import java.math.BigDecimal;
import java.util.List;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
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
 * A waiter phone or a kitchen screen holds no register, so it used to belong to no store: its calls and its live feed fell back to the
 * signed-in user's memberships. Once top management has put it in a store (PUT /api/devices/{id}/store) that store is its physical
 * context - exactly like the store of a register - for the REST calls (the catalog here) and for the live feed.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class SatelliteStoreContextIntegrationTest {

    private static final String[] WAITER = {"ROLE_WAITER", "PERM_POS_SALE"};
    private static final String[] OWNER = {"ROLE_OWNER", "PERM_SYSTEM_GLOBAL_ACCESS", "PERM_POS_SALE", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private PlatformTransactionManager transactionManager;
    @Autowired private DeviceRepository devices;
    @Autowired private JwtUtil jwtUtil;
    @Autowired private RealtimeStoreResolver realtime;

    private Store storeA;
    private Store storeB;
    private User waiterOfBoth;
    private User owner;
    private Product inBoth;
    private String phoneInA;
    private String phoneWithNoStore;

    @BeforeEach
    void setUp() {
        Phase1Fixtures fx = new Phase1Fixtures(ctx);
        StoreTerminals terminals = new StoreTerminals(devices, ctx.getBean(com.kaknnea.pos.repository.RegisterRepository.class),
                ctx.getBean(com.kaknnea.pos.repository.StoreRepository.class));
        storeA = fx.store("Sat A");
        storeB = fx.store("Sat B");
        waiterOfBoth = fx.member("satWaiter", storeA, storeB);
        owner = fx.user("satOwner");
        inBoth = fx.product("Sat in both", "2");
        fx.stock(inBoth, storeA, "5");
        fx.stock(inBoth, storeB, "3");
        phoneInA = terminals.assignedTo(storeA.getId());
        phoneWithNoStore = terminals.unbound();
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

    private MvcResult call(MockHttpServletRequestBuilder b, User who, String terminal, String... authorities) throws Exception {
        if (terminal != null) {
            b = b.header(StoreTerminals.HEADER, terminal);
        }
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, authorities))).andReturn();
    }

    private BigDecimal availableInCatalog(MvcResult r) throws Exception {
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        List<Object> v = JsonPath.read(r.getResponse().getContentAsString(), "$[?(@.id==" + inBoth.getId() + ")].availableSaleQty");
        assertEquals(1, v.size());
        return new BigDecimal(v.get(0).toString());
    }

    private RealtimeStoreResolver.Connection feedOf(User who, String terminal, Long sentStoreId) {
        String token = jwtUtil.generateToken(who.getEmail(), List.of("ROLE_WAITER"), List.of("PERM_POS_SALE"), terminal);
        return realtime.identify(jwtUtil.parse(token), sentStoreId);
    }

    // ── REST calls ──────────────────────────────────────────────────────

    @Test
    void aPhoneAssignedAStoreSeesThatStoresStock_notTheSumOfTheWaitersStores() throws Exception {
        // on a phone no manager has placed: refused (Phase E device gate) - it used to fall back to the waiter's memberships (A + B = 8)
        assertEquals(403, call(get("/api/products/pos-catalog"), waiterOfBoth, phoneWithNoStore, WAITER).getResponse().getStatus());
        // on the phone top management put in A: A's stock
        assertEquals(0, new BigDecimal("5").compareTo(availableInCatalog(call(get("/api/products/pos-catalog"), waiterOfBoth, phoneInA, WAITER))));
    }

    @Test
    void aPhoneAssignedAStoreCannotReadAnotherStore_whateverTheWaiterIsAMemberOf() throws Exception {
        String other = String.valueOf(storeB.getId());
        assertEquals(403, call(get("/api/products/pos-catalog").param("storeId", other), waiterOfBoth, phoneInA, WAITER).getResponse().getStatus());
        // its own store, named explicitly, is fine
        assertEquals(0, new BigDecimal("5").compareTo(availableInCatalog(
                call(get("/api/products/pos-catalog").param("storeId", String.valueOf(storeA.getId())), waiterOfBoth, phoneInA, WAITER))));
        // the same waiter on a phone with no store gets nothing at all any more (Phase E device gate), not "both stores"
        assertEquals(403, call(get("/api/products/pos-catalog").param("storeId", other), waiterOfBoth, phoneWithNoStore, WAITER).getResponse().getStatus());
    }

    @Test
    void topManagementIsNotLockedByThePhone() throws Exception {
        // SYSTEM_GLOBAL_ACCESS reads any store, as on a register (the store switcher)
        assertEquals(0, new BigDecimal("3").compareTo(availableInCatalog(
                call(get("/api/products/pos-catalog").param("storeId", String.valueOf(storeB.getId())), owner, phoneInA, OWNER))));
    }

    // ── live feed ───────────────────────────────────────────────────────

    @Test
    void theLiveFeedOfAnAssignedPhoneIsItsStore() {
        RealtimeStoreResolver.Connection c = feedOf(waiterOfBoth, phoneInA, null);
        assertEquals(storeA.getId(), c.storeId());
        assertEquals("device", c.how());
        assertFalse(c.allStores());
    }

    @Test
    void anAssignedPhoneIsRefusedAnotherStoresFeed_butItsOwnCanBeNamed() {
        RealtimeStoreResolver.Connection other = feedOf(waiterOfBoth, phoneInA, storeB.getId());
        assertNull(other.storeId(), "a store the device is not in is refused in ENFORCE mode: the connection has no store");
        assertEquals("sent store refused", other.how());

        RealtimeStoreResolver.Connection own = feedOf(waiterOfBoth, phoneInA, storeA.getId());
        assertEquals(storeA.getId(), own.storeId());
    }

    @Test
    void aPhoneWithNoStoreKeepsTheOldFeed_theWaitersMemberships() {
        // a member of two stores, on a screen fixed to none: not locked to either (all of them, or "several stores" - never one)
        RealtimeStoreResolver.Connection c = feedOf(waiterOfBoth, phoneWithNoStore, null);
        assertNull(c.storeId());
        assertFalse("device".equals(c.how()));
    }
}
