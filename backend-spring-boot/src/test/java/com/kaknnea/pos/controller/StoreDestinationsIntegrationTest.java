package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.transaction.annotation.Transactional;

/**
 * GET /api/stores/destinations: the Mobile transfer picker's directory. Guarded by PERM_INV_TRANSFERS_CREATE only, returns
 * nothing but id + name, and does not widen the caller's store memberships.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class StoreDestinationsIntegrationTest {

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;

    private Phase1Fixtures fx;
    private Store warehouse;
    private Store branch;
    private User warehouseMember;
    private User nobody;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        warehouse = fx.store("Dest Warehouse");
        branch = fx.store("Dest Branch");
        warehouseMember = fx.member("destWarehouse", warehouse);
        nobody = fx.user("destNobody");
    }

    private MvcResult directory(User who, String... authorities) throws Exception {
        return mockMvc.perform(get("/api/stores/destinations").with(Phase1Fixtures.as(who, authorities))).andReturn();
    }

    @Test
    void aTransferManagerGetsEveryStoreAsIdAndNameOnly() throws Exception {
        MvcResult r = directory(warehouseMember, "ROLE_CASHIER", "PERM_INV_TRANSFERS_VIEW", "PERM_INV_TRANSFERS_CREATE", "PERM_INV_TRANSFERS_COMPLETE", "PERM_INV_TRANSFERS_CANCEL");
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        List<Map<String, Object>> stores = JsonPath.read(r.getResponse().getContentAsString(), "$");
        assertTrue(stores.size() >= 2);
        for (Map<String, Object> s : stores) {
            assertEquals(java.util.Set.of("id", "name"), s.keySet(), "only the fields the picker needs: " + s);
        }
        assertTrue(stores.stream().anyMatch(s -> branch.getId().equals(((Number) s.get("id")).longValue())
                && branch.getName().equals(s.get("name"))), "a destination the caller is NOT a member of is offered");
        assertTrue(stores.stream().anyMatch(s -> warehouse.getId().equals(((Number) s.get("id")).longValue())));
    }

    @Test
    void theResponseNeverCarriesAddressPhoneOrRegisters() throws Exception {
        String body = directory(warehouseMember, "ROLE_CASHIER", "PERM_INV_TRANSFERS_VIEW", "PERM_INV_TRANSFERS_CREATE", "PERM_INV_TRANSFERS_COMPLETE", "PERM_INV_TRANSFERS_CANCEL").getResponse().getContentAsString();
        for (String leaked : new String[] {"address", "phone", "register", "telephone"}) {
            assertFalse(body.toLowerCase().contains(leaked), leaked + " must not be in " + body);
        }
    }

    @Test
    void aCallerWithoutTheTransferPermissionIsRefused_evenWithOtherStorePermissions() throws Exception {
        assertEquals(403, directory(warehouseMember, "ROLE_CASHIER").getResponse().getStatus());
        assertEquals(403, directory(warehouseMember, "ROLE_CASHIER", "PERM_STORE_MANAGE", "PERM_INVENTORY_MANAGE",
                "PERM_POS_SALE").getResponse().getStatus(), "the broader store-list permissions do not open it");
    }

    @Test
    void anAnonymousCallerIsRefused() throws Exception {
        int status = mockMvc.perform(get("/api/stores/destinations")).andReturn().getResponse().getStatus();
        assertTrue(status == 401 || status == 403, "was " + status);
    }

    @Test
    void readingTheDirectoryDoesNotChangeTheCallersMemberships() throws Exception {
        int before = fx.count("select count(*) from user_stores where user_id = ?", nobody.getId());
        assertEquals(200, directory(nobody, "ROLE_CASHIER", "PERM_INV_TRANSFERS_VIEW", "PERM_INV_TRANSFERS_CREATE", "PERM_INV_TRANSFERS_COMPLETE", "PERM_INV_TRANSFERS_CANCEL").getResponse().getStatus());
        assertEquals(before, fx.count("select count(*) from user_stores where user_id = ?", nobody.getId()));
        assertEquals(0, before, "a caller with no memberships has none afterwards either");
    }

    @Test
    void theOtherStoreEndpointsKeepTheirOwnGuards() throws Exception {
        assertEquals(403, mockMvc.perform(get("/api/stores").with(Phase1Fixtures.as(nobody, "ROLE_CLERK")))
                .andReturn().getResponse().getStatus());
        assertEquals(200, mockMvc.perform(get("/api/stores").with(Phase1Fixtures.as(nobody, "ROLE_CASHIER", "PERM_INV_TRANSFERS_VIEW", "PERM_INV_TRANSFERS_CREATE", "PERM_INV_TRANSFERS_COMPLETE", "PERM_INV_TRANSFERS_CANCEL")))
                .andReturn().getResponse().getStatus());
    }
}
