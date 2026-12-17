package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UserRepository;
import jakarta.persistence.EntityManager;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * P2C-3C: user-to-store membership. Through the real endpoints and a real database:
 * <ul>
 *   <li>an UNBOUND caller (Mobile) may use a store only with an explicit, ACTIVE membership for exactly that store -
 *       roles (OWNER / ADMIN / MANAGER) grant nothing, revocation and user deactivation apply to the next request;</li>
 *   <li>a caller on a device BOUND to a register keeps the P2C-3A rule: only that register's store, and membership
 *       can never widen it;</li>
 *   <li>a missing store is a 400; an unknown store and a store the caller may not use are indistinguishable;</li>
 *   <li>GET /api/users/me/stores lists only the caller's active memberships; the administration endpoints are
 *       ADMIN / OWNER only and are idempotent.</li>
 * </ul>
 * Endpoints outside {@code InventoryController} / {@code InventorySnapshotController} are NOT covered by this phase.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class UserStoreMembershipIntegrationTest {

    private static final String[] INVENTORY = {"ROLE_CASHIER", "PERM_INVENTORY_MANAGE", "PERM_COST_VIEW"};

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager em;
    @Autowired private UserRepository userRepository;
    @Autowired private StoreRepository storeRepository;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private StockItemRepository stockItemRepository;
    @Autowired private DeviceRepository deviceRepository;
    @Autowired private RegisterRepository registerRepository;

    private StoreTerminals terminals;
    private Store storeA;
    private Store storeB;
    private Product product;
    private String terminalA;
    private User member;
    private User admin;

    @BeforeEach
    void setUp() {
        terminals = new StoreTerminals(deviceRepository, registerRepository, storeRepository);
        storeA = newStore("Member A");
        storeB = newStore("Member B");
        Category c = new Category();
        c.setNameEn("Member");
        c.setNameKm("Member");
        c.setActive(true);
        c = categoryRepository.save(c);
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("MEM-" + sfx);
        p.setBarcode("MEMBC-" + sfx);
        p.setNameEn("Item " + sfx);
        p.setNameKm("Item");
        p.setPrice(new BigDecimal("50"));
        p.setCost(new BigDecimal("20"));
        p.setTaxEnabled(false);
        p.setTaxRate(0);
        p.setActive(true);
        p.setSellable(true);
        p.setTrackInventory(true);
        p.setCategory(c);
        product = productRepository.saveAndFlush(p);
        stockRow(storeA, "10");
        stockRow(storeB, "20");
        terminalA = terminals.forStore(storeA.getId());
        member = newUser("member", true);
        admin = newUser("admin", true);
    }

    // ── fixtures ────────────────────────────────────────────────────────

    private Store newStore(String name) {
        Store s = new Store();
        s.setName(name + " " + UUID.randomUUID().toString().substring(0, 6));
        s.setAddress("Street " + UUID.randomUUID().toString().substring(0, 4));
        return storeRepository.saveAndFlush(s);
    }

    private User newUser(String prefix, boolean active) {
        User u = new User();
        u.setEmail(prefix + "-" + UUID.randomUUID().toString().substring(0, 8) + "@kaknnea.test");
        u.setPasswordHash("x");
        u.setFullName(prefix);
        u.setActive(active);
        return userRepository.saveAndFlush(u);
    }

    private void stockRow(Store s, String qty) {
        StockItem item = new StockItem();
        item.setProduct(product);
        item.setStore(s);
        item.setQuantity(new BigDecimal(qty));
        item.setLowStockThreshold(BigDecimal.ZERO);
        stockItemRepository.saveAndFlush(item);
    }

    private double stock(Store s) {
        em.flush();
        em.clear();
        return ((Number) em.createNativeQuery("select quantity from stock_items where product_id = ?1 and store_id = ?2")
                .setParameter(1, product.getId()).setParameter(2, s.getId()).getSingleResult()).doubleValue();
    }

    private int memberships(User u, Store s) {
        em.flush();
        return ((Number) em.createNativeQuery("select count(*) from user_stores where user_id = ?1 and store_id = ?2")
                .setParameter(1, u.getId()).setParameter(2, s.getId()).getSingleResult()).intValue();
    }

    private static RequestPostProcessor as(User u, String... authorities) {
        return user(u.getEmail()).authorities(Arrays.stream(com.kaknnea.pos.testsupport.TestAuthorities.expand(authorities)).map(SimpleGrantedAuthority::new).toList());
    }

    private RequestPostProcessor asAdmin() {
        return as(admin, "ROLE_OWNER");
    }

    /** Grants through the real administration endpoint, so the tests also exercise it. */
    private void grant(User u, Store s) throws Exception {
        assertEquals(200, mockMvc.perform(put("/api/users/{u}/stores/{s}", u.getId(), s.getId()).with(asAdmin()))
                .andReturn().getResponse().getStatus());
    }

    private void revoke(User u, Store s) throws Exception {
        assertEquals(200, mockMvc.perform(delete("/api/users/{u}/stores/{s}", u.getId(), s.getId()).with(asAdmin()))
                .andReturn().getResponse().getStatus());
    }

    private int status(MockHttpServletRequestBuilder b, RequestPostProcessor who, String terminal) throws Exception {
        if (terminal != null) {
            b = b.header(StoreTerminals.HEADER, terminal);
        }
        return mockMvc.perform(b.with(who)).andReturn().getResponse().getStatus();
    }

    private static MockHttpServletRequestBuilder json(MockHttpServletRequestBuilder b, String body) {
        return b.contentType(MediaType.APPLICATION_JSON).content(body);
    }

    private record Call(String name, MockHttpServletRequestBuilder builder) {}

    private List<Call> reads(Long storeId, LocalDate date) {
        String s = storeId == null ? null : storeId.toString();
        return List.of(
                new Call("GET stocks", storeId == null ? get("/api/inventory/stocks") : get("/api/inventory/stocks").param("storeId", s)),
                new Call("GET valuation", storeId == null ? get("/api/inventory/valuation") : get("/api/inventory/valuation").param("storeId", s)),
                new Call("GET movements", storeId == null ? get("/api/inventory/movements") : get("/api/inventory/movements").param("storeId", s)),
                new Call("GET counts", storeId == null ? get("/api/inventory/counts").param("date", date.toString())
                        : get("/api/inventory/counts").param("date", date.toString()).param("storeId", s)));
    }

    private List<Call> writes(Store store, LocalDate date) {
        long id = store.getId();
        return List.of(
                new Call("POST snapshot", post("/api/inventory/snapshots").param("date", date.toString()).param("storeId", "" + id)),
                new Call("POST count entry", json(post("/api/inventory/counts/entry"),
                        "{ \"snapshotDate\": \"%s\", \"storeId\": %d, \"snapshotId\": 1, \"countedQuantity\": 4 }".formatted(date, id))),
                new Call("POST count post", json(post("/api/inventory/counts/post"),
                        "{ \"snapshotDate\": \"%s\", \"storeId\": %d }".formatted(date, id))),
                new Call("POST stocks/in", json(post("/api/inventory/stocks/in"),
                        "{ \"productId\": %d, \"storeId\": %d, \"quantity\": 5 }".formatted(product.getId(), id))),
                new Call("POST stock-in alias", json(post("/api/inventory/stock-in"),
                        "{ \"productId\": %d, \"storeId\": %d, \"quantity\": 5 }".formatted(product.getId(), id))),
                new Call("POST stocks/adjust", json(post("/api/inventory/stocks/adjust"),
                        "{ \"productId\": %d, \"storeId\": %d, \"quantity\": 1 }".formatted(product.getId(), id))),
                new Call("POST adjust alias", json(post("/api/inventory/adjust"),
                        "{ \"productId\": %d, \"storeId\": %d, \"quantity\": 1 }".formatted(product.getId(), id))));
    }

    private void assertAllDenied(RequestPostProcessor who, String terminal, Store target, LocalDate date, String why) throws Exception {
        List<Call> all = new ArrayList<>(reads(target.getId(), date));
        all.addAll(writes(target, date));
        for (Call c : all) {
            assertEquals(403, status(c.builder(), who, terminal), c.name() + " " + why);
        }
    }

    // ── a member may use exactly the store they were granted ────────────

    @Test
    void aMemberReadsAndWritesTheirOwnStore() throws Exception {
        grant(member, storeA);
        RequestPostProcessor me = as(member, INVENTORY);
        LocalDate date = LocalDate.of(2051, 1, 1);
        for (Call c : reads(storeA.getId(), date)) {
            assertEquals(200, status(c.builder(), me, null), c.name());
        }
        assertEquals(200, status(post("/api/inventory/snapshots").param("date", date.toString()).param("storeId", "" + storeA.getId()), me, null));
        assertEquals(200, status(json(post("/api/inventory/stocks/in"),
                "{ \"productId\": %d, \"storeId\": %d, \"quantity\": 5 }".formatted(product.getId(), storeA.getId())), me, null));
        assertEquals(15, stock(storeA), 0.001);
        assertEquals(20, stock(storeB), 0.001, "the other store is untouched");
    }

    @Test
    void aMemberOfStoreAIsRefusedStoreB_andNothingChanges() throws Exception {
        grant(member, storeA);
        assertAllDenied(as(member, INVENTORY), null, storeB, LocalDate.of(2051, 1, 2), "naming a store the user was not granted");
        assertEquals(20, stock(storeB), 0.001);
        assertEquals(10, stock(storeA), 0.001);
    }

    @Test
    void membershipOfSeveralStoresAuthorizesEachOfThem() throws Exception {
        grant(member, storeA);
        grant(member, storeB);
        RequestPostProcessor me = as(member, INVENTORY);
        assertEquals(200, status(get("/api/inventory/stocks").param("storeId", "" + storeA.getId()), me, null));
        assertEquals(200, status(get("/api/inventory/stocks").param("storeId", "" + storeB.getId()), me, null));
    }

    // ── roles are not membership ────────────────────────────────────────

    /**
     * No role brings a membership. Top Management (the seeded OWNER and SYSTEM_ADMIN hold SYSTEM_GLOBAL_ACCESS) READS and WRITES any store
     * without one - counts, stock-in, adjustments - while a manager without membership gets nothing at all.
     */
    @Test
    void ownerAdminAndManagerGetNoAutomaticStoreAccess() throws Exception {
        int before = totalMemberships();
        LocalDate date = LocalDate.of(2051, 1, 3);
        for (String role : new String[] {"ROLE_OWNER", "ROLE_SYSTEM_ADMIN"}) {
            User u = newUser(role.toLowerCase(), true);
            // the role plus the same endpoint rights a member uses below: what is tested is the store, never the permission
            String[] rights = java.util.stream.Stream.concat(java.util.stream.Stream.of(role), Arrays.stream(INVENTORY)).toArray(String[]::new);
            RequestPostProcessor who = as(u, rights);
            for (Call c : reads(storeA.getId(), date)) {
                assertEquals(200, status(c.builder(), who, null), c.name() + " " + role + ": top management reads any store");
            }
            double stockBefore = stock(storeA);
            LocalDate own = date.plusDays(role.length()); // one count day per caller: a day's snapshot is taken once
            assertEquals(200, status(post("/api/inventory/snapshots").param("date", own.toString()).param("storeId", "" + storeA.getId()), who, null),
                    "POST snapshot " + role);
            for (String path : List.of("/api/inventory/stocks/in", "/api/inventory/stock-in")) {
                assertEquals(200, status(json(post(path), "{ \"productId\": %d, \"storeId\": %d, \"quantity\": 5 }".formatted(product.getId(), storeA.getId())), who, null),
                        "POST " + path + " " + role + ": top management writes any store");
            }
            for (String path : List.of("/api/inventory/stocks/adjust", "/api/inventory/adjust")) {
                assertEquals(200, status(json(post(path), "{ \"productId\": %d, \"storeId\": %d, \"quantity\": 1 }".formatted(product.getId(), storeA.getId())), who, null),
                        "POST " + path + " " + role);
            }
            assertEquals(stockBefore + 12, stock(storeA), 0.001, role + ": 5 + 5 in, 1 + 1 adjusted, all into the named store");
        }
        assertEquals(20, stock(storeB), 0.001, "the store that was not named is untouched");
        User manager = newUser("role_manager", true);
        double beforeManager = stock(storeA);
        assertAllDenied(as(manager, "ROLE_MANAGER", "PERM_INVENTORY_MANAGE"), null, storeA, date, "ROLE_MANAGER without membership");
        assertEquals(beforeManager, stock(storeA), 0.001, "the manager's refused writes changed nothing");
        assertEquals(before, totalMemberships(), "creating users and calling endpoints granted nothing");
    }

    private int totalMemberships() {
        em.flush();
        return ((Number) em.createNativeQuery("select count(*) from user_stores").getSingleResult()).intValue();
    }

    @Test
    void aUserNobodyGrantedAnythingHasNoStore() throws Exception {
        assertAllDenied(as(newUser("nobody", true), INVENTORY), null, storeA, LocalDate.of(2051, 1, 4), "with no membership");
    }

    // ── revocation and deactivation apply to the very next request ──────

    @Test
    void revocationBlocksTheNextRequest_andRegrantingRestoresIt() throws Exception {
        grant(member, storeA);
        RequestPostProcessor me = as(member, INVENTORY);
        MockHttpServletRequestBuilder read = get("/api/inventory/stocks").param("storeId", "" + storeA.getId());
        assertEquals(200, status(read, me, null));

        revoke(member, storeA);
        assertEquals(403, status(get("/api/inventory/stocks").param("storeId", "" + storeA.getId()), me, null));
        assertEquals(403, status(json(post("/api/inventory/stocks/in"),
                "{ \"productId\": %d, \"storeId\": %d, \"quantity\": 5 }".formatted(product.getId(), storeA.getId())), me, null));
        assertEquals(10, stock(storeA), 0.001);

        grant(member, storeA);
        assertEquals(200, status(get("/api/inventory/stocks").param("storeId", "" + storeA.getId()), me, null));
        assertEquals(1, memberships(member, storeA), "reactivated the same row");
    }

    @Test
    void aDeactivatedUserIsRejectedEvenWithAMembership() throws Exception {
        grant(member, storeA);
        RequestPostProcessor me = as(member, INVENTORY);
        assertEquals(200, status(get("/api/inventory/stocks").param("storeId", "" + storeA.getId()), me, null));
        member.setActive(false);
        userRepository.saveAndFlush(member);
        assertEquals(403, status(get("/api/inventory/stocks").param("storeId", "" + storeA.getId()), me, null));
        assertEquals(403, status(get("/api/users/me/stores"), as(member), null));
    }

    @Test
    void anAuthenticatedNameThatIsNoUserHasNoStore() throws Exception {
        RequestPostProcessor ghost = user("ghost-" + UUID.randomUUID() + "@kaknnea.test")
                .authorities(new SimpleGrantedAuthority("PERM_INVENTORY_MANAGE"));
        assertEquals(403, status(get("/api/inventory/stocks").param("storeId", "" + storeA.getId()), ghost, null));
        assertEquals(403, status(get("/api/users/me/stores"), ghost, null));
    }

    // ── POS bound devices keep the P2C-3A rule; membership never widens it ──

    @Test
    void aBoundDeviceStillUsesItsOwnStoreWithoutAnyMembership() throws Exception {
        RequestPostProcessor cashier = as(newUser("cashier", true), INVENTORY);
        assertEquals(200, status(get("/api/inventory/stocks").param("storeId", "" + storeA.getId()), cashier, terminalA));
        assertEquals(200, status(json(post("/api/inventory/stocks/in"),
                "{ \"productId\": %d, \"storeId\": %d, \"quantity\": 5 }".formatted(product.getId(), storeA.getId())), cashier, terminalA));
        assertEquals(15, stock(storeA), 0.001);
    }

    @Test
    void membershipCannotWidenABoundDevice() throws Exception {
        grant(member, storeA);
        grant(member, storeB);
        RequestPostProcessor me = as(member, INVENTORY);
        // The same user, member of BOTH stores, is limited to the register's store when the request is device-bound.
        assertEquals(200, status(get("/api/inventory/stocks").param("storeId", "" + storeA.getId()), me, terminalA));
        assertAllDenied(me, terminalA, storeB, LocalDate.of(2051, 1, 5), "from a store-A device despite membership of B");
        assertEquals(20, stock(storeB), 0.001);
        // ... and unbound they can use B.
        assertEquals(200, status(get("/api/inventory/stocks").param("storeId", "" + storeB.getId()), me, null));
    }

    @Test
    void aBoundDeviceWhoseRegisterIsInactiveDoesNotFallBackToMembership() throws Exception {
        grant(member, storeA);
        String dead = terminals.boundToInactiveRegister(storeA.getId());
        assertEquals(403, status(get("/api/inventory/stocks").param("storeId", "" + storeA.getId()), as(member, INVENTORY), dead));
    }

    @Test
    void aRegisterHeaderOrAnUnboundDeviceProvesNothing() throws Exception {
        RequestPostProcessor nobody = as(newUser("nobody", true), INVENTORY);
        long registerOfA = registerRepository.findAll().stream()
                .filter(r -> r.getStore().getId().equals(storeA.getId())).findFirst().orElseThrow().getId();
        assertEquals(403, status(get("/api/inventory/stocks").param("storeId", "" + storeA.getId())
                .header("X-Register-Id", registerOfA), nobody, null));
        assertEquals(403, status(get("/api/inventory/stocks").param("storeId", "" + storeA.getId()), nobody, terminals.unbound()));
        // a real member on such a device is refused too: since Phase E a device that belongs to no store never falls back to the
        // user's membership (403 DEVICE_UNASSIGNED); the same member with no device at all keeps their store
        grant(member, storeA);
        assertEquals(403, status(get("/api/inventory/stocks").param("storeId", "" + storeA.getId()), as(member, INVENTORY), terminals.unbound()));
        assertEquals(200, status(get("/api/inventory/stocks").param("storeId", "" + storeA.getId()), as(member, INVENTORY), null));
    }

    // ── missing / unknown stores ────────────────────────────────────────

    @Test
    void aMissingStoreIsA400_whenTheUserHasNoStoreOrSeveral_neverStoreOne() throws Exception {
        // no membership at all, then two: the single-store fallback does not apply to either
        RequestPostProcessor me = as(member, INVENTORY);
        for (int round = 0; round < 2; round++) {
            if (round == 1) {
                grant(member, storeA);
                grant(member, storeB);
            }
            missingStoreIsRefused(me);
        }
        assertEquals(10, stock(storeA), 0.001);
    }

    private void missingStoreIsRefused(RequestPostProcessor me) throws Exception {
        for (Call c : reads(null, LocalDate.of(2051, 1, 6))) {
            assertEquals(400, status(c.builder(), me, null), c.name() + " without a store");
        }
        assertEquals(400, status(post("/api/inventory/snapshots").param("date", "2051-01-06"), me, null));
        assertEquals(400, status(json(post("/api/inventory/counts/post"), "{ \"snapshotDate\": \"2051-01-06\" }"), me, null));
        assertEquals(400, status(json(post("/api/inventory/stocks/in"),
                "{ \"productId\": %d, \"quantity\": 5 }".formatted(product.getId())), me, null));
    }

    @Test
    void anUnknownStoreAndAStoreYouMayNotUseLookTheSame() throws Exception {
        grant(member, storeA);
        RequestPostProcessor me = as(member, INVENTORY);
        MvcResult forbidden = mockMvc.perform(get("/api/inventory/stocks").param("storeId", "" + storeB.getId()).with(me)).andReturn();
        MvcResult unknown = mockMvc.perform(get("/api/inventory/stocks").param("storeId", "999999999").with(me)).andReturn();
        assertEquals(403, forbidden.getResponse().getStatus());
        assertEquals(403, unknown.getResponse().getStatus());
        assertEquals(forbidden.getResponse().getContentAsString(), unknown.getResponse().getContentAsString(),
                "no difference in the body that would reveal which store ids exist");
    }

    // ── GET /api/users/me/stores ────────────────────────────────────────

    @Test
    void myStoresListsOnlyActiveMemberships_withAStableShape() throws Exception {
        grant(member, storeA);
        grant(member, storeB);
        revoke(member, storeB);
        String body = mockMvc.perform(get("/api/users/me/stores").with(as(member)))
                .andReturn().getResponse().getContentAsString();
        List<Object> ids = JsonPath.read(body, "$[*].id");
        assertEquals(1, ids.size(), body);
        assertEquals(storeA.getId().intValue(), ((Number) ids.get(0)).intValue());
        assertEquals(storeA.getName(), JsonPath.read(body, "$[0].name"));
        assertEquals(storeA.getAddress(), JsonPath.read(body, "$[0].address"));
        java.util.Map<String, Object> first = JsonPath.read(body, "$[0]");
        assertEquals(java.util.Set.of("id", "name", "address"), first.keySet(), "nothing else about the store is exposed");
    }

    @Test
    void myStoresIsEmptyWhenNothingWasGranted_andIsNotAllStores_exceptForAnOwner() throws Exception {
        MvcResult r = mockMvc.perform(get("/api/users/me/stores").with(as(newUser("nobody", true)))).andReturn();
        assertEquals(200, r.getResponse().getStatus());
        assertEquals("[]", r.getResponse().getContentAsString());
        // an OWNER lists every store (multi-store step 3: an owner's app offers a store picker); nobody else gets "all stores"
        MvcResult owner = mockMvc.perform(get("/api/users/me/stores").with(as(newUser("owner", true), "ROLE_OWNER"))).andReturn();
        List<Object> ownerIds = JsonPath.read(owner.getResponse().getContentAsString(), "$[*].id");
        assertTrue(ownerIds.contains(storeA.getId().intValue()) && ownerIds.contains(storeB.getId().intValue()), owner.getResponse().getContentAsString());
    }

    @Test
    void myStoresRequiresAuthentication() throws Exception {
        int s = mockMvc.perform(get("/api/users/me/stores")).andReturn().getResponse().getStatus();
        assertTrue(s == 401 || s == 403, "status " + s);
    }

    @Test
    void myStoresIsResolvedFromTheCallerNotFromTheRequest() throws Exception {
        grant(member, storeA);
        User other = newUser("other", true);
        grant(other, storeB);
        // a userId/storeId in the request is ignored: the answer is the authenticated caller's own list
        String body = mockMvc.perform(get("/api/users/me/stores").param("userId", "" + other.getId())
                .param("storeId", "" + storeB.getId()).with(as(member))).andReturn().getResponse().getContentAsString();
        List<Object> ids = JsonPath.read(body, "$[*].id");
        assertEquals(List.of(storeA.getId().intValue()), ids.stream().map(o -> ((Number) o).intValue()).toList());
    }

    // ── administration ──────────────────────────────────────────────────

    @Test
    void theAdministrationEndpointsAreAdminOrOwnerOnly() throws Exception {
        grant(member, storeA);
        for (RequestPostProcessor who : List.of(
                as(member, INVENTORY),
                as(newUser("manager", true), "ROLE_MANAGER", "PERM_INVENTORY_MANAGE", "PERM_SHIFT_MANAGE"),
                as(newUser("cashier", true), "ROLE_CASHIER", "PERM_POS_SALE"))) {
            assertEquals(403, mockMvc.perform(get("/api/users/{u}/stores", member.getId()).with(who)).andReturn().getResponse().getStatus());
            assertEquals(403, mockMvc.perform(put("/api/users/{u}/stores/{s}", member.getId(), storeB.getId()).with(who)).andReturn().getResponse().getStatus());
            assertEquals(403, mockMvc.perform(delete("/api/users/{u}/stores/{s}", member.getId(), storeA.getId()).with(who)).andReturn().getResponse().getStatus());
        }
        assertEquals(0, memberships(member, storeB), "a refused grant created nothing");
        assertEquals(1, memberships(member, storeA));
        assertEquals(200, status(get("/api/inventory/stocks").param("storeId", "" + storeA.getId()), as(member, INVENTORY), null),
                "a refused revoke changed nothing");
        // the same calls succeed for OWNER and ADMIN
        assertEquals(200, mockMvc.perform(put("/api/users/{u}/stores/{s}", member.getId(), storeB.getId())
                .with(as(newUser("owner", true), "ROLE_OWNER"))).andReturn().getResponse().getStatus());
        assertEquals(200, mockMvc.perform(get("/api/users/{u}/stores", member.getId()).with(asAdmin())).andReturn().getResponse().getStatus());
    }

    @Test
    void grantingIsIdempotent_andRecordsWhoGrantedIt() throws Exception {
        grant(member, storeA);
        grant(member, storeA);
        grant(member, storeA);
        assertEquals(1, memberships(member, storeA));
        String body = mockMvc.perform(get("/api/users/{u}/stores", member.getId()).with(asAdmin()))
                .andReturn().getResponse().getContentAsString();
        assertEquals(1, ((List<?>) JsonPath.read(body, "$[*]")).size());
        assertEquals(true, JsonPath.read(body, "$[0].active"));
        assertEquals(admin.getId().intValue(), ((Number) JsonPath.read(body, "$[0].grantedBy")).intValue());
    }

    @Test
    void revokingIsRepeatable_keepsTheRow_andRevokingAnUngrantedStoreIsANoOp() throws Exception {
        grant(member, storeA);
        revoke(member, storeA);
        revoke(member, storeA);
        assertEquals(1, memberships(member, storeA), "revocation deactivates, it does not delete");
        String body = mockMvc.perform(get("/api/users/{u}/stores", member.getId()).with(asAdmin()))
                .andReturn().getResponse().getContentAsString();
        assertEquals(false, JsonPath.read(body, "$[0].active"));
        revoke(member, storeB); // never granted
        assertEquals(0, memberships(member, storeB));
    }

    @Test
    void grantingAnUnknownUserOrStoreIsRefusedAndCreatesNothing() throws Exception {
        int noStore = mockMvc.perform(put("/api/users/{u}/stores/{s}", member.getId(), 999999999L).with(asAdmin())).andReturn().getResponse().getStatus();
        int noUser = mockMvc.perform(put("/api/users/{u}/stores/{s}", 999999999L, storeA.getId()).with(asAdmin())).andReturn().getResponse().getStatus();
        assertEquals(400, noStore);
        assertEquals(400, noUser);
        assertEquals(0, ((Number) em.createNativeQuery("select count(*) from user_stores where user_id = ?1").setParameter(1, member.getId())
                .getSingleResult()).intValue());
    }

    @Test
    void theMigrationGrantsNothing() {
        em.flush();
        Number rows = (Number) em.createNativeQuery(
                "select count(*) from user_stores us join users u on u.id = us.user_id where u.email like '%@kaknnea.local'").getSingleResult();
        assertEquals(0, rows.intValue(), "no seeded user was given a store");
    }
}
