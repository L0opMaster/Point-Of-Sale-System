package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.ProductUnitConversion;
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
 * Phase 1: executing a product conversion changes ONE store's stock, so that store must be named and authorized. There
 * is no default store - not store 1, not the first store.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class ProductConversionStoreIntegrationTest {

    private static final String[] INVENTORY = {"ROLE_CASHIER", "PERM_INVENTORY_MANAGE"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private StoreRepository storeRepository;
    @Autowired private DeviceRepository deviceRepository;
    @Autowired private RegisterRepository registerRepository;

    private Phase1Fixtures fx;
    private Store storeA;
    private Store storeB;
    private Product pack;
    private Product single;
    private ProductUnitConversion rule;
    private User memberA;
    private User memberAB;
    private User nobody;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        storeA = fx.store("Conv A");
        storeB = fx.store("Conv B");
        pack = fx.product("Pack", "6");
        single = fx.product("Single", "1");
        fx.stock(pack, storeA, "10");
        fx.stock(pack, storeB, "10");
        rule = fx.conversion(pack, single, "6"); // 1 pack -> 6 singles
        memberA = fx.member("convA", storeA);
        memberAB = fx.member("convAB", storeA, storeB);
        nobody = fx.user("nobody");
    }

    private MvcResult execute(User who, Long storeId, String qty, String terminal) throws Exception {
        String body = "{\"conversionId\":%d,\"sourceQuantity\":%s,%s\"reason\":\"test\"}".formatted(rule.getId(), qty,
                storeId == null ? "" : "\"storeId\":%d,".formatted(storeId));
        var b = post("/api/product-conversions/execute").contentType(MediaType.APPLICATION_JSON).content(body);
        if (terminal != null) {
            b = b.header(StoreTerminals.HEADER, terminal);
        }
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, INVENTORY))).andReturn();
    }

    @Test
    void aMemberConvertsInTheirStore_withTodaysArithmeticAndMovements() throws Exception {
        MvcResult r = execute(memberA, storeA.getId(), "3", null);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(0, new BigDecimal("7").compareTo(fx.qty(pack, storeA)));
        assertEquals(0, new BigDecimal("18").compareTo(fx.qty(single, storeA)), "3 packs make 18 singles");
        assertEquals(1, fx.movements(storeA, "CONVERSION_OUT"));
        assertEquals(1, fx.movements(storeA, "CONVERSION_IN"));
        assertEquals(0, new BigDecimal("10").compareTo(fx.qty(pack, storeB)), "the other store never moved");
    }

    @Test
    void aNonMemberIsRefusedAndNothingChanges() throws Exception {
        assertEquals(403, execute(nobody, storeA.getId(), "3", null).getResponse().getStatus());
        assertEquals(403, execute(memberA, storeB.getId(), "3", null).getResponse().getStatus());
        assertEquals(0, new BigDecimal("10").compareTo(fx.qty(pack, storeA)));
        assertEquals(0, new BigDecimal("10").compareTo(fx.qty(pack, storeB)));
        assertNull(fx.qty(single, storeA));
        assertNull(fx.qty(single, storeB));
        assertEquals(0, fx.movements(storeA) + fx.movements(storeB));
    }

    @Test
    void aMissingStoreIsA400_andNeverFallsBackToStoreOneOrTheFirstStore() throws Exception {
        // Stock the products in the FIRST store of the system and make the caller a member of it: a fallback would be
        // authorized and would convert there. It must be refused, and that stock must stay exactly as it was.
        Store first = storeRepository.findAll().get(0);
        fx.stock(pack, first, "10");
        User inFirst = fx.member("convFirst", first);

        MvcResult r = execute(inFirst, null, "3", null);
        assertEquals(400, r.getResponse().getStatus());
        assertEquals("Store is required", JsonPath.read(r.getResponse().getContentAsString(), "$.message"));
        assertEquals(0, new BigDecimal("10").compareTo(fx.qty(pack, first)));
        assertNull(fx.qty(single, first));
        assertEquals(0, fx.movements(first));
    }

    @Test
    void aBoundDeviceCannotConvertInAnotherStoreEvenForAMemberOfBoth() throws Exception {
        String terminalA = new StoreTerminals(deviceRepository, registerRepository, storeRepository).forStore(storeA.getId());
        assertEquals(403, execute(memberAB, storeB.getId(), "1", terminalA).getResponse().getStatus());
        assertEquals(0, new BigDecimal("10").compareTo(fx.qty(pack, storeB)));
        assertEquals(200, execute(memberAB, storeA.getId(), "1", terminalA).getResponse().getStatus());
        assertEquals(200, execute(nobody, storeA.getId(), "1", terminalA).getResponse().getStatus(), "a device needs no membership for its own store");
    }

    @Test
    void existingBusinessRulesKeepTheirMessages() throws Exception {
        MvcResult tooMuch = execute(memberA, storeA.getId(), "11", null);
        assertEquals(400, tooMuch.getResponse().getStatus());
        assertEquals("Insufficient source stock", JsonPath.read(tooMuch.getResponse().getContentAsString(), "$.message"));
        assertEquals(0, new BigDecimal("10").compareTo(fx.qty(pack, storeA)), "the refusal moved nothing");

        Store empty = fx.store("Conv Empty");
        fx.grant(memberA, empty);
        MvcResult noRow = execute(memberA, empty.getId(), "1", null);
        assertEquals("Source stock not found", JsonPath.read(noRow.getResponse().getContentAsString(), "$.message"));

        String body = "{\"conversionId\":999999999,\"sourceQuantity\":1,\"storeId\":%d}".formatted(storeA.getId());
        MvcResult unknown = mockMvc.perform(post("/api/product-conversions/execute").contentType(MediaType.APPLICATION_JSON)
                .content(body).with(Phase1Fixtures.as(memberA, INVENTORY))).andReturn();
        assertEquals(400, unknown.getResponse().getStatus());
        assertEquals("Conversion not found", JsonPath.read(unknown.getResponse().getContentAsString(), "$.message"));
    }
}
