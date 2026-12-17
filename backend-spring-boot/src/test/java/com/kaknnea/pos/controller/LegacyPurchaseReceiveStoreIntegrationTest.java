package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Purchase;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.StoreRepository;
import java.math.BigDecimal;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.http.MediaType;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.transaction.annotation.Transactional;

/**
 * Phase 1: the legacy /api/purchases flow. Receiving puts stock into the purchase's OWN destination store, which must
 * be authorized; a purchase with no destination can not be received (no store-1 fallback) and a purchase can not be
 * received twice.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class LegacyPurchaseReceiveStoreIntegrationTest {

    private static final String[] PURCHASING = {"ROLE_CASHIER", "PERM_PURCHASE_MANAGE"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private StoreRepository storeRepository;
    @Autowired private DeviceRepository deviceRepository;
    @Autowired private RegisterRepository registerRepository;

    private Phase1Fixtures fx;
    private Store storeA;
    private Store storeB;
    private Product item;
    private User memberA;
    private User memberAB;
    private User nobody;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        storeA = fx.store("Buy A");
        storeB = fx.store("Buy B");
        item = fx.product("Beans", "2");
        fx.stock(item, storeA, "10");
        memberA = fx.member("buyA", storeA);
        memberAB = fx.member("buyAB", storeA, storeB);
        nobody = fx.user("nobody");
    }

    private MvcResult call(String path, User who, String body, String terminal) throws Exception {
        var b = post(path).contentType(MediaType.APPLICATION_JSON).content(body == null ? "" : body);
        if (terminal != null) {
            b = b.header(StoreTerminals.HEADER, terminal);
        }
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, PURCHASING))).andReturn();
    }

    private MvcResult receive(long id, User who, String terminal) throws Exception {
        return call("/api/purchases/" + id + "/receive", who, null, terminal);
    }

    private String createBody(Long storeId) {
        return "{\"supplierId\":%d,%s\"lines\":[{\"productId\":%d,\"quantity\":10,\"unitCost\":4}]}".formatted(
                fx.supplier().getId(), storeId == null ? "" : "\"storeId\":%d,".formatted(storeId), item.getId());
    }

    private int purchases() {
        return fx.count("select count(*) from purchases");
    }

    // ── receiving ───────────────────────────────────────────────────────

    @Test
    void aMemberReceivesIntoThePurchasesStore_withTodaysWeightedAverageCostAndMovement() throws Exception {
        Purchase p = fx.purchase(storeA, item, "10", "4");
        MvcResult r = receive(p.getId(), memberA, null);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals("RECEIVED", JsonPath.read(r.getResponse().getContentAsString(), "$.status"));
        assertEquals(0, new BigDecimal("20").compareTo(fx.qty(item, storeA)));
        assertEquals(1, fx.movements(storeA, "STOCK_IN"));
        // (cost 2 x 10 on hand + cost 4 x 10 received) / 20 = 3.00
        assertEquals("3.00", fx.productCost(item));
    }

    @Test
    void aNonMemberIsRefusedAndNothingChanges() throws Exception {
        Purchase p = fx.purchase(storeA, item, "10", "4");
        assertEquals(403, receive(p.getId(), nobody, null).getResponse().getStatus());
        assertEquals(403, receive(fx.purchase(storeB, item, "5", "4").getId(), memberA, null).getResponse().getStatus());

        assertEquals("APPROVED", fx.purchaseStatus(p.getId()));
        assertEquals(0, new BigDecimal("10").compareTo(fx.qty(item, storeA)));
        assertEquals(null, fx.qty(item, storeB));
        assertEquals(0, fx.movements(storeA) + fx.movements(storeB));
        assertEquals("2.00", fx.productCost(item));
    }

    @Test
    void aPurchaseWithNoDestinationFailsClearly_andNeverLandsInStoreOneOrTheFirstStore() throws Exception {
        Store first = storeRepository.findAll().get(0);
        fx.stock(item, first, "10");
        User inFirst = fx.member("buyFirst", first);
        Purchase legacy = fx.purchase(null, item, "10", "4");

        MvcResult r = receive(legacy.getId(), inFirst, null);
        assertEquals(400, r.getResponse().getStatus());
        assertTrue(((String) JsonPath.read(r.getResponse().getContentAsString(), "$.message")).contains("no destination store"));
        assertEquals("APPROVED", fx.purchaseStatus(legacy.getId()), "still waiting for a store");
        assertEquals(0, new BigDecimal("10").compareTo(fx.qty(item, first)));
        assertEquals(0, new BigDecimal("10").compareTo(fx.qty(item, storeA)));
        assertEquals(0, fx.movements(first));
        assertEquals("2.00", fx.productCost(item));
    }

    @Test
    void aPurchaseCanNotBeReceivedTwice() throws Exception {
        Purchase p = fx.purchase(storeA, item, "10", "4");
        assertEquals(200, receive(p.getId(), memberA, null).getResponse().getStatus());
        MvcResult again = receive(p.getId(), memberA, null);
        assertEquals(400, again.getResponse().getStatus());
        assertEquals("Purchase already received", JsonPath.read(again.getResponse().getContentAsString(), "$.message"));
        assertEquals(0, new BigDecimal("20").compareTo(fx.qty(item, storeA)), "stock went up once");
        assertEquals(1, fx.movements(storeA, "STOCK_IN"));
    }

    @Test
    void anUnknownPurchaseIsStillA400() throws Exception {
        MvcResult r = receive(999_999_999L, memberA, null);
        assertEquals(400, r.getResponse().getStatus());
        assertEquals("Purchase not found", JsonPath.read(r.getResponse().getContentAsString(), "$.message"));
    }

    @Test
    void aBoundDeviceReceivesOnlyIntoItsOwnStore_evenForAMemberOfBoth() throws Exception {
        String terminalA = new StoreTerminals(deviceRepository, registerRepository, storeRepository).forStore(storeA.getId());
        Purchase inB = fx.purchase(storeB, item, "10", "4");
        Purchase inA = fx.purchase(storeA, item, "10", "4");
        assertEquals(403, receive(inB.getId(), memberAB, terminalA).getResponse().getStatus());
        assertEquals("APPROVED", fx.purchaseStatus(inB.getId()));
        assertEquals(200, receive(inA.getId(), memberAB, terminalA).getResponse().getStatus());
        // a device needs no membership for its own store
        Purchase another = fx.purchase(storeA, item, "1", "4");
        assertEquals(200, receive(another.getId(), nobody, terminalA).getResponse().getStatus());
    }

    // ── creating ────────────────────────────────────────────────────────

    @Test
    void aDestinationOnCreateMustBeAuthorized() throws Exception {
        int before = purchases();
        assertEquals(403, call("/api/purchases", memberA, createBody(storeB.getId()), null).getResponse().getStatus());
        assertEquals(403, call("/api/purchases", nobody, createBody(storeA.getId()), null).getResponse().getStatus());
        assertEquals(before, purchases(), "nothing was created");

        MvcResult ok = call("/api/purchases", memberA, createBody(storeA.getId()), null);
        assertEquals(200, ok.getResponse().getStatus(), ok.getResponse().getContentAsString());
        long id = ((Number) JsonPath.read(ok.getResponse().getContentAsString(), "$.id")).longValue();
        assertEquals(200, receive(id, memberA, null).getResponse().getStatus());
        assertEquals(0, new BigDecimal("20").compareTo(fx.qty(item, storeA)));
    }

    @Test
    void aPurchaseCreatedWithoutAStoreIsRefused_withA400_andNothingIsCreated() throws Exception {
        int before = purchases();
        // memberA has exactly one store, so a missing store would now fall back to it; a caller with no store is refused
        MvcResult created = call("/api/purchases", nobody, createBody(null), null);
        assertEquals(400, created.getResponse().getStatus(), created.getResponse().getContentAsString());
        assertTrue(JsonPath.<String>read(created.getResponse().getContentAsString(), "$.message").startsWith("Store is required"));
        assertEquals(before, purchases(), "no purchase row, and so none defaulted to store 1 or the first store");
        assertEquals(0, new BigDecimal("10").compareTo(fx.qty(item, storeA)));
    }

    @Test
    void aMissingStoreIsRefusedBeforeTheSupplierIsLooked_andForAnUnauthorizedCallerToo() throws Exception {
        int before = purchases();
        // an unknown supplier would be "Supplier not found"; the store check comes first
        String noStoreBadSupplier = "{\"supplierId\":999999999,\"lines\":[{\"productId\":%d,\"quantity\":10,\"unitCost\":4}]}"
                .formatted(item.getId());
        MvcResult r = call("/api/purchases", nobody, noStoreBadSupplier, null);
        assertEquals(400, r.getResponse().getStatus());
        assertTrue(JsonPath.<String>read(r.getResponse().getContentAsString(), "$.message").startsWith("Store is required"));
        // a caller with no memberships and no store gets the same 400, not a store-1 default and not a 403 leak
        assertEquals(400, call("/api/purchases", nobody, createBody(null), null).getResponse().getStatus());
        assertEquals(before, purchases());
    }

    @Test
    void aValidAuthorizedStoreStillCreatesAnApprovedPurchaseForThatStore() throws Exception {
        MvcResult created = call("/api/purchases", memberAB, createBody(storeB.getId()), null);
        assertEquals(200, created.getResponse().getStatus(), created.getResponse().getContentAsString());
        long id = ((Number) JsonPath.read(created.getResponse().getContentAsString(), "$.id")).longValue();
        assertEquals("APPROVED", fx.purchaseStatus(id));
        assertEquals(0, new BigDecimal("40").compareTo(new BigDecimal(JsonPath.read(created.getResponse().getContentAsString(), "$.totalAmount").toString())));
        assertEquals(200, receive(id, memberAB, null).getResponse().getStatus());
        assertEquals(0, new BigDecimal("10").compareTo(fx.qty(item, storeB)), "landed in the purchase's own store");
        assertEquals(0, new BigDecimal("10").compareTo(fx.qty(item, storeA)), "the other store is untouched");
    }
}
