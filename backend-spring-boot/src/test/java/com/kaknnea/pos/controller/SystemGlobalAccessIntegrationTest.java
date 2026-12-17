package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.security.StoreAccessService;
import com.kaknnea.pos.service.StoreScopeGuard;
import com.kaknnea.pos.testsupport.TestAuthorities;
import java.lang.reflect.Method;
import java.util.Arrays;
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
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * RBAC purge 11.2: "may use every store" is the SYSTEM_GLOBAL_ACCESS permission (V199) or membership of every store - never a role name. The OWNER and
 * SYSTEM_ADMIN roles hold the permission in the database; a caller who only CARRIES the role name (no permission) gets nothing from it.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class SystemGlobalAccessIntegrationTest {

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private StoreRepository stores;
    @Autowired private StoreAccessService storeAccess;
    @Autowired private StoreScopeGuard storeScopeGuard;

    private Phase1Fixtures fx;
    private Store storeA;
    private Store storeB;
    private User nobody;      // a user with no store
    private User onlyA;
    private User everywhere;  // a member of every store that exists

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        storeA = fx.store("Sga A");
        storeB = fx.store("Sga B");
        nobody = fx.user("sgaNobody");
        onlyA = fx.member("sgaOnlyA", storeA);
        everywhere = fx.member("sgaEverywhere", stores.findAll().toArray(new Store[0]));
    }

    @AfterEach
    void clear() {
        SecurityContextHolder.clearContext();
    }

    private static RequestPostProcessor as(User u, String... authorities) {
        return user(u.getEmail()).authorities(Arrays.stream(authorities).map(SimpleGrantedAuthority::new).toList());
    }

    private void signIn(User u, String... authorities) {
        // exactly these authorities: no seeded-role expansion, so a bare role name stays a bare role name
        SecurityContextHolder.getContext().setAuthentication(new org.springframework.security.authentication.UsernamePasswordAuthenticationToken(
                u.getEmail(), "x", Arrays.stream(authorities).map(SimpleGrantedAuthority::new).toList()));
    }

    @Test
    void hasGlobalAccessIsGone() {
        for (Method m : StoreAccessService.class.getDeclaredMethods()) {
            assertFalse(m.getName().equals("hasGlobalAccess"), "the role-name 'king' check was removed");
        }
    }

    @Test
    void allStoresAccessIsThePermissionOrMembershipOfEveryStore_neverARoleName() {
        signIn(nobody, "PERM_SYSTEM_GLOBAL_ACCESS");
        assertTrue(storeAccess.hasAllStoresAccess(), "the permission, with no membership at all");

        for (String roleOnly : List.of("ROLE_OWNER", "ROLE_SYSTEM_ADMIN")) {
            signIn(nobody, roleOnly);
            assertFalse(storeAccess.hasAllStoresAccess(), roleOnly + " carried without the permission grants nothing");
        }
        signIn(onlyA, "ROLE_OWNER", "ROLE_SYSTEM_ADMIN", "PERM_USERS_MANAGE");
        assertFalse(storeAccess.hasAllStoresAccess(), "one store of several");

        signIn(everywhere);
        assertTrue(storeAccess.hasAllStoresAccess(), "membership of every store, no permission");
    }

    @Test
    void canUseAnyStoreOnlyWithThePermissionOrAMembership() {
        signIn(nobody, "PERM_SYSTEM_GLOBAL_ACCESS");
        assertTrue(storeAccess.canUseStore(storeA.getId()) && storeAccess.canUseStore(storeB.getId()));
        signIn(nobody, "ROLE_OWNER");
        assertFalse(storeAccess.canUseStore(storeA.getId()), "the OWNER role name alone no longer opens every store");
        signIn(onlyA);
        assertTrue(storeAccess.canUseStore(storeA.getId()));
        assertFalse(storeAccess.canUseStore(storeB.getId()));
    }

    @Test
    void aTicketWithNoStoreMayBeManagedByTheGlobalHolderNotByTheBareRoleName() {
        // a database with several stores: the one-store fallback does not apply
        assertTrue(stores.count() > 1);
        signIn(nobody, "PERM_SYSTEM_GLOBAL_ACCESS");
        assertTrue(storeScopeGuard.mayManageUnassigned());
        signIn(nobody, "ROLE_OWNER");
        assertFalse(storeScopeGuard.mayManageUnassigned());
        signIn(nobody, "PERM_REPORTS_VIEW");
        assertFalse(storeScopeGuard.mayManageUnassigned(), "the legacy reports marker was purged (11.3)");
        signIn(nobody, "PERM_DINING_TABLES_ASSIGN_STORE");
        assertTrue(storeScopeGuard.mayManageUnassigned(), "a manager is whoever may assign a store to tickets and tables");
    }

    @Test
    void myStoresListsEveryStoreForTheGlobalHolderAndOnlyMembershipsForTheRest() throws Exception {
        int all = (int) stores.count();
        String global = mockMvc.perform(get("/api/users/me/stores").with(as(nobody, "PERM_SYSTEM_GLOBAL_ACCESS"))).andReturn().getResponse().getContentAsString();
        assertEquals(all, ((List<?>) JsonPath.read(global, "$")).size());
        String owner = mockMvc.perform(get("/api/users/me/stores").with(as(onlyA, "ROLE_X"))).andReturn().getResponse().getContentAsString();
        assertEquals(List.of(storeA.getId().intValue()), JsonPath.read(owner, "$[*].id"));
    }

    /** The 10.2 caveat closed: the seeded SYSTEM_ADMIN holds the permission, so with no membership it edits role templates and manages user stores. */
    @Test
    void theSeededSystemAdminIsTopManagementWithoutAnyStoreMembership() throws Exception {
        assertTrue(TestAuthorities.SEEDED.get("SYSTEM_ADMIN").contains("SYSTEM_GLOBAL_ACCESS"));
        jdbc.update("insert into roles (name, description, active) values ('TMP_SGA_ROLE', 't', true)");
        long role = jdbc.queryForObject("select id from roles where name = 'TMP_SGA_ROLE'", Long.class);
        String[] admin = TestAuthorities.expand("ROLE_SYSTEM_ADMIN");
        assertEquals(200, mockMvc.perform(put("/api/roles/" + role + "/permissions").contentType(MediaType.APPLICATION_JSON).content("{\"permissions\":[]}")
                .with(as(nobody, admin))).andReturn().getResponse().getStatus());
        User target = fx.user("sgaTarget");
        assertEquals(200, mockMvc.perform(put("/api/users/" + target.getId() + "/stores/" + storeA.getId()).with(as(nobody, admin))).andReturn().getResponse().getStatus());
        // ... and the same permissions without SYSTEM_GLOBAL_ACCESS (and no membership of every store) are Top Management no more
        String[] withoutScope = Arrays.stream(admin).filter(a -> !a.equals("PERM_SYSTEM_GLOBAL_ACCESS")).toArray(String[]::new);
        assertEquals(403, mockMvc.perform(put("/api/roles/" + role + "/permissions").contentType(MediaType.APPLICATION_JSON).content("{\"permissions\":[]}")
                .with(as(nobody, withoutScope))).andReturn().getResponse().getStatus());
        assertEquals(403, mockMvc.perform(put("/api/users/" + target.getId() + "/stores/" + storeA.getId()).with(as(nobody, withoutScope))).andReturn().getResponse().getStatus());
    }

    /**
     * The Top Management gap on the web panel: an owner without user_stores rows got 403 after picking a store. Reads go through
     * requireReadableStore (any store for an all-stores caller) and writes through requireStoreAccess, which now lets a SYSTEM_GLOBAL_ACCESS
     * holder on a device that fixes no store use every store too - exactly what canUseStore answers.
     */
    @Test
    void theGlobalHolderReadsAndWritesAnyStore_aBareRoleOrAnotherMemberDoesNot() {
        signIn(nobody, "PERM_SYSTEM_GLOBAL_ACCESS");
        assertEquals(storeB.getId(), storeAccess.requireReadableStore(storeB.getId()).getId());
        assertEquals(storeA.getId(), storeAccess.requireReadableStore(storeA.getId()).getId());
        assertEquals(storeB.getId(), storeAccess.requireStoreAccess(storeB.getId()).getId(), "writes too, without a membership");
        assertEquals(storeA.getId(), storeAccess.requireStoreAccessOrDefault(storeA.getId()).getId());
        assertThrows(com.kaknnea.pos.exception.ApiException.class, () -> storeAccess.requireReadableStore(Long.MAX_VALUE), "an unknown store is a 400");
        signIn(nobody, "ROLE_OWNER");
        assertThrows(AccessDeniedException.class, () -> storeAccess.requireReadableStore(storeA.getId()), "the role name alone opens nothing");
        assertThrows(AccessDeniedException.class, () -> storeAccess.requireStoreAccess(storeA.getId()));
        signIn(onlyA);
        assertEquals(storeA.getId(), storeAccess.requireReadableStore(storeA.getId()).getId());
        assertThrows(AccessDeniedException.class, () -> storeAccess.requireReadableStore(storeB.getId()));
        assertThrows(AccessDeniedException.class, () -> storeAccess.requireStoreAccess(storeB.getId()), "a branch user writes their store only");
    }

    @Test
    void topManagementReadsAnyStoresStockCountsValuationAndHistoryWithoutMembership() throws Exception {
        String[] topManagement = {"PERM_SYSTEM_GLOBAL_ACCESS", "PERM_INV_STOCK_LEVELS_VIEW", "PERM_INV_COUNTS_VIEW",
                "PERM_INV_VALUATION_VIEW", "PERM_INV_HISTORY_VIEW"};
        String[] branchManager = Arrays.copyOfRange(topManagement, 1, topManagement.length);
        String b = String.valueOf(storeB.getId());
        String a = String.valueOf(storeA.getId());
        for (String path : List.of("/api/inventory/stocks", "/api/inventory/valuation", "/api/inventory/movements")) {
            assertEquals(200, mockMvc.perform(get(path).param("storeId", b).with(as(nobody, topManagement)))
                    .andReturn().getResponse().getStatus(), path + " for a store the owner is no member of");
            assertEquals(200, mockMvc.perform(get(path).param("storeId", a).with(as(onlyA, branchManager)))
                    .andReturn().getResponse().getStatus(), path + " for the member's own store");
            assertEquals(403, mockMvc.perform(get(path).param("storeId", b).with(as(onlyA, branchManager)))
                    .andReturn().getResponse().getStatus(), path + " for another store, without the permission");
        }
        String today = java.time.LocalDate.now().toString();
        assertEquals(200, mockMvc.perform(get("/api/inventory/counts").param("date", today).param("storeId", b).with(as(nobody, topManagement)))
                .andReturn().getResponse().getStatus());
        assertEquals(403, mockMvc.perform(get("/api/inventory/counts").param("date", today).param("storeId", b).with(as(onlyA, branchManager)))
                .andReturn().getResponse().getStatus());
        // the store must exist: an all-stores caller probing an unknown id gets 400, not an empty page
        assertEquals(400, mockMvc.perform(get("/api/inventory/stocks").param("storeId", String.valueOf(Long.MAX_VALUE)).with(as(nobody, topManagement)))
                .andReturn().getResponse().getStatus());
    }
}
