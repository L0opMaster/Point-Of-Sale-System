package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.security.AuthorityService;
import com.kaknnea.pos.security.InfrastructurePermissions;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import java.util.TreeSet;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.GrantedAuthority;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * V207: stores, registers and devices belong to SYSTEM_ADMIN (V208: but stopping a device of one's own store is an emergency anyone in charge may
 * do). The separation is proven on requests, not on rows: the OWNER role is widened at
 * runtime, so deleting its role_permissions rows alone changes nothing. Each caller here is a real account with the seeded role, and holds
 * exactly what {@link AuthorityService} says - ROLE_OWNER is widened by OwnerAuthorityFilter as in production.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class InfrastructureSeparationIntegrationTest {

    private static final String CREATE_STORE = "{\"name\":\"Store %s\"}";

    @Autowired private MockMvc mockMvc;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private AuthorityService authorityService;
    @Autowired private jakarta.persistence.EntityManager entityManager;
    @Autowired private org.springframework.context.ApplicationContext ctx;
    @Autowired private DeviceRepository devices;

    private Phase1Fixtures fixtures() {
        return new Phase1Fixtures(ctx);
    }

    private long deviceIn(Store store) {
        StoreTerminals terminals = new StoreTerminals(devices, ctx.getBean(com.kaknnea.pos.repository.RegisterRepository.class),
                ctx.getBean(com.kaknnea.pos.repository.StoreRepository.class));
        return devices.findByTerminalId(terminals.forStore(store.getId())).orElseThrow().getId();
    }

    private long account(String role, String email) {
        jdbc.update("insert into users (email, password_hash, full_name, active, created_at) values (?, 'x', ?, true, now())", email, role);
        long id = jdbc.queryForObject("select id from users where email = ?", Long.class, email);
        jdbc.update("insert into user_roles (user_id, role_id) select ?, id from roles where name = ?", id, role);
        return id;
    }

    private static String email(String role) {
        return role.toLowerCase() + "-" + UUID.randomUUID().toString().substring(0, 8) + "@kaknnea.test";
    }

    private RequestPostProcessor as(String role, String email) {
        authorityService.invalidateAll();
        var snapshot = authorityService.snapshot(email);
        List<GrantedAuthority> authorities = new ArrayList<>(List.of(new SimpleGrantedAuthority("ROLE_" + role)));
        snapshot.permissions().forEach(p -> authorities.add(AuthorityService.permission(p)));
        return user(email).authorities(authorities);
    }

    private RequestPostProcessor newCaller(String role) {
        String email = email(role);
        account(role, email);
        return as(role, email);
    }

    private int status(MockHttpServletRequestBuilder request, RequestPostProcessor caller) throws Exception {
        return mockMvc.perform(request.with(caller)).andReturn().getResponse().getStatus();
    }

    private static MockHttpServletRequestBuilder json(MockHttpServletRequestBuilder request, String body) {
        return request.contentType(MediaType.APPLICATION_JSON).content(body);
    }

    private static MockHttpServletRequestBuilder createStore() {
        return json(post("/api/stores"), CREATE_STORE.formatted(UUID.randomUUID()));
    }

    private Set<String> held(String role) {
        return new TreeSet<>(jdbc.queryForList("select p.name from role_permissions rp join roles r on r.id = rp.role_id "
                + "join permissions p on p.id = rp.permission_id where r.name = ?", String.class, role));
    }

    private long storeId() {
        jdbc.update("insert into stores (name, created_at, updated_at) values (?, now(), now())", "Infra " + UUID.randomUUID());
        return jdbc.queryForObject("select max(id) from stores", Long.class);
    }

    @Test
    void onlySystemAdminHoldsTheInfrastructurePermissionsInTheDatabase() {
        assertEquals(InfrastructurePermissions.ALL,
                new TreeSet<>(jdbc.queryForList("select name from permissions where name in ('STORE_MANAGE', 'SHIFTS_REGISTERS_MANAGE', "
                        + "'SHIFTS_REGISTERS_BIND_DEVICE', 'DEVICE_TERMINATE_ALL')", String.class)),
                "every name of the set is a real permission");
        for (String role : jdbc.queryForList("select name from roles", String.class)) {
            Set<String> infrastructure = new TreeSet<>(held(role));
            infrastructure.retainAll(InfrastructurePermissions.ALL);
            assertEquals("SYSTEM_ADMIN".equals(role) ? new TreeSet<>(InfrastructurePermissions.ALL) : Set.of(), infrastructure, role);
        }
        assertTrue(held("SYSTEM_ADMIN").containsAll(List.of("ROLES_CREATE", "ROLES_GRANT_ALL", "DEVICE_TERMINATE")));
    }

    @Test
    void aManagerStopsADeviceOfTheirOwnStore_notAnotherStores_andCannotBringItBack() throws Exception {
        Store mine = fixtures().store("Infra mine");
        Store other = fixtures().store("Infra other");
        String email = fixtures().member("infraManager", mine).getEmail();
        jdbc.update("insert into user_roles (user_id, role_id) select u.id, r.id from users u, roles r where u.email = ? and r.name = 'MANAGER'", email);
        long own = deviceIn(mine);
        long foreign = deviceIn(other);
        RequestPostProcessor manager = as("MANAGER", email);

        assertEquals(403, status(post("/api/devices/{id}/terminate", foreign), manager), "another store's device");
        assertEquals(200, status(post("/api/devices/{id}/terminate", own), manager));
        assertFalse(devices.findById(own).orElseThrow().isActive());

        assertEquals(403, status(post("/api/devices/{id}/reinstate", own), manager));
        assertEquals(403, status(post("/api/stores/{id}/unbind-all-devices", mine.getId()), manager), "that is DEVICE_TERMINATE_ALL");
    }

    @Test
    void anOwnerStopsADeviceOfAnyStore_butOnlyAnAdministratorBringsItBack() throws Exception {
        Store store = fixtures().store("Infra owner");
        long device = deviceIn(store);
        RequestPostProcessor owner = newCaller("OWNER");

        assertEquals(200, status(post("/api/devices/{id}/terminate", device), owner));
        assertFalse(devices.findById(device).orElseThrow().isActive());
        assertEquals(403, status(post("/api/devices/{id}/reinstate", device), owner));
        assertEquals(403, status(post("/api/stores/{id}/unbind-all-devices", store.getId()), owner));

        assertEquals(200, status(post("/api/devices/{id}/reinstate", device), newCaller("SYSTEM_ADMIN")));
    }

    @Test
    void aCashierAndAnAccountantCannotStopADevice() throws Exception {
        long device = deviceIn(fixtures().store("Infra staff"));
        assertEquals(403, status(post("/api/devices/{id}/terminate", device), newCaller("CASHIER")));
        assertEquals(403, status(post("/api/devices/{id}/terminate", device), newCaller("ACCOUNTANT")));
    }

    @Test
    void theRolesAccessEndpointTellsAnEditorWhatItMayNotTouch() throws Exception {
        List<String> locked = JsonPath.read(mockMvc.perform(get("/api/roles/access").with(newCaller("OWNER"))).andReturn().getResponse().getContentAsString(),
                "$.lockedPermissions");
        assertEquals(new TreeSet<>(InfrastructurePermissions.ALL), new TreeSet<>(locked));
        assertFalse(locked.contains("DEVICE_TERMINATE"), "an owner may hand this one out");

        List<String> none = JsonPath.read(mockMvc.perform(get("/api/roles/access").with(newCaller("SYSTEM_ADMIN"))).andReturn().getResponse().getContentAsString(),
                "$.lockedPermissions");
        assertTrue(none.isEmpty());
    }

    @Test
    void anOwnerMayEditARoleThatHoldsLockedPermissionsAsLongAsTheyStayTheSame() throws Exception {
        long adminRole = jdbc.queryForObject("select id from roles where name = 'SYSTEM_ADMIN'", Long.class);
        List<String> same = new ArrayList<>(held("SYSTEM_ADMIN"));
        same.remove("CATALOG_UNITS_VIEW");
        assertEquals(200, status(json(put("/api/roles/" + adminRole + "/permissions"), "{\"permissions\":[\"" + String.join("\",\"", same) + "\"]}"), newCaller("OWNER")));
    }

    @Test
    void theOwnersRuntimeWideningLeavesTheInfrastructurePermissionsOut() throws Exception {
        String owner = email("OWNER");
        account("OWNER", owner);
        Set<String> permissions = authorityService.snapshot(owner).permissions();
        InfrastructurePermissions.ALL.forEach(p -> assertFalse(permissions.contains(p), p));
        assertTrue(permissions.containsAll(List.of("SYSTEM_GLOBAL_ACCESS", "ROLES_CREATE", "ROLES_GRANT_ALL", "SHIFTS_REGISTERS_VIEW")));
    }

    @Test
    void onlySystemAdminCreatesStoresAndRegisters() throws Exception {
        long store = storeId();
        String register = "{\"storeId\":" + store + ",\"code\":\"R-" + UUID.randomUUID().toString().substring(0, 6) + "\",\"name\":\"Till\"}";
        for (String role : List.of("OWNER", "MANAGER", "ACCOUNTANT", "CASHIER")) {
            RequestPostProcessor caller = newCaller(role);
            assertEquals(403, status(createStore(), caller), role + " creates a store");
            assertEquals(403, status(json(post("/api/registers"), register), caller), role + " creates a register");
            assertEquals(403, status(post("/api/devices/enrollment-codes"), caller), role + " enrolls a device");
        }
        RequestPostProcessor admin = newCaller("SYSTEM_ADMIN");
        assertEquals(200, status(createStore(), admin));
        assertEquals(200, status(json(post("/api/registers"), register), admin));
        assertEquals(200, status(post("/api/devices/enrollment-codes"), admin));
    }

    @Test
    void theOwnerStillReadsStoresAndRunsTheBusiness() throws Exception {
        RequestPostProcessor owner = newCaller("OWNER");
        assertEquals(200, status(get("/api/stores"), owner));
        assertEquals(200, status(get("/api/registers"), owner));
        assertEquals(200, status(get("/api/devices"), owner));
    }

    @Test
    void anAdminGrantsAnInfrastructurePermissionToAnOwnerPersonally() throws Exception {
        String ownerEmail = email("OWNER");
        long ownerId = account("OWNER", ownerEmail);
        assertEquals(403, status(createStore(), as("OWNER", ownerEmail)));

        assertEquals(200, status(json(put("/api/users/" + ownerId + "/permissions"), "{\"permissions\":[\"STORE_MANAGE\"],\"reason\":\"owner runs IT\"}"),
                newCaller("SYSTEM_ADMIN")));

        assertEquals(200, status(createStore(), as("OWNER", ownerEmail)), "the grant reaches the guard through the widening");
        assertEquals(403, status(post("/api/devices/enrollment-codes"), as("OWNER", ownerEmail)), "only what was granted");
    }

    @Test
    void anOwnerCannotGiveInfrastructurePermissionsToAnyone() throws Exception {
        String ownerEmail = email("OWNER");
        long ownerId = account("OWNER", ownerEmail);
        long otherOwnerId = account("OWNER", email("OWNER"));
        long managerId = account("MANAGER", email("MANAGER"));
        RequestPostProcessor owner = as("OWNER", ownerEmail);
        String grant = "{\"permissions\":[\"STORE_MANAGE\"]}";

        assertEquals(403, status(json(put("/api/users/" + ownerId + "/permissions"), grant), owner), "to themselves");
        assertEquals(403, status(json(put("/api/users/" + otherOwnerId + "/permissions"), grant), owner), "to another owner");
        assertEquals(403, status(json(put("/api/users/" + managerId + "/permissions"), grant), owner), "to a user");

        long managerRole = jdbc.queryForObject("select id from roles where name = 'MANAGER'", Long.class);
        List<String> widened = new ArrayList<>(held("MANAGER"));
        widened.add("STORE_MANAGE");
        String body = "{\"permissions\":[\"" + String.join("\",\"", widened) + "\"]}";
        assertEquals(403, status(json(put("/api/roles/" + managerRole + "/permissions"), body), owner), "to a role");
        assertEquals(403, status(json(post("/api/roles"), "{\"name\":\"IT_" + UUID.randomUUID().toString().substring(0, 6) + "\",\"permissions\":[\"STORE_MANAGE\"]}"), owner),
                "to a new role");
    }

    @Test
    void grantAllByAnOwnerIsEverythingButTheInfrastructurePermissions() throws Exception {
        long managerRole = jdbc.queryForObject("select id from roles where name = 'MANAGER'", Long.class);
        assertEquals(200, status(put("/api/roles/" + managerRole + "/permissions/grant-all"), newCaller("OWNER")));
        entityManager.flush(); // the role is saved through JPA and read here with SQL
        InfrastructurePermissions.ALL.forEach(p -> assertFalse(held("MANAGER").contains(p), p));
        assertTrue(held("MANAGER").contains("SETTINGS_TAX_MANAGE"));
    }

    @Test
    void anOwnerStillAppointsASystemAdministrator() throws Exception {
        long userId = account("CASHIER", email("CASHIER"));
        assertEquals(200, status(json(put("/api/users/" + userId + "/roles"), "{\"roles\":[\"SYSTEM_ADMIN\"]}"), newCaller("OWNER")),
                "a shop that loses its administrator must not be locked out");
    }

    /** A fresh install has one store, no register, and its seeded administrator disabled (V171): this is the only way a new shop can start. */
    @Test
    void aNewShopStarts_theOwnerCreatesAnAdministratorAccount_andThatAccountCreatesTheRegister() throws Exception {
        long store = storeId();
        String adminEmail = email("SYSTEM_ADMIN");
        assertEquals(200, status(json(post("/api/users"),
                "{\"email\":\"%s\",\"fullName\":\"IT\",\"password\":\"Passw0rd!Strong1\",\"roles\":[\"SYSTEM_ADMIN\"]}".formatted(adminEmail)), newCaller("OWNER")));
        entityManager.flush();

        String register = "{\"storeId\":" + store + ",\"code\":\"R-" + UUID.randomUUID().toString().substring(0, 6) + "\",\"name\":\"Till\"}";
        assertEquals(200, status(json(post("/api/registers"), register), as("SYSTEM_ADMIN", adminEmail)));
    }

    @Test
    void aSystemAdminReachesAnOwnerOnlyThroughPerUserPermissions() throws Exception {
        long ownerId = account("OWNER", email("OWNER"));
        RequestPostProcessor admin = newCaller("SYSTEM_ADMIN");
        assertEquals(403, status(json(put("/api/users/" + ownerId + "/roles"), "{\"roles\":[\"CASHIER\"]}"), admin));
        assertEquals(403, status(json(put("/api/users/" + ownerId + "/status"), "{\"active\":false}"), admin));
    }

    @Test
    void theOtherSeededRolesStayInTheirLane() {
        Set<String> accountant = held("ACCOUNTANT");
        assertTrue(accountant.contains("INV_PURCHASES_VIEW"));
        assertTrue(accountant.containsAll(List.of("FINANCE_EXPENSES_VIEW", "REPORTS_SALES_VIEW", "CUSTOMERS_CREDIT_VIEW")));
        for (String gone : List.of("HR_EMPLOYEES_VIEW", "HR_EMPLOYEES_SALARY_VIEW", "EMPLOYEE_VIEW", "CUSTOMERS_LOYALTY_VIEW", "CUSTOMERS_REWARDS_VIEW")) {
            assertFalse(accountant.contains(gone), gone);
        }
        assertTrue(accountant.stream().noneMatch(p -> p.startsWith("CATALOG_") || p.startsWith("SETTINGS_") || p.startsWith("USERS_") || p.startsWith("ROLES_")
                || p.startsWith("DINING_") || p.startsWith("POS_REGISTER_")), accountant.toString());

        Set<String> cashier = held("CASHIER");
        assertTrue(cashier.containsAll(List.of("POS_REGISTER_SELL", "POS_REGISTER_PAY", "SHIFTS_CURRENT_OPEN")));
        assertTrue(cashier.stream().noneMatch(p -> p.startsWith("CATALOG_") || p.startsWith("SETTINGS_") || p.startsWith("USERS_") || p.startsWith("ROLES_")
                || p.startsWith("HR_") || p.startsWith("FINANCE_") || p.startsWith("REPORTS_") || p.startsWith("INV_")), cashier.toString());

        Set<String> manager = held("MANAGER");
        assertTrue(manager.containsAll(List.of("SETTINGS_STORE_MANAGE", "SETTINGS_LIMITS_MANAGE", "SHIFTS_REGISTERS_VIEW", "USERS_CREATE")));
        for (String gone : List.of("SETTINGS_COMPANY_DEFAULTS_MANAGE", "SETTINGS_COMPANY_MANAGE", "SETTINGS_GENERAL_MANAGE", "SETTINGS_TAX_MANAGE",
                "SETTINGS_PRINTERS_MANAGE", "SETTINGS_PAYMENT_METHODS_MANAGE", "SETTINGS_CURRENCIES_MANAGE", "SETTINGS_CURRENCIES_RATE_MANAGE",
                "SYSTEM_GLOBAL_ACCESS", "ROLES_CREATE", "ROLES_GRANT_ALL", "ROLES_PERMISSIONS_EDIT")) {
            assertFalse(manager.contains(gone), gone);
        }
    }
}
