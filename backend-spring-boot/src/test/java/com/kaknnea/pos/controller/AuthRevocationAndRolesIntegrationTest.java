package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Role;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.RoleRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.security.JwtUtil;
import java.util.Arrays;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * Login/permissions API, immediate token revocation, role assignment and the last-OWNER protection.
 * Real tokens go through the real JwtAuthFilter; admin calls inject authorities.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class AuthRevocationAndRolesIntegrationTest {

    private static final String PASSWORD = "Passw0rd!Strong1";

    @Autowired private MockMvc mockMvc;
    @Autowired private UserRepository userRepository;
    @Autowired private RoleRepository roleRepository;
    @Autowired private PasswordEncoder passwordEncoder;
    @Autowired private JwtUtil jwtUtil;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private jakarta.persistence.EntityManager em;

    private static RequestPostProcessor admin() {
        return user("owner@kaknnea.local").authorities(Arrays.stream(new String[] {"ROLE_OWNER"}).map(SimpleGrantedAuthority::new).toList());
    }

    private static RequestPostProcessor sysAdmin() {
        return user("owner@kaknnea.local").authorities(
                Arrays.stream(new String[] {"ROLE_SYSTEM_ADMIN", "PERM_USERS_MANAGE", "PERM_ROLE_MANAGE"}).map(SimpleGrantedAuthority::new).toList());
    }

    private User newUser(String roleName) {
        User u = new User();
        u.setEmail("t-" + UUID.randomUUID().toString().substring(0, 8) + "@kaknnea.test");
        u.setFullName("Test " + roleName);
        u.setPasswordHash(passwordEncoder.encode(PASSWORD));
        u.getRoles().add(roleRepository.findByName(roleName).orElseThrow());
        return userRepository.saveAndFlush(u);
    }

    private String login(User u) throws Exception {
        String body = mockMvc.perform(post("/api/auth/login").header("X-Client", "web").contentType(MediaType.APPLICATION_JSON)
                .content("{\"email\":\"%s\",\"password\":\"%s\"}".formatted(u.getEmail(), PASSWORD)))
                .andReturn().getResponse().getContentAsString();
        return JsonPath.read(body, "$.token");
    }

    private int me(String token) throws Exception {
        em.flush(); // the filter reads with JDBC: make the test's pending entity changes visible, as a commit would in production
        var r = mockMvc.perform(get("/api/auth/me").header("Authorization", "Bearer " + token)).andReturn().getResponse();
        return r.getStatus();
    }

    // ── GET /api/auth/me ────────────────────────────────────────────────

    @Test
    void meReturnsTheCurrentRolesPermissionsAndStores() throws Exception {
        User cashier = newUser("CASHIER");
        String token = login(cashier);
        String json = mockMvc.perform(get("/api/auth/me").header("Authorization", "Bearer " + token))
                .andReturn().getResponse().getContentAsString();
        assertEquals(cashier.getEmail(), JsonPath.read(json, "$.email"));
        List<String> roles = JsonPath.read(json, "$.roles");
        List<String> perms = JsonPath.read(json, "$.permissions");
        List<String> effective = JsonPath.read(json, "$.effectivePermissions");
        assertEquals(List.of("CASHIER"), roles);
        assertTrue(perms.contains("POS_SALE"));
        assertEquals(perms, effective);
        assertFalse(perms.contains("PRICE_OVERRIDE"));
        // no membership: no stores - except in a one-store database, where the only store is the user's (multi-store step 3)
        int storeCount = jdbc.queryForObject("select count(*) from stores", Integer.class);
        assertEquals(storeCount == 1 ? 1 : 0, ((List<?>) JsonPath.read(json, "$.stores")).size());
    }

    @Test
    void rolesAccessSaysWhichRolesTheCallerMayEditAndAssign() throws Exception {
        var owner = user("owner@kaknnea.local").authorities(new SimpleGrantedAuthority("ROLE_OWNER"), new SimpleGrantedAuthority("PERM_ROLE_MANAGE"));
        String o = mockMvc.perform(get("/api/roles/access").with(owner)).andReturn().getResponse().getContentAsString();
        List<String> ownerEditable = JsonPath.read(o, "$.editable");
        List<String> ownerAssignable = JsonPath.read(o, "$.assignable");
        assertFalse(ownerEditable.contains("OWNER"), "nobody edits OWNER");
        assertTrue(ownerEditable.contains("SYSTEM_ADMIN") && ownerEditable.contains("CASHIER"));
        assertTrue(ownerAssignable.contains("OWNER") && ownerAssignable.contains("SYSTEM_ADMIN"));
        String s = mockMvc.perform(get("/api/roles/access").with(sysAdmin())).andReturn().getResponse().getContentAsString();
        List<String> saEditable = JsonPath.read(s, "$.editable");
        List<String> saAssignable = JsonPath.read(s, "$.assignable");
        assertFalse(saEditable.contains("OWNER") || saEditable.contains("SYSTEM_ADMIN"));
        assertTrue(saEditable.contains("CASHIER") && saEditable.contains("MANAGER"));
        assertFalse(saAssignable.contains("OWNER") || saAssignable.contains("SYSTEM_ADMIN"));
        assertTrue(saAssignable.contains("CASHIER"));
        // without ROLE_MANAGE: forbidden
        assertEquals(403, mockMvc.perform(get("/api/roles/access").with(user("c@kaknnea.local").authorities(new SimpleGrantedAuthority("PERM_POS_SALE"))))
                .andReturn().getResponse().getStatus());
    }

    @Test
    void theRoleAuditListShowsWhoChangedWhatNewestFirst() throws Exception {
        User target = newUser("CASHIER");
        jdbc.update("insert into role_permission_audit (role_name, user_id, action, reason, actor_id) values ('MANAGER', ?, 'ASSIGN_ROLE', 'promoted', "
                + "(select id from users where email = 'owner@kaknnea.local'))", target.getId());
        String json = mockMvc.perform(get("/api/roles/audit?limit=5").with(admin_withRoleManage())).andReturn().getResponse().getContentAsString();
        assertEquals("ASSIGN_ROLE", JsonPath.read(json, "$[0].action"));
        assertEquals("MANAGER", JsonPath.read(json, "$[0].roleName"));
        assertEquals(target.getEmail(), JsonPath.read(json, "$[0].userEmail"));
        assertEquals("owner@kaknnea.local", JsonPath.read(json, "$[0].changedBy"));
        assertEquals("promoted", JsonPath.read(json, "$[0].reason"));
        assertEquals(403, mockMvc.perform(get("/api/roles/audit").with(user("c@kaknnea.local").authorities(new SimpleGrantedAuthority("PERM_POS_SALE"))))
                .andReturn().getResponse().getStatus());
    }

    private static RequestPostProcessor admin_withRoleManage() {
        return user("owner@kaknnea.local").authorities(new SimpleGrantedAuthority("ROLE_OWNER"), new SimpleGrantedAuthority("PERM_ROLE_MANAGE"));
    }

    @Test
    void meWithoutATokenIs401() throws Exception {
        assertEquals(401, mockMvc.perform(get("/api/auth/me")).andReturn().getResponse().getStatus());
    }

    @Test
    void loginReturnsEveryPermissionButTheInfrastructureOnesForTheOwnerOnly() throws Exception {
        User owner = newUser("OWNER");
        String json = mockMvc.perform(post("/api/auth/login").header("X-Client", "web").contentType(MediaType.APPLICATION_JSON)
                .content("{\"email\":\"%s\",\"password\":\"%s\"}".formatted(owner.getEmail(), PASSWORD))).andReturn().getResponse().getContentAsString();
        List<String> perms = JsonPath.read(json, "$.user.permissions");
        assertEquals(jdbc.queryForObject("select count(*) from permissions", Integer.class) - com.kaknnea.pos.security.InfrastructurePermissions.ALL.size(), perms.size());
        assertTrue(perms.stream().noneMatch(com.kaknnea.pos.security.InfrastructurePermissions::contains), "V207: stores, registers and devices are the administrator's");

        User sa = newUser("SYSTEM_ADMIN");
        String saJson = mockMvc.perform(post("/api/auth/login").header("X-Client", "web").contentType(MediaType.APPLICATION_JSON)
                .content("{\"email\":\"%s\",\"password\":\"%s\"}".formatted(sa.getEmail(), PASSWORD))).andReturn().getResponse().getContentAsString();
        List<String> saPerms = JsonPath.read(saJson, "$.user.permissions");
        assertFalse(saPerms.contains("POS_SALE"), "SYSTEM_ADMIN must not receive sale permissions");
        assertTrue(saPerms.contains("ROLE_MANAGE"));
    }

    // ── immediate revocation ────────────────────────────────────────────

    @Test
    void disablingAUserRejectsTheirExistingTokenOnTheNextRequest() throws Exception {
        User u = newUser("CASHIER");
        String token = login(u);
        assertEquals(200, me(token));
        assertEquals(200, mockMvc.perform(put("/api/users/{id}/status", u.getId()).with(admin())
                .contentType(MediaType.APPLICATION_JSON).content("{\"active\":false}")).andReturn().getResponse().getStatus());
        assertEquals(401, me(token));
    }

    @Test
    void changingAPasswordRejectsTheOldTokenButTheNewLoginWorks() throws Exception {
        User u = newUser("CASHIER");
        String token = login(u);
        assertEquals(200, mockMvc.perform(post("/api/auth/change-password").header("Authorization", "Bearer " + token)
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"currentPassword\":\"%s\",\"newPassword\":\"N3wPassw0rd!Strong\"}".formatted(PASSWORD))).andReturn().getResponse().getStatus());
        assertEquals(401, me(token));
        String body = mockMvc.perform(post("/api/auth/login").header("X-Client", "web").contentType(MediaType.APPLICATION_JSON)
                .content("{\"email\":\"%s\",\"password\":\"N3wPassw0rd!Strong\"}".formatted(u.getEmail()))).andReturn().getResponse().getContentAsString();
        assertEquals(200, me(JsonPath.read(body, "$.token")));
    }

    @Test
    void aTokenIssuedBeforeThisReleaseHasNoVersionClaimAndStillWorksUntilRevoked() throws Exception {
        User u = newUser("CASHIER");
        String legacy = jwtUtil.generateToken(u.getEmail(), List.of("CASHIER"), List.of("POS_SALE"));
        assertEquals(200, me(legacy));
        jdbc.update("update users set token_version = token_version + 1 where id = ?", u.getId());
        assertEquals(401, me(legacy));
    }

    @Test
    void aRoleChangeReachesTheUserWithoutANewLogin() throws Exception {
        User u = newUser("CASHIER");
        String token = login(u);
        assertEquals(200, mockMvc.perform(put("/api/users/{id}/roles", u.getId()).with(sysAdmin())
                .contentType(MediaType.APPLICATION_JSON).content("{\"roles\":[\"MANAGER\"]}")).andReturn().getResponse().getStatus());
        em.flush();
        String json = mockMvc.perform(get("/api/auth/me").header("Authorization", "Bearer " + token)).andReturn().getResponse().getContentAsString();
        assertEquals(List.of("MANAGER"), JsonPath.read(json, "$.roles"));
        assertTrue(((List<String>) JsonPath.read(json, "$.permissions")).contains("PRICE_OVERRIDE"));
    }

    // ── PUT /api/users/{id}/roles ───────────────────────────────────────

    @Test
    void rolesAreAssignedOnePerUserAndTheChangeIsAudited() throws Exception {
        User u = newUser("CASHIER");
        int before = jdbc.queryForObject("select count(*) from role_permission_audit", Integer.class);
        assertEquals(200, mockMvc.perform(put("/api/users/{id}/roles", u.getId()).with(sysAdmin())
                .contentType(MediaType.APPLICATION_JSON).content("{\"roles\":[\"ACCOUNTANT\"],\"reason\":\"moved to finance\"}")).andReturn().getResponse().getStatus());
        em.flush();
        assertEquals(List.of("ACCOUNTANT"), jdbc.queryForList("select r.name from user_roles ur join roles r on r.id = ur.role_id where ur.user_id = ?", String.class, u.getId()));
        assertTrue(jdbc.queryForObject("select count(*) from role_permission_audit", Integer.class) > before);
        // more than one role is refused
        assertEquals(400, mockMvc.perform(put("/api/users/{id}/roles", u.getId()).with(sysAdmin())
                .contentType(MediaType.APPLICATION_JSON).content("{\"roles\":[\"ACCOUNTANT\",\"MANAGER\"]}")).andReturn().getResponse().getStatus());
        // an unknown role is refused
        assertEquals(400, mockMvc.perform(put("/api/users/{id}/roles", u.getId()).with(sysAdmin())
                .contentType(MediaType.APPLICATION_JSON).content("{\"roles\":[\"ADMIN\"]}")).andReturn().getResponse().getStatus());
    }

    @Test
    void aSystemAdminCannotGrantTheOwnerOrSystemAdminRole_butAnOwnerCan() throws Exception {
        User u = newUser("CASHIER");
        assertEquals(403, mockMvc.perform(put("/api/users/{id}/roles", u.getId()).with(sysAdmin())
                .contentType(MediaType.APPLICATION_JSON).content("{\"roles\":[\"OWNER\"]}")).andReturn().getResponse().getStatus());
        assertEquals(403, mockMvc.perform(put("/api/users/{id}/roles", u.getId()).with(sysAdmin())
                .contentType(MediaType.APPLICATION_JSON).content("{\"roles\":[\"SYSTEM_ADMIN\"]}")).andReturn().getResponse().getStatus());
        assertEquals(200, mockMvc.perform(put("/api/users/{id}/roles", u.getId()).with(admin())
                .contentType(MediaType.APPLICATION_JSON).content("{\"roles\":[\"OWNER\"]}")).andReturn().getResponse().getStatus());
    }

    @Test
    void aCashierCannotAssignRoles() throws Exception {
        User u = newUser("CASHIER");
        RequestPostProcessor cashier = user("cashier@kaknnea.local").authorities(new SimpleGrantedAuthority("PERM_POS_SALE"));
        assertEquals(403, mockMvc.perform(put("/api/users/{id}/roles", u.getId()).with(cashier)
                .contentType(MediaType.APPLICATION_JSON).content("{\"roles\":[\"MANAGER\"]}")).andReturn().getResponse().getStatus());
    }

    // ── role permission edits ───────────────────────────────────────────

    @Test
    void theOwnerRoleCannotBeEditedByAnyone() throws Exception {
        Role owner = roleRepository.findByName("OWNER").orElseThrow();
        int perms = jdbc.queryForObject("select count(*) from role_permissions where role_id = ?", Integer.class, owner.getId());
        for (RequestPostProcessor who : new RequestPostProcessor[] {admin(), sysAdmin()}) {
            assertEquals(403, mockMvc.perform(put("/api/roles/{id}/permissions", owner.getId()).with(who)
                    .contentType(MediaType.APPLICATION_JSON).content("{\"permissions\":[\"POS_SALE\"]}")).andReturn().getResponse().getStatus());
            assertEquals(403, mockMvc.perform(put("/api/roles/{id}/permissions/grant-all", owner.getId()).with(who)).andReturn().getResponse().getStatus());
        }
        assertEquals(perms, jdbc.queryForObject("select count(*) from role_permissions where role_id = ?", Integer.class, owner.getId()));
    }

    @Test
    void aSystemAdminCannotEditItsOwnRole_andTheGrantAllRolesEndpointIsGone() throws Exception {
        Role sa = roleRepository.findByName("SYSTEM_ADMIN").orElseThrow();
        assertEquals(403, mockMvc.perform(put("/api/roles/{id}/permissions", sa.getId()).with(sysAdmin())
                .contentType(MediaType.APPLICATION_JSON).content("{\"permissions\":[\"POS_SALE\"]}")).andReturn().getResponse().getStatus());
        int status = mockMvc.perform(put("/api/roles/permissions/grant-all").with(admin())).andReturn().getResponse().getStatus();
        assertTrue(status >= 400, "grant-all-roles must not be available, was " + status);
    }

    @Test
    void everyRolePermissionChangeIsWrittenToTheAuditTable() throws Exception {
        Role cashier = roleRepository.findByName("CASHIER").orElseThrow();
        int before = jdbc.queryForObject("select count(*) from role_permission_audit", Integer.class);
        assertEquals(200, mockMvc.perform(put("/api/roles/{id}/permissions", cashier.getId()).with(sysAdmin())
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"permissions\":[\"POS_SALE\",\"PAYMENT_PROCESS\",\"DISCOUNT_APPLY\",\"CASH_EVENT\"],\"reason\":\"test\"}")).andReturn().getResponse().getStatus());
        em.flush();
        int after = jdbc.queryForObject("select count(*) from role_permission_audit", Integer.class);
        assertTrue(after > before);
        assertTrue(jdbc.queryForObject("select count(*) from role_permission_audit where role_name = 'CASHIER' and action = 'REVOKE'", Integer.class) > 0);
        assertNotEquals(0, jdbc.queryForObject("select count(*) from role_permission_audit where actor_id is not null", Integer.class));
    }

    // ── last-OWNER protection ───────────────────────────────────────────

    private void keepOnlyOneActiveOwner(User keep) {
        jdbc.update("update users set active = 0 where id in (select ur.user_id from user_roles ur join roles r on r.id = ur.role_id "
                + "where r.name = 'OWNER') and id <> ?", keep.getId());
    }

    @Test
    void theLastActiveOwnerCannotBeDisabledOrDemoted() throws Exception {
        User owner = newUser("OWNER");
        keepOnlyOneActiveOwner(owner);
        assertEquals(400, mockMvc.perform(put("/api/users/{id}/status", owner.getId()).with(admin())
                .contentType(MediaType.APPLICATION_JSON).content("{\"active\":false}")).andReturn().getResponse().getStatus());
        assertEquals(400, mockMvc.perform(put("/api/users/{id}/roles", owner.getId()).with(admin())
                .contentType(MediaType.APPLICATION_JSON).content("{\"roles\":[\"MANAGER\"]}")).andReturn().getResponse().getStatus());
        assertTrue(userRepository.findById(owner.getId()).orElseThrow().isActive());
        assertEquals(List.of("OWNER"), jdbc.queryForList("select r.name from user_roles ur join roles r on r.id = ur.role_id where ur.user_id = ?", String.class, owner.getId()));
    }

    @Test
    void anOwnerCanBeDisabledWhenAnotherActiveOwnerExists() throws Exception {
        User first = newUser("OWNER");
        User second = newUser("OWNER");
        keepOnlyOneActiveOwner(first);
        jdbc.update("update users set active = 1 where id = ?", second.getId());
        assertEquals(200, mockMvc.perform(put("/api/users/{id}/status", first.getId()).with(admin())
                .contentType(MediaType.APPLICATION_JSON).content("{\"active\":false}")).andReturn().getResponse().getStatus());
    }

    // ── roles release 2A.1: a SYSTEM_ADMIN and the protected roles ─────────────

    private int createUser(RequestPostProcessor who, String role) throws Exception {
        return mockMvc.perform(post("/api/users").with(who).contentType(MediaType.APPLICATION_JSON)
                .content("{\"email\":\"made-%s@kaknnea.test\",\"fullName\":\"Made\",\"password\":\"Passw0rd!Strong1\",\"roles\":[\"%s\"]}"
                        .formatted(UUID.randomUUID().toString().substring(0, 8), role))).andReturn().getResponse().getStatus();
    }

    @Test
    void aSystemAdminCannotCreateAnOwnerOrSystemAdminUser_butCanCreateOtherRoles_andItIsAudited() throws Exception {
        assertEquals(403, createUser(sysAdmin(), "OWNER"));
        assertEquals(403, createUser(sysAdmin(), "SYSTEM_ADMIN"));
        int before = jdbc.queryForObject("select count(*) from role_permission_audit", Integer.class);
        assertEquals(200, createUser(sysAdmin(), "CASHIER"));
        assertEquals(200, createUser(sysAdmin(), "MANAGER"));
        em.flush();
        assertEquals(2, jdbc.queryForObject("select count(*) from role_permission_audit", Integer.class) - before);
        assertEquals(200, createUser(admin(), "OWNER")); // an owner may
    }

    @Test
    void aSystemAdminCannotEditOrAssignAnOwnerOrSystemAdminUser() throws Exception {
        User owner = newUser("OWNER");
        User otherAdmin = newUser("SYSTEM_ADMIN");
        for (User target : new User[] {owner, otherAdmin}) {
            assertEquals(403, mockMvc.perform(put("/api/users/{id}/status", target.getId()).with(sysAdmin())
                    .contentType(MediaType.APPLICATION_JSON).content("{\"active\":false}")).andReturn().getResponse().getStatus());
            assertEquals(403, mockMvc.perform(put("/api/users/{id}/roles", target.getId()).with(sysAdmin())
                    .contentType(MediaType.APPLICATION_JSON).content("{\"roles\":[\"CASHIER\"]}")).andReturn().getResponse().getStatus());
        }
        User cashier = newUser("CASHIER");
        for (String role : new String[] {"OWNER", "SYSTEM_ADMIN"}) {
            assertEquals(403, mockMvc.perform(put("/api/users/{id}/roles", cashier.getId()).with(sysAdmin())
                    .contentType(MediaType.APPLICATION_JSON).content("{\"roles\":[\"" + role + "\"]}")).andReturn().getResponse().getStatus());
        }
        // every other assignment stays allowed
        for (String role : new String[] {"MANAGER", "ACCOUNTANT", "CASHIER"}) {
            assertEquals(200, mockMvc.perform(put("/api/users/{id}/roles", cashier.getId()).with(sysAdmin())
                    .contentType(MediaType.APPLICATION_JSON).content("{\"roles\":[\"" + role + "\"]}")).andReturn().getResponse().getStatus());
        }
    }

}
