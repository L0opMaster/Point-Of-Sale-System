package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.kaknnea.pos.security.AuthorityService;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * Permission delegation: a branch manager (a "general") cannot edit global role templates, can give a staff member only permissions
 * they hold themselves, and cannot assign a role that exceeds their own permissions. An owner is exempt from the subset rule.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class PermissionDelegationIntegrationTest {

    private static final String LOCKDOWN = "Only Top Management can modify global role templates. Please assign individual user permissions instead.";
    private static final String SUBSET = "You cannot grant permissions you do not possess";

    @Autowired private MockMvc mockMvc;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private AuthorityService authorityService;

    private String managerEmail;
    private long cashierId;
    private long outsiderId;
    private long cashierRoleId;
    private String heldByManager;
    private String notHeldByManager;

    private long newStore() {
        jdbc.update("insert into stores (name, created_at, updated_at) values (?, now(), now())", "Deleg " + UUID.randomUUID());
        return jdbc.queryForObject("select max(id) from stores", Long.class);
    }

    private long newUser(String role, long storeId) {
        String email = "d-" + UUID.randomUUID().toString().substring(0, 8) + "@kaknnea.test";
        jdbc.update("insert into users (email, full_name, password_hash, active, token_version) values (?, 'Deleg', 'x', 1, 0)", email);
        long id = jdbc.queryForObject("select id from users where email = ?", Long.class, email);
        jdbc.update("insert into user_roles (user_id, role_id) select ?, id from roles where name = ?", id, role);
        jdbc.update("insert into user_stores (user_id, store_id, active) values (?, ?, 1)", id, storeId);
        return id;
    }

    @BeforeEach
    void setUp() {
        long storeA = newStore();
        long storeB = newStore(); // the manager is not in B, so they are not an all-stores caller
        long managerId = newUser("MANAGER", storeA);
        managerEmail = jdbc.queryForObject("select email from users where id = ?", String.class, managerId);
        cashierId = newUser("CASHIER", storeA);
        outsiderId = newUser("CASHIER", storeB);
        cashierRoleId = jdbc.queryForObject("select id from roles where name = 'CASHIER'", Long.class);
        List<String> manager = jdbc.queryForList("select p.name from role_permissions rp join roles r on r.id = rp.role_id "
                + "join permissions p on p.id = rp.permission_id where r.name = 'MANAGER'", String.class);
        List<String> cashier = jdbc.queryForList("select p.name from role_permissions rp join roles r on r.id = rp.role_id "
                + "join permissions p on p.id = rp.permission_id where r.name = 'CASHIER'", String.class);
        heldByManager = manager.stream().filter(p -> !cashier.contains(p)).findFirst().orElseThrow();
        notHeldByManager = jdbc.queryForList("select name from permissions", String.class).stream()
                .filter(p -> !manager.contains(p)).findFirst().orElseThrow();
        authorityService.invalidateAll();
    }

    private RequestPostProcessor manager() {
        return user(managerEmail).authorities(new SimpleGrantedAuthority("ROLE_MANAGER"), new SimpleGrantedAuthority("PERM_USERS_MANAGE"),
                new SimpleGrantedAuthority("PERM_ROLE_MANAGE"));
    }

    private RequestPostProcessor owner() {
        return user("owner@kaknnea.local").authorities(new SimpleGrantedAuthority("ROLE_OWNER"), new SimpleGrantedAuthority("PERM_USERS_MANAGE"),
                new SimpleGrantedAuthority("PERM_ROLE_MANAGE"));
    }

    private MvcResult call(MockHttpServletRequestBuilder b, RequestPostProcessor who, String json) throws Exception {
        if (json != null) {
            b.contentType(MediaType.APPLICATION_JSON).content(json);
        }
        return mockMvc.perform(b.with(who)).andReturn();
    }

    private static String perms(String... names) {
        return "{\"permissions\":[" + String.join(",", java.util.Arrays.stream(names).map(n -> "\"" + n + "\"").toList()) + "]}";
    }

    private int extraRows(long userId) {
        return jdbc.queryForObject("select count(*) from user_permissions where user_id = ?", Integer.class, userId);
    }

    // ── role templates are Top Management only ─────────────────────────

    @Test
    void aGeneralCannotEditARoleTemplate_evenWithRoleManage() throws Exception {
        MvcResult r = call(put("/api/roles/" + cashierRoleId + "/permissions"), manager(), perms(heldByManager));
        assertEquals(403, r.getResponse().getStatus());
        assertTrue(r.getResponse().getContentAsString().contains(LOCKDOWN), r.getResponse().getContentAsString());
        assertEquals(403, call(put("/api/roles/" + cashierRoleId + "/permissions/grant-all"), manager(), null).getResponse().getStatus());
    }

    @Test
    void rolesAccessListsNothingEditableForAGeneral_butEveryNonProtectedRoleForTheOwner() throws Exception {
        String g = call(get("/api/roles/access"), manager(), null).getResponse().getContentAsString();
        assertTrue(((List<?>) com.jayway.jsonpath.JsonPath.read(g, "$.editable")).isEmpty(), g);
        assertTrue(((List<?>) com.jayway.jsonpath.JsonPath.read(g, "$.assignable")).contains("CASHIER"), g);
        String o = call(get("/api/roles/access"), owner(), null).getResponse().getContentAsString();
        assertTrue(((List<String>) com.jayway.jsonpath.JsonPath.read(o, "$.editable")).contains("CASHIER"), o);
    }

    // ── the seeded default matrix (V186) ───────────────────────────────

    private java.util.Set<String> seeded(String role) {
        return new java.util.HashSet<>(jdbc.queryForList("select p.name from role_permissions rp join roles r on r.id = rp.role_id "
                + "join permissions p on p.id = rp.permission_id where r.name = ?", String.class, role));
    }

    @Test
    void defaultMatrix_ownerHoldsAllButInfrastructure_managerCanDelegateButNotEditRolesOrCompany_systemAdminStaysAdministrationOnly() {
        java.util.Set<String> all = new java.util.HashSet<>(jdbc.queryForList("select name from permissions", String.class));
        all.removeIf(com.kaknnea.pos.security.InfrastructurePermissions::contains); // V207: the administrator's alone
        assertEquals(all, seeded("OWNER"));
        java.util.Set<String> manager = seeded("MANAGER");
        assertTrue(manager.containsAll(List.of("USERS_MANAGE", "SETTINGS_MANAGE", "POS_SALE", "VOID_SALE", "POS_REFUND", "SHIFT_MANAGE", "CASH_EVENT")));
        assertFalse(manager.contains("ROLE_MANAGE"));
        assertFalse(manager.contains("OWNER_REPORT_VIEW"));
        assertFalse(manager.contains("STORE_MANAGE"));
        // a manager must hold everything a cashier and an accountant hold, or they could not hand those roles out
        assertTrue(manager.containsAll(seeded("CASHIER")), "cashier perms the manager lacks: " + seeded("CASHIER"));
        assertEquals(java.util.Set.of("USERS_MANAGE", "ROLE_MANAGE", "STORE_MANAGE", "SETTINGS_MANAGE", "DEVICE_TERMINATE", "DEVICE_TERMINATE_ALL",
                "CATALOG_UNITS_VIEW", "CATALOG_UNITS_CREATE", "CATALOG_UNITS_EDIT",
                // V193: SETTINGS_MANAGE has always opened the register / device administration
                "SHIFTS_REGISTERS_VIEW", "SHIFTS_REGISTERS_MANAGE", "SHIFTS_REGISTERS_BIND_DEVICE",
                // V194: ... and every Settings category (SETTINGS_MAINTENANCE_RUN is the OWNER's alone)
                "SETTINGS_GENERAL_VIEW", "SETTINGS_COMPANY_VIEW", "SETTINGS_TAX_VIEW",
                "SETTINGS_PAYMENT_METHODS_VIEW", "SETTINGS_CURRENCIES_VIEW", "SETTINGS_PRINTERS_VIEW",
                "SETTINGS_POS_VIEW", "SETTINGS_STORE_VIEW", "SETTINGS_GENERAL_MANAGE",
                "SETTINGS_COMPANY_MANAGE", "SETTINGS_TAX_MANAGE", "SETTINGS_PAYMENT_METHODS_MANAGE",
                "SETTINGS_CURRENCIES_MANAGE", "SETTINGS_CURRENCIES_RATE_MANAGE", "SETTINGS_PRINTERS_MANAGE",
                "SETTINGS_POS_MANAGE", "SETTINGS_POS_SECURITY_MANAGE", "SETTINGS_STORE_MANAGE",
                "SETTINGS_COMPANY_DEFAULTS_MANAGE", "SETTINGS_LIMITS_MANAGE",
                // V198: USERS_MANAGE and ROLE_MANAGE became the user and role rights (never the employee ones, never ROLES_GRANT_ALL)
                "USERS_VIEW", "USERS_CREATE", "USERS_STATUS_MANAGE", "USERS_ROLE_ASSIGN", "USERS_PERMISSIONS_MANAGE", "USERS_STORES_MANAGE",
                "HR_POSITIONS_MANAGE", "HR_DEPARTMENTS_MANAGE", "ROLES_VIEW", "ROLES_PERMISSIONS_EDIT", "ROLES_AUDIT_VIEW", "ROLES_CATALOG_VIEW",
                // V199: the Top Management scope
                "SYSTEM_GLOBAL_ACCESS", "ROLES_CREATE", "ROLES_GRANT_ALL"), seeded("SYSTEM_ADMIN"));
        assertFalse(seeded("CASHIER").contains("VOID_SALE") || seeded("CASHIER").contains("POS_REFUND") || seeded("CASHIER").contains("USERS_MANAGE"));
    }

    @Test
    void aGeneralSwitchesAccountsOnlyInTheirOwnStore() throws Exception {
        assertEquals(200, call(put("/api/users/" + cashierId + "/status"), manager(), "{\"active\":false}").getResponse().getStatus());
        assertEquals(403, call(put("/api/users/" + outsiderId + "/status"), manager(), "{\"active\":false}").getResponse().getStatus());
    }

    @Test
    void aGeneralStillReadsTheRoles() throws Exception {
        assertEquals(200, call(get("/api/roles"), manager(), null).getResponse().getStatus());
        assertEquals(200, call(get("/api/roles/" + cashierRoleId + "/permissions"), manager(), null).getResponse().getStatus());
    }

    @Test
    void theOwnerStillEditsARoleTemplate() throws Exception {
        List<String> current = jdbc.queryForList("select p.name from role_permissions rp join permissions p on p.id = rp.permission_id where rp.role_id = ?",
                String.class, cashierRoleId);
        assertEquals(200, call(put("/api/roles/" + cashierRoleId + "/permissions"), owner(), perms(current.toArray(String[]::new))).getResponse().getStatus());
    }

    // ── per-user grants: the subset rule ───────────────────────────────

    @Test
    void aGeneralGrantsAPermissionTheyHold_andItTakesEffect() throws Exception {
        assertEquals(200, call(put("/api/users/" + cashierId + "/permissions"), manager(), perms(heldByManager)).getResponse().getStatus());
        assertEquals(1, extraRows(cashierId));
        String email = jdbc.queryForObject("select email from users where id = ?", String.class, cashierId);
        assertTrue(authorityService.snapshot(email).permissions().contains(heldByManager));
        // revoking it again
        assertEquals(200, call(put("/api/users/" + cashierId + "/permissions"), manager(), perms()).getResponse().getStatus());
        assertEquals(0, extraRows(cashierId));
        assertFalse(authorityService.snapshot(email).permissions().contains(heldByManager));
        assertTrue(jdbc.queryForObject("select count(*) from role_permission_audit where user_id = ? and action in ('GRANT_USER','REVOKE_USER')",
                Integer.class, cashierId) >= 2);
    }

    @Test
    void aGeneralCannotGrantAPermissionTheyDoNotHold() throws Exception {
        MvcResult r = call(put("/api/users/" + cashierId + "/permissions"), manager(), perms(heldByManager, notHeldByManager));
        assertEquals(403, r.getResponse().getStatus());
        assertTrue(r.getResponse().getContentAsString().contains(SUBSET), r.getResponse().getContentAsString());
        assertEquals(0, extraRows(cashierId), "nothing is saved when any part is refused");
    }

    @Test
    void aGeneralCannotTouchAUserOutsideTheirStore() throws Exception {
        assertEquals(403, call(put("/api/users/" + outsiderId + "/permissions"), manager(), perms(heldByManager)).getResponse().getStatus());
        assertEquals(403, call(get("/api/users/" + outsiderId + "/permissions"), manager(), null).getResponse().getStatus());
    }

    @Test
    void theOwnerGrantsAnyPermission() throws Exception {
        assertEquals(200, call(put("/api/users/" + cashierId + "/permissions"), owner(), perms(notHeldByManager)).getResponse().getStatus());
        assertEquals(1, extraRows(cashierId));
    }

    @Test
    void theDialogListsOnlyWhatTheCallerMayGrant() throws Exception {
        String json = call(get("/api/users/" + cashierId + "/permissions"), manager(), null).getResponse().getContentAsString();
        assertTrue(json.contains("\"" + heldByManager + "\""));
        assertFalse(json.contains("\"name\":\"" + notHeldByManager + "\""), "a permission the manager lacks is not offered");
    }

    // ── role assignment must not exceed the caller ─────────────────────

    private void createExceedingRole() {
        jdbc.update("insert into roles (name) values ('DELEG_BIG')");
        jdbc.update("insert into role_permissions (role_id, permission_id) select r.id, p.id from roles r, permissions p where r.name = 'DELEG_BIG' and p.name = ?",
                notHeldByManager);
        authorityService.invalidateAll();
    }

    @Test
    void aGeneralCannotAssignARoleThatExceedsTheirPermissions() throws Exception {
        createExceedingRole();
        MvcResult r = call(put("/api/users/" + cashierId + "/roles"), manager(), "{\"roles\":[\"DELEG_BIG\"]}");
        assertEquals(403, r.getResponse().getStatus());
        assertTrue(r.getResponse().getContentAsString().contains(SUBSET), r.getResponse().getContentAsString());
        assertEquals("CASHIER", jdbc.queryForObject("select r.name from user_roles ur join roles r on r.id = ur.role_id where ur.user_id = ?", String.class, cashierId));
    }

    @Test
    void aGeneralCannotCreateAUserWithARoleThatExceedsTheirPermissions() throws Exception {
        createExceedingRole();
        String body = "{\"email\":\"new-" + UUID.randomUUID().toString().substring(0, 6) + "@kaknnea.test\",\"fullName\":\"N\",\"password\":\"Passw0rd!Strong1\",\"roles\":[\"DELEG_BIG\"]}";
        MvcResult r = call(post("/api/users"), manager(), body);
        assertEquals(403, r.getResponse().getStatus());
        assertNotNull(r.getResponse().getContentAsString());
    }

    // ── user creation binds the new account to the creator's store(s) ──

    private String createBody(String email) {
        return "{\"email\":\"" + email + "\",\"fullName\":\"Hired\",\"password\":\"Passw0rd!Strong1\",\"roles\":[\"CASHIER\"]}";
    }

    private String createBody(String email, long storeId) {
        return createBody(email).replaceFirst("\\}$", ",\"storeId\":" + storeId + "}");
    }

    private List<Long> activeStoresOf(String email) {
        return jdbc.queryForList("select us.store_id from user_stores us join users u on u.id = us.user_id where u.email = ? and us.active = 1 order by us.store_id",
                Long.class, email);
    }

    private long managerStore(String email) {
        return jdbc.queryForObject("select us.store_id from user_stores us join users u on u.id = us.user_id where u.email = ?", Long.class, email);
    }

    @Test
    void aGeneralWithOneStoreHiresIntoThatStore_andStillSeesTheNewUser() throws Exception {
        String email = "hire-" + UUID.randomUUID().toString().substring(0, 6) + "@kaknnea.test";
        assertEquals(200, call(post("/api/users"), manager(), createBody(email)).getResponse().getStatus());
        assertEquals(List.of(managerStore(managerEmail)), activeStoresOf(email), "bound to exactly the manager's store");
        String list = call(get("/api/users"), manager(), null).getResponse().getContentAsString();
        assertTrue(list.contains(email), "the manager still sees the person they just hired");
        assertEquals(1, jdbc.queryForObject("select count(*) from user_stores us join users u on u.id = us.user_id where u.email = ? and us.granted_by = "
                + "(select id from users where email = ?)", Integer.class, email, managerEmail), "the grant records who hired them");
    }

    @Test
    void aGeneralWithTwoStoresBindsTheNewUserToBoth() throws Exception {
        long second = newStore();
        long managerId = jdbc.queryForObject("select id from users where email = ?", Long.class, managerEmail);
        jdbc.update("insert into user_stores (user_id, store_id, active) values (?, ?, 1)", managerId, second);
        String email = "hire2-" + UUID.randomUUID().toString().substring(0, 6) + "@kaknnea.test";
        assertEquals(200, call(post("/api/users"), manager(), createBody(email)).getResponse().getStatus());
        assertEquals(2, activeStoresOf(email).size());
        assertTrue(activeStoresOf(email).contains(second));
    }

    @Test
    void aMultiStoreGeneralNamingOneOfTheirStoresBindsTheNewUserOnlyThere() throws Exception {
        long mine = managerStore(managerEmail);
        long second = newStore();
        long managerId = jdbc.queryForObject("select id from users where email = ?", Long.class, managerEmail);
        jdbc.update("insert into user_stores (user_id, store_id, active) values (?, ?, 1)", managerId, second);
        String email = "pick-" + UUID.randomUUID().toString().substring(0, 6) + "@kaknnea.test";
        assertEquals(200, call(post("/api/users"), manager(), createBody(email, second)).getResponse().getStatus());
        assertEquals(List.of(second), activeStoresOf(email), "bound to the named store only, not to " + mine);
        assertTrue(call(get("/api/users"), manager(), null).getResponse().getContentAsString().contains(email));
    }

    @Test
    void aGeneralNamingAStoreThatIsNotTheirsGets403_andNothingIsCreated() throws Exception {
        long foreign = newStore();
        String email = "foreign-" + UUID.randomUUID().toString().substring(0, 6) + "@kaknnea.test";
        MvcResult r = call(post("/api/users"), manager(), createBody(email, foreign));
        assertEquals(403, r.getResponse().getStatus());
        assertTrue(r.getResponse().getContentAsString().contains("your own stores"), r.getResponse().getContentAsString());
        assertEquals(0, jdbc.queryForObject("select count(*) from users where email = ?", Integer.class, email));
    }

    @Test
    void aGeneralWithNoStoreNamingAStoreGets403() throws Exception {
        jdbc.update("delete from user_stores where user_id = (select id from users where email = ?)", managerEmail);
        authorityService.invalidateAll();
        assertEquals(403, call(post("/api/users"), manager(),
                createBody("nost-" + UUID.randomUUID().toString().substring(0, 6) + "@kaknnea.test", newStore())).getResponse().getStatus());
    }

    @Test
    void anOwnerMayBindTheNewUserToAnyExistingStoreButNotToAMissingOne() throws Exception {
        long any = newStore();
        String email = "kingpick-" + UUID.randomUUID().toString().substring(0, 6) + "@kaknnea.test";
        assertEquals(200, call(post("/api/users"), owner(), createBody(email, any)).getResponse().getStatus());
        assertEquals(List.of(any), activeStoresOf(email));
        assertEquals(400, call(post("/api/users"), owner(),
                createBody("nostore-" + UUID.randomUUID().toString().substring(0, 6) + "@kaknnea.test", 987654321L)).getResponse().getStatus());
    }

    @Test
    void aGeneralWithNoStoreCannotCreateAUser() throws Exception {
        jdbc.update("delete from user_stores where user_id = (select id from users where email = ?)", managerEmail);
        authorityService.invalidateAll();
        String email = "nostore-" + UUID.randomUUID().toString().substring(0, 6) + "@kaknnea.test";
        assertEquals(400, call(post("/api/users"), manager(), createBody(email)).getResponse().getStatus());
        assertEquals(0, jdbc.queryForObject("select count(*) from users where email = ?", Integer.class, email), "nothing was created");
    }

    @Test
    void anOwnerCreatesAUserWithoutAStore() throws Exception {
        String email = "kinghire-" + UUID.randomUUID().toString().substring(0, 6) + "@kaknnea.test";
        assertEquals(200, call(post("/api/users"), owner(), createBody(email)).getResponse().getStatus());
        assertTrue(activeStoresOf(email).isEmpty());
    }

    @Test
    void aGeneralStillAssignsARoleWithinTheirPermissions() throws Exception {
        assertEquals(200, call(put("/api/users/" + cashierId + "/roles"), manager(), "{\"roles\":[\"CASHIER\"]}").getResponse().getStatus());
    }
}
