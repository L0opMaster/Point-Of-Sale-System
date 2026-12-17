package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.ProductionRecipe;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.ProductionDtos;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.service.ProductionService;
import java.math.BigDecimal;
import java.util.List;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.http.MediaType;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.annotation.Transactional;

/**
 * Phase 1: production orders are store-scoped. A store comes from the request (create, availability) or from the
 * order itself (start, complete, cancel) and is authorized for the caller - membership, or the register of a bound POS
 * device, never both widened into each other - before any stock moves. There is no default store.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class ProductionStoreAuthorizationIntegrationTest {

    private static final String[] INVENTORY = {"ROLE_CASHIER", "PERM_INVENTORY_MANAGE"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private ProductionService productionService;
    @Autowired private StoreRepository storeRepository;
    @Autowired private DeviceRepository deviceRepository;
    @Autowired private RegisterRepository registerRepository;

    private Phase1Fixtures fx;
    private Store storeA;
    private Store storeB;
    private Product component;
    private Product output;
    private ProductionRecipe recipe;
    private User memberA;
    private User memberAB;
    private User nobody;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        storeA = fx.store("Prod A");
        storeB = fx.store("Prod B");
        component = fx.product("Flour", "2");
        output = fx.product("Bread", "0");
        fx.stock(component, storeA, "20");
        fx.stock(component, storeB, "20");
        // 5 of the component make 10 of the output
        recipe = fx.recipe(output, "10", component, "5");
        memberA = fx.member("memberA", storeA);
        memberAB = fx.member("memberAB", storeA, storeB);
        nobody = fx.user("nobody");
    }

    // ── helpers ─────────────────────────────────────────────────────────

    private static MockHttpServletRequestBuilder json(MockHttpServletRequestBuilder b, String body) {
        return b.contentType(MediaType.APPLICATION_JSON).content(body);
    }

    private MvcResult call(MockHttpServletRequestBuilder b, User who, String terminal) throws Exception {
        if (terminal != null) {
            b = b.header(StoreTerminals.HEADER, terminal);
        }
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, INVENTORY))).andReturn();
    }

    private int status(MockHttpServletRequestBuilder b, User who) throws Exception {
        return call(b, who, null).getResponse().getStatus();
    }

    private String orderBody(Long storeId, int planned) {
        return "{\"recipeId\":%d,%s\"plannedQuantity\":%d}".formatted(recipe.getId(),
                storeId == null ? "" : "\"storeId\":%d,".formatted(storeId), planned);
    }

    /** A DRAFT order made the legitimate way, as a member of {@code store}. */
    private long draftOrderIn(Store store, User member) {
        Phase1Fixtures.signInAs(member, INVENTORY);
        try {
            ProductionDtos.ProductionOrderRequest r = new ProductionDtos.ProductionOrderRequest();
            r.setRecipeId(recipe.getId());
            r.setStoreId(store.getId());
            r.setPlannedQuantity(new BigDecimal("10"));
            return productionService.createOrder(r).getId();
        } finally {
            SecurityContextHolder.clearContext();
        }
    }

    private String statusOf(long orderId) {
        return fx.productionStatus(orderId);
    }

    private int orders() {
        return fx.count("select count(*) from production_orders where store_id in (?, ?)", storeA.getId(), storeB.getId());
    }

    // ── an authorized member can run the whole lifecycle, with today's stock arithmetic ──

    @Test
    void aMemberRunsTheWholeLifecycleInTheirStore() throws Exception {
        MvcResult availability = call(json(post("/api/production/orders/check-availability"),
                "{\"recipeId\":%d,\"storeId\":%d,\"producedQuantity\":10}".formatted(recipe.getId(), storeA.getId())), memberA, null);
        assertEquals(200, availability.getResponse().getStatus());
        assertEquals(true, JsonPath.read(availability.getResponse().getContentAsString(), "$.available"));

        MvcResult created = call(json(post("/api/production/orders"), orderBody(storeA.getId(), 10)), memberA, null);
        assertEquals(200, created.getResponse().getStatus(), created.getResponse().getContentAsString());
        long id = ((Number) JsonPath.read(created.getResponse().getContentAsString(), "$.id")).longValue();
        assertEquals("DRAFT", JsonPath.read(created.getResponse().getContentAsString(), "$.status"));
        assertEquals(0, new BigDecimal("20").compareTo(fx.qty(component, storeA)), "creating an order moves no stock");

        assertEquals(200, call(post("/api/production/orders/{id}/start", id), memberA, null).getResponse().getStatus());
        assertEquals(0, new BigDecimal("15").compareTo(fx.qty(component, storeA)), "5 of the component were consumed");
        assertEquals(1, fx.movements(storeA, "PRODUCTION_OUT"));

        assertEquals(200, call(json(post("/api/production/orders/{id}/complete", id),
                "{\"producedQuantity\":10,\"wasteQuantity\":2}"), memberA, null).getResponse().getStatus());
        assertEquals(0, new BigDecimal("8").compareTo(fx.qty(output, storeA)), "produced 10 minus waste 2");
        assertEquals(1, fx.movements(storeA, "PRODUCTION_IN"));
        assertEquals(1, fx.movements(storeA, "WASTE"));
        assertEquals("COMPLETED", statusOf(id));

        long second = draftOrderIn(storeA, memberA);
        call(post("/api/production/orders/{id}/start", second), memberA, null);
        assertEquals(200, call(json(post("/api/production/orders/{id}/cancel", second), "{\"reason\":\"changed mind\"}"),
                memberA, null).getResponse().getStatus());
        assertEquals(0, new BigDecimal("15").compareTo(fx.qty(component, storeA)), "a cancelled IN_PROGRESS order restocks");
        assertEquals("CANCELLED", statusOf(second));
        assertEquals(0, new BigDecimal("20").compareTo(fx.qty(component, storeB)), "the other store never moved");
    }

    // ── a non-member is refused everywhere and nothing changes ──────────

    @Test
    void aNonMemberIsRefusedOnEveryOperationAndNothingChanges() throws Exception {
        long inB = draftOrderIn(storeB, memberAB);
        int ordersBefore = orders();
        int movementsBefore = fx.movements(storeB);

        assertEquals(403, status(json(post("/api/production/orders"), orderBody(storeB.getId(), 10)), memberA));
        assertEquals(403, status(json(post("/api/production/orders/check-availability"),
                "{\"recipeId\":%d,\"storeId\":%d,\"producedQuantity\":10}".formatted(recipe.getId(), storeB.getId())), memberA));
        assertEquals(403, status(post("/api/production/orders/{id}/start", inB), memberA));
        assertEquals(403, status(json(post("/api/production/orders/{id}/complete", inB),
                "{\"producedQuantity\":1,\"wasteQuantity\":0}"), memberA));
        assertEquals(403, status(json(post("/api/production/orders/{id}/cancel", inB), "{}"), memberA));
        assertEquals(403, status(get("/api/production/orders").param("storeId", "" + storeB.getId()), memberA));
        assertEquals(403, status(json(post("/api/production/orders"), orderBody(storeA.getId(), 10)), nobody));

        assertEquals(ordersBefore, orders(), "no order was created");
        assertEquals("DRAFT", statusOf(inB), "the other store's order is untouched");
        assertEquals(0, new BigDecimal("20").compareTo(fx.qty(component, storeB)), "no stock moved");
        assertEquals(movementsBefore, fx.movements(storeB), "no movement was written");
        assertNull(fx.qty(output, storeB));
    }

    @Test
    void membershipOfOneStoreDoesNotGrantAnother() throws Exception {
        long inA = draftOrderIn(storeA, memberA);
        long inB = draftOrderIn(storeB, memberAB);
        assertEquals(200, status(post("/api/production/orders/{id}/start", inA), memberA));
        assertEquals(403, status(post("/api/production/orders/{id}/start", inB), memberA));
        assertEquals(0, new BigDecimal("20").compareTo(fx.qty(component, storeB)));
    }

    // ── missing store: 400, never store 1 / the first store ─────────────

    @Test
    void aMissingStoreIsA400_andNeverFallsBackToStoreOneOrTheFirstStore() throws Exception {
        // The old behaviour defaulted to store 1. A caller with NO membership (or with several) must never be given a
        // default store: the single-store fallback needs exactly one permitted store (see StoreFallbackAllEndpointsIntegrationTest).
        User inFirst = nobody;
        int ordersBefore = fx.count("select count(*) from production_orders");

        MvcResult created = call(json(post("/api/production/orders"), orderBody(null, 10)), inFirst, null);
        assertEquals(400, created.getResponse().getStatus());
        assertTrue(JsonPath.<String>read(created.getResponse().getContentAsString(), "$.message").startsWith("Store is required"));
        assertEquals(400, status(json(post("/api/production/orders/check-availability"),
                "{\"recipeId\":%d,\"producedQuantity\":10}".formatted(recipe.getId())), inFirst));
        assertEquals(ordersBefore, fx.count("select count(*) from production_orders"), "nothing was created anywhere");
    }

    // ── bound POS device: only its register's store, membership never widens it ──

    @Test
    void aBoundDeviceIsLimitedToItsRegistersStoreEvenForAMemberOfBoth() throws Exception {
        StoreTerminals terminals = new StoreTerminals(deviceRepository, registerRepository, storeRepository);
        String terminalA = terminals.forStore(storeA.getId());
        long inA = draftOrderIn(storeA, memberAB);
        long inB = draftOrderIn(storeB, memberAB);

        // memberAB belongs to both stores, but this request comes from a device bound to store A.
        assertEquals(200, call(json(post("/api/production/orders"), orderBody(storeA.getId(), 10)), memberAB, terminalA)
                .getResponse().getStatus());
        assertEquals(403, call(json(post("/api/production/orders"), orderBody(storeB.getId(), 10)), memberAB, terminalA)
                .getResponse().getStatus());
        assertEquals(403, call(post("/api/production/orders/{id}/start", inB), memberAB, terminalA).getResponse().getStatus());
        assertEquals(403, call(get("/api/production/orders").param("storeId", "" + storeB.getId()), memberAB, terminalA)
                .getResponse().getStatus());
        assertEquals(200, call(post("/api/production/orders/{id}/start", inA), memberAB, terminalA).getResponse().getStatus());

        // an unfiltered list from that device is just its own store
        MvcResult list = call(get("/api/production/orders"), memberAB, terminalA);
        List<Integer> storeIds = JsonPath.read(list.getResponse().getContentAsString(), "$[*].storeId");
        assertTrue(!storeIds.isEmpty() && storeIds.stream().allMatch(s -> s.longValue() == storeA.getId()), storeIds.toString());
        assertEquals(0, new BigDecimal("20").compareTo(fx.qty(component, storeB)));
    }

    @Test
    void aBoundDeviceNeedsNoMembershipForItsOwnStore() throws Exception {
        StoreTerminals terminals = new StoreTerminals(deviceRepository, registerRepository, storeRepository);
        String terminalA = terminals.forStore(storeA.getId());
        assertEquals(200, call(json(post("/api/production/orders"), orderBody(storeA.getId(), 10)), nobody, terminalA)
                .getResponse().getStatus());
    }

    // ── list scoping ────────────────────────────────────────────────────

    @Test
    void listIsScopedToPermittedStores_andAFilterIsAuthorizedFirst() throws Exception {
        long inA = draftOrderIn(storeA, memberA);
        long inB = draftOrderIn(storeB, memberAB);

        List<Integer> ids = JsonPath.read(call(get("/api/production/orders"), memberA, null).getResponse().getContentAsString(), "$[*].id");
        assertTrue(ids.stream().anyMatch(i -> i.longValue() == inA));
        assertTrue(ids.stream().noneMatch(i -> i.longValue() == inB), "another store's order is not listed");

        List<Integer> both = JsonPath.read(call(get("/api/production/orders"), memberAB, null).getResponse().getContentAsString(), "$[*].id");
        assertTrue(both.stream().anyMatch(i -> i.longValue() == inA) && both.stream().anyMatch(i -> i.longValue() == inB));

        List<Integer> filtered = JsonPath.read(call(get("/api/production/orders").param("storeId", "" + storeB.getId()), memberAB, null)
                .getResponse().getContentAsString(), "$[*].id");
        assertTrue(filtered.stream().allMatch(i -> i.longValue() == inB));
    }

    @Test
    void aCallerWithNoStoreGetsAnEmptyList_notEverything() throws Exception {
        draftOrderIn(storeA, memberA);
        MvcResult list = call(get("/api/production/orders"), nobody, null);
        assertEquals(200, list.getResponse().getStatus());
        assertEquals("[]", list.getResponse().getContentAsString());
    }

    // ── unknown ids keep today's 400 ────────────────────────────────────

    @Test
    void anUnknownOrderIsStillA400() throws Exception {
        for (String action : new String[] {"start", "complete", "cancel"}) {
            MockHttpServletRequestBuilder b = json(post("/api/production/orders/{id}/" + action, 999_999_999L),
                    action.equals("complete") ? "{\"producedQuantity\":1,\"wasteQuantity\":0}" : "{}");
            MvcResult r = call(b, memberA, null);
            assertEquals(400, r.getResponse().getStatus(), action);
            assertEquals("Production order not found", JsonPath.read(r.getResponse().getContentAsString(), "$.message"));
        }
    }

    // ── existing business rules are unchanged ───────────────────────────

    @Test
    void theStatusMachineAndStockChecksKeepTheirMessages() throws Exception {
        long id = draftOrderIn(storeA, memberA);
        assertEquals("Only IN_PROGRESS orders can be completed", JsonPath.read(call(json(post("/api/production/orders/{id}/complete", id),
                "{\"producedQuantity\":1,\"wasteQuantity\":0}"), memberA, null).getResponse().getContentAsString(), "$.message"));
        call(post("/api/production/orders/{id}/start", id), memberA, null);
        assertEquals("Only DRAFT orders can be started", JsonPath.read(call(post("/api/production/orders/{id}/start", id), memberA, null)
                .getResponse().getContentAsString(), "$.message"));
        assertEquals(0, new BigDecimal("15").compareTo(fx.qty(component, storeA)), "the refused second start moved nothing");

        // not enough stock: the whole start is refused and nothing is deducted
        Store poor = fx.store("Poor");
        fx.grant(memberA, poor);
        fx.stock(component, poor, "1");
        long poorOrder = draftOrderIn(poor, memberA);
        MvcResult tooLittle = call(post("/api/production/orders/{id}/start", poorOrder), memberA, null);
        assertEquals(400, tooLittle.getResponse().getStatus());
        assertTrue(((String) JsonPath.read(tooLittle.getResponse().getContentAsString(), "$.message")).startsWith("Insufficient stock for"));
        assertEquals(0, new BigDecimal("1").compareTo(fx.qty(component, poor)));
    }
}
