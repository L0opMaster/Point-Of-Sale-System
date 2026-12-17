package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.StoreRepository;
import java.util.List;
import java.util.Set;
import java.util.TreeSet;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.annotation.Transactional;

/**
 * GET /api/reports/inventory-valuation shows only the stores the caller is authorized for (StoreAccessService#resolveReadScope):
 * every store for the OWNER role or a caller who has every store, otherwise exactly their own stores (none = an empty report,
 * never "everything"); a store id that is sent and not allowed is a 403.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class InventoryValuationReportScopeIntegrationTest {

    private static final String PATH = "/api/reports/inventory-valuation";

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private StoreRepository storeRepository;

    private Phase1Fixtures fx;
    private Store storeA;
    private Store storeB;
    private Store storeC;
    private Product product;
    private User one;       // member of A
    private User two;       // member of A and B, but not of C or of the seeded store
    private User everyone;  // member of every store that exists
    private User nobody;    // no membership
    private User owner;     // OWNER role, no membership

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        storeA = fx.store("Val A");
        storeB = fx.store("Val B");
        storeC = fx.store("Val C");
        product = fx.product("Valuation item", "2");
        fx.stock(product, storeA, "10");
        fx.stock(product, storeB, "20");
        fx.stock(product, storeC, "30");
        one = fx.member("one", storeA);
        two = fx.member("two", storeA, storeB);
        everyone = fx.member("everyone", storeRepository.findAll().toArray(new Store[0]));
        nobody = fx.user("nobody");
        owner = fx.user("owner");
    }

    private MvcResult call(User who, boolean asOwner, Long storeId) throws Exception {
        MockHttpServletRequestBuilder b = get(PATH);
        if (storeId != null) {
            b = b.param("storeId", "" + storeId);
        }
        String[] auth = asOwner ? new String[] {"ROLE_OWNER", "PERM_REPORTS_VIEW", "PERM_COST_VIEW"} : new String[] {"PERM_REPORTS_VIEW", "PERM_COST_VIEW"};
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, auth))).andReturn();
    }

    /** The store ids that hold the test product in the report. */
    private Set<Long> storesOf(MvcResult r) throws Exception {
        List<Number> ids = JsonPath.read(r.getResponse().getContentAsString(), "$.items[?(@.productId == " + product.getId() + ")].storeId");
        Set<Long> out = new TreeSet<>();
        ids.forEach(n -> out.add(n.longValue()));
        return out;
    }

    @Test
    void theOwnerGetsAllStores_andMayNameAnyExistingStore() throws Exception {
        MvcResult all = call(owner, true, null);
        assertEquals(200, all.getResponse().getStatus());
        assertEquals(Set.of(storeA.getId(), storeB.getId(), storeC.getId()), storesOf(all));
        assertEquals(Set.of(storeB.getId()), storesOf(call(owner, true, storeB.getId())), "an owner may name any store");
        assertEquals(400, call(owner, true, 999_999_999L).getResponse().getStatus(), "an unknown store is refused, not an empty 200");
    }

    @Test
    void aSingleStoreUserGetsOnlyTheirStore() throws Exception {
        MvcResult r = call(one, false, null);
        assertEquals(200, r.getResponse().getStatus());
        assertEquals(Set.of(storeA.getId()), storesOf(r));
        List<Number> everyStore = JsonPath.read(r.getResponse().getContentAsString(), "$.items[*].storeId");
        assertTrue(everyStore.stream().allMatch(n -> n.longValue() == storeA.getId()), "no row of any other store: " + everyStore);
        assertEquals(Set.of(storeA.getId()), storesOf(call(one, false, storeA.getId())));
    }

    @Test
    void aMultiStoreUserWithoutFullAccessGetsOnlyTheirStores() throws Exception {
        MvcResult r = call(two, false, null);
        assertEquals(Set.of(storeA.getId(), storeB.getId()), storesOf(r), "not C, and not the seeded store they are not a member of");
        List<Number> everyStore = JsonPath.read(r.getResponse().getContentAsString(), "$.items[*].storeId");
        assertTrue(everyStore.stream().allMatch(n -> n.longValue() == storeA.getId() || n.longValue() == storeB.getId()), everyStore.toString());
    }

    @Test
    void aUserWhoHasEveryStoreGetsAllStores_withoutBeingOwner() throws Exception {
        assertEquals(Set.of(storeA.getId(), storeB.getId(), storeC.getId()), storesOf(call(everyone, false, null)));
    }

    @Test
    void aStoreIdThatIsNotAuthorizedIsA403_andShowsNothing() throws Exception {
        assertEquals(403, call(one, false, storeB.getId()).getResponse().getStatus());
        assertEquals(403, call(two, false, storeC.getId()).getResponse().getStatus());
        assertEquals(403, call(nobody, false, storeA.getId()).getResponse().getStatus());
    }

    @Test
    void aUserWithNoStoreGetsAnEmptyReport_neverEverything() throws Exception {
        MvcResult r = call(nobody, false, null);
        assertEquals(200, r.getResponse().getStatus());
        List<Object> items = JsonPath.read(r.getResponse().getContentAsString(), "$.items");
        assertEquals(0, items.size());
        assertEquals(0, new java.math.BigDecimal(JsonPath.read(r.getResponse().getContentAsString(), "$.totalValue").toString())
                .compareTo(java.math.BigDecimal.ZERO));
    }

    @Test
    void theTotalCoversOnlyTheVisibleStores() throws Exception {
        // cost 2.00 x (10 + 20) = 60.00 for the product in A and B; user 'two' sees A and B only (C's 30 x 2 = 60 is not in it)
        MvcResult r = call(two, false, null);
        List<Number> values = JsonPath.read(r.getResponse().getContentAsString(), "$.items[?(@.productId == " + product.getId() + ")].quantity");
        assertEquals(2, values.size());
        assertEquals(30.0, values.stream().mapToDouble(Number::doubleValue).sum(), 0.001);
    }
}
