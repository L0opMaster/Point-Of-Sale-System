package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.RoleRepository;
import com.kaknnea.pos.repository.StoreRepository;
import java.util.Arrays;
import java.util.List;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * {@code POST /api/roles} (V204): guarded by ROLES_CREATE AND the all-stores scope (role templates are shared by every store), the name is
 * normalised and unique ignoring case (409 ROLE_NAME_TAKEN), protected and authority-like names are refused (400 ROLE_NAME_INVALID), the first
 * permissions pass the delegation rule, and the creation is audited. Mock users hold ONLY the listed authorities.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class RoleCreationIntegrationTest {

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private StoreRepository stores;
    @Autowired private RoleRepository roles;

    private User everywhere; // a member of every store: "may use every store"
    private User onlyA;      // a member of one store of several: a branch manager

    @BeforeEach
    void setUp() {
        Phase1Fixtures fx = new Phase1Fixtures(ctx);
        Store a = fx.store("Rc A");
        fx.store("Rc B");
        everywhere = fx.member("rcEverywhere", stores.findAll().toArray(new Store[0]));
        onlyA = fx.member("rcOnlyA", a);
    }

    private static RequestPostProcessor as(User u, String... authorities) {
        return user(u.getEmail()).authorities(Arrays.stream(authorities).map(SimpleGrantedAuthority::new).toList());
    }

    /** Exactly these permissions (no legacy expansion). */
    private static RequestPostProcessor perms(User u, String... permissions) {
        return as(u, java.util.stream.Stream.concat(Arrays.stream(permissions).map(p -> "PERM_" + p), java.util.stream.Stream.of("TEST_NO_LEGACY_EXPANSION"))
                .toArray(String[]::new));
    }

    private MockHttpServletResponse create(RequestPostProcessor who, String body) throws Exception {
        return mockMvc.perform(post("/api/roles").with(who).contentType(MediaType.APPLICATION_JSON).content(body)).andReturn().getResponse();
    }

    @Test
    void rolesCreateIsHeldByTheOwnerAndTheSystemAdministratorOnly() {
        List<String> holders = jdbc.queryForList("select r.name from roles r join role_permissions rp on rp.role_id = r.id "
                + "join permissions p on p.id = rp.permission_id where p.name = 'ROLES_CREATE' order by r.name", String.class);
        assertEquals(List.of("OWNER", "SYSTEM_ADMIN"), holders); // V204 gave it to the owner, V207 to the administrator
    }

    @Test
    void anOwnerCreatesARoleWithItsFirstPermissions_normalisedAndAudited() throws Exception {
        MockHttpServletResponse r = create(as(everywhere, "ROLE_OWNER"),
                "{\"name\":\" store supervisor \",\"permissions\":[\"POS_REGISTER_VIEW\",\"REPORTS_SALES_VIEW\"],\"reason\":\"night shift lead\"}");
        assertEquals(201, r.getStatus(), r.getContentAsString());
        assertEquals("STORE_SUPERVISOR", JsonPath.read(r.getContentAsString(), "$.name"));
        List<String> perms = JsonPath.read(r.getContentAsString(), "$.permissions[*].name");
        assertEquals(java.util.Set.of("POS_REGISTER_VIEW", "REPORTS_SALES_VIEW"), new java.util.HashSet<>(perms));
        assertTrue(roles.findByName("STORE_SUPERVISOR").isPresent());

        List<String> audit = jdbc.queryForList("select concat(action, ':', coalesce(permission_name, '-'), ':', coalesce(reason, '')) from role_permission_audit "
                + "where role_name = 'STORE_SUPERVISOR' order by id", String.class);
        assertEquals(List.of("CREATE:-:night shift lead", "GRANT:POS_REGISTER_VIEW:night shift lead", "GRANT:REPORTS_SALES_VIEW:night shift lead"), audit);
    }

    @Test
    void anEmptyRoleIsFine() throws Exception {
        MockHttpServletResponse r = create(perms(everywhere, "ROLES_CREATE"), "{\"name\":\"Trainee\"}");
        assertEquals(201, r.getStatus(), r.getContentAsString());
        assertEquals(List.of(), JsonPath.read(r.getContentAsString(), "$.permissions"));
    }

    @Test
    void aTakenNameIsAConflict_ignoringCase() throws Exception {
        for (String name : List.of("CASHIER", "cashier", "Cashier ")) {
            MockHttpServletResponse r = create(as(everywhere, "ROLE_OWNER"), "{\"name\":\"" + name + "\"}");
            assertEquals(409, r.getStatus(), name + ": " + r.getContentAsString());
            assertEquals("ROLE_NAME_TAKEN", JsonPath.read(r.getContentAsString(), "$.code"));
        }
        assertEquals(201, create(as(everywhere, "ROLE_OWNER"), "{\"name\":\"AUDITOR\"}").getStatus());
        assertEquals(409, create(as(everywhere, "ROLE_OWNER"), "{\"name\":\"auditor\"}").getStatus(), "a name created a moment ago is taken too");
    }

    @Test
    void protectedMalformedAndAuthorityLikeNamesAreRefused() throws Exception {
        for (String name : List.of("", "X", "9LIVES", "BAD!NAME", "OWNER", "system admin", "ROLE_SNEAKY", "perm_sneaky", "A".repeat(51))) {
            MockHttpServletResponse r = create(as(everywhere, "ROLE_OWNER"), "{\"name\":\"" + name + "\"}");
            // OWNER / SYSTEM_ADMIN exist already, but they are refused as protected names first
            assertEquals(400, r.getStatus(), name + ": " + r.getContentAsString());
            assertEquals("ROLE_NAME_INVALID", JsonPath.read(r.getContentAsString(), "$.code"), name);
        }
    }

    @Test
    void withoutRolesCreateTheGuardRefuses_evenWithTheOtherRoleRights() throws Exception {
        for (String permission : List.of("ROLES_VIEW", "ROLES_PERMISSIONS_EDIT", "ROLES_GRANT_ALL", "ROLE_MANAGE")) {
            MockHttpServletResponse r = create(perms(everywhere, permission), "{\"name\":\"NOPE_" + permission + "\"}");
            assertEquals(403, r.getStatus(), permission);
        }
        assertTrue(roles.findAll().stream().noneMatch(r -> r.getName().startsWith("NOPE_")));
    }

    @Test
    void aBranchManagerWithRolesCreateIsRefused_templatesAreTopManagements() throws Exception {
        MockHttpServletResponse r = create(perms(onlyA, "ROLES_CREATE"), "{\"name\":\"BRANCH_HELPER\"}");
        assertEquals(403, r.getStatus(), r.getContentAsString());
        assertEquals("FORBIDDEN", JsonPath.read(r.getContentAsString(), "$.code"));
        assertTrue(roles.findByName("BRANCH_HELPER").isEmpty());
    }

    @Test
    void theFirstPermissionsPassTheDelegationRule() throws Exception {
        // the rule reads what the creator holds in the database (a per-user grant here), not the request's authorities
        jdbc.update("insert into user_permissions (user_id, permission_id) select ?, id from permissions where name = 'POS_REGISTER_VIEW'", everywhere.getId());
        // a non-king creator cannot start a role with a permission they do not hold
        MockHttpServletResponse refused = create(perms(everywhere, "ROLES_CREATE", "POS_REGISTER_VIEW"),
                "{\"name\":\"WIDER\",\"permissions\":[\"POS_REGISTER_VIEW\",\"USERS_STORES_MANAGE\"]}");
        assertEquals(403, refused.getStatus(), refused.getContentAsString());
        assertTrue(roles.findByName("WIDER").isEmpty());

        MockHttpServletResponse allowed = create(perms(everywhere, "ROLES_CREATE", "POS_REGISTER_VIEW"),
                "{\"name\":\"NARROW\",\"permissions\":[\"POS_REGISTER_VIEW\"]}");
        assertEquals(201, allowed.getStatus(), allowed.getContentAsString());
    }

    @Test
    void anUnknownPermissionIsABadRequest() throws Exception {
        MockHttpServletResponse r = create(as(everywhere, "ROLE_OWNER"), "{\"name\":\"GHOST\",\"permissions\":[\"NO_SUCH_PERMISSION\"]}");
        assertEquals(400, r.getStatus());
        assertTrue(roles.findByName("GHOST").isEmpty());
    }
}
