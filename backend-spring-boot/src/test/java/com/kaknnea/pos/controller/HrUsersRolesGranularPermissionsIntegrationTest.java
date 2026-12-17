package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.security.RoleConstants;
import java.math.BigDecimal;
import java.util.Arrays;
import java.util.List;
import java.util.Set;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * Employees, Users and Roles, the granular permissions (V198): every guard accepts the new permission OR its legacy equivalents and nothing else; the
 * salary is scrubbed from every employee response unless the caller holds HR_EMPLOYEES_SALARY_VIEW (or EMPLOYEE_VIEW / EMPLOYEE_MANAGE); and "Top
 * Management" for user stores and role templates is a PERMISSION plus the all-stores scope - no role name. Mock users hold ONLY the listed
 * authorities.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class HrUsersRolesGranularPermissionsIntegrationTest {

    private static final String JSON = MediaType.APPLICATION_JSON_VALUE;

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private StoreRepository stores;

    private Phase1Fixtures fx;
    private Store storeA;
    private User everywhere; // a member of every store that exists: "may use every store"
    private User onlyA;      // a member of one store of several: a branch manager

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        storeA = fx.store("Hr A");
        fx.store("Hr B");
        List<Store> all = stores.findAll();
        everywhere = fx.member("hrEverywhere", all.toArray(new Store[0]));
        onlyA = fx.member("hrOnlyA", storeA);
    }

    private static RequestPostProcessor as(User u, String... authorities) {
        return user(u.getEmail()).authorities(Arrays.stream(authorities).map(SimpleGrantedAuthority::new).toList());
    }

    private static RequestPostProcessor perms(User u, String... permissions) {
        // exactly these permissions: the legacy names are no fallback any more (RBAC purge 11.3), so a principal is not expanded the way a migrated user is
        return as(u, java.util.stream.Stream.concat(Arrays.stream(permissions).map(p -> "PERM_" + p), java.util.stream.Stream.of("TEST_NO_LEGACY_EXPANSION")).toArray(String[]::new));
    }

    /** The legacy permissions the sets below still list as "allowed" (written before the purge): they are refused now. */
    private static final java.util.Set<String> PURGED = java.util.Set.of("POS_SALE", "REPORTS_VIEW", "SETTINGS_MANAGE", "SHIFT_MANAGE", "CUSTOMER_MANAGE", "CUSTOMER_VIEW", "CUSTOMER_CREDIT_MANAGE", "LOYALTY_MANAGE",
            "EMPLOYEE_MANAGE", "EMPLOYEE_VIEW", "USERS_MANAGE", "ROLE_MANAGE", "EXPENSE_MANAGE", "EXPENSE_VIEW", "EXPENSE_APPROVE", "TABLE_MANAGE", "KITCHEN_OPERATE",
            "RESERVATION_MANAGE", "DINING_SESSION_MANAGE", "PAYMENT_PROCESS", "INVENTORY_MANAGE", "PURCHASE_MANAGE");

    private int status(MockHttpServletRequestBuilder request, RequestPostProcessor who, String body) throws Exception {
        if (body != null) {
            request.contentType(JSON).content(body);
        }
        return mockMvc.perform(request.with(who)).andReturn().getResponse().getStatus();
    }

    private String body(MockHttpServletRequestBuilder request, RequestPostProcessor who, String body) throws Exception {
        if (body != null) {
            request.contentType(JSON).content(body);
        }
        var response = mockMvc.perform(request.with(who)).andReturn().getResponse();
        assertEquals(200, response.getStatus(), response.getContentAsString());
        return response.getContentAsString();
    }

    private void allowed(int status, String what) {
        assertTrue(status != 403 && status != 401, what + " should be allowed but was " + status);
    }

    private void denied(int status, String what) {
        assertEquals(403, status, what);
    }

    /** Every set in {@code allowed} opens the call, every set in {@code denied} gets a 403. */
    private void check(String what, MockHttpServletRequestBuilder request, String body, List<String> allowed, List<String> denied) throws Exception {
        for (String permission : allowed) {
            if (PURGED.contains(permission)) {
                denied(status(request, perms(onlyA, permission), body), what + " with the purged " + permission);
            } else {
                allowed(status(request, perms(onlyA, permission), body), what + " with " + permission);
            }
        }
        for (String permission : denied) {
            denied(status(request, perms(onlyA, permission), body), what + " with " + permission);
        }
        denied(status(request, perms(onlyA), body), what + " with no permission");
    }

    /** A caller without SYSTEM_GLOBAL_ACCESS must name the store (12.1): these callers belong to several, so the body says which. */
    private String employeeJson(String name, String salary) {
        return "{\"fullName\":\"" + name + "\",\"baseSalary\":" + salary + ",\"payType\":\"MONTHLY\",\"status\":\"ACTIVE\",\"storeId\":" + storeA.getId() + "}";
    }

    private long createEmployee(String name, String salary) throws Exception {
        String json = body(post("/api/employees"), perms(everywhere, "HR_EMPLOYEES_CREATE", "HR_EMPLOYEES_SALARY_VIEW"), employeeJson(name, salary));
        return ((Number) JsonPath.read(json, "$.id")).longValue();
    }

    private BigDecimal storedSalary(long id) {
        return jdbc.queryForObject("select base_salary from employees where id = ?", BigDecimal.class, id);
    }

    // ── the safety rules' role names live in one place ──────────────────

    @Test
    void theProtectedRoleNamesAreOneSharedConstant() {
        assertEquals(Set.of("OWNER", "SYSTEM_ADMIN"), RoleConstants.PROTECTED_ROLES);
        assertEquals(Set.of("OWNER"), RoleConstants.LOCKED_ROLES);
    }

    @Test
    void aNonOwnerStillCannotCreateAnOwnerOrSystemAdminAccount() throws Exception {
        String create = "{\"email\":\"sa-%d@hr.test\",\"fullName\":\"X\",\"password\":\"Passw0rd!\",\"roles\":[\"SYSTEM_ADMIN\"]}";
        denied(status(post("/api/users"), perms(everywhere, "USERS_CREATE"), String.format(create, 1)), "USERS_CREATE gives no SYSTEM_ADMIN account");
        denied(status(post("/api/users"), perms(everywhere, "USERS_MANAGE"), String.format(create, 2)), "USERS_MANAGE gives no SYSTEM_ADMIN account");
        assertEquals(0, jdbc.queryForObject("select count(*) from users where email like 'sa-%@hr.test'", Integer.class));
    }

    // ── employees: the guards ───────────────────────────────────────────

    @Test
    void employeeReadsAcceptTheViewPermissionOrTheLegacyOnes() throws Exception {
        List<String> allowed = List.of("HR_EMPLOYEES_VIEW", "EMPLOYEE_VIEW", "EMPLOYEE_MANAGE");
        List<String> denied = List.of("HR_EMPLOYEES_CREATE", "HR_EMPLOYEES_EDIT", "HR_EMPLOYEES_DELETE", "HR_EMPLOYEES_SALARY_VIEW", "HR_POSITIONS_MANAGE",
                "USERS_VIEW", "USERS_MANAGE", "PAYROLL_VIEW");
        check("list employees", get("/api/employees"), null, allowed, denied);
        check("one employee", get("/api/employees/999999"), null, allowed, denied);
        check("employee profile", get("/api/employees/999999/profile"), null, allowed, denied);
        check("employee master data", get("/api/employees/master-data/position"), null, allowed, denied);
    }

    @Test
    void employeeWritesEachNeedTheirOwnPermissionOrEmployeeManage() throws Exception {
        String json = employeeJson("Guard", "10");
        check("create employee", post("/api/employees"), json, List.of("HR_EMPLOYEES_CREATE", "EMPLOYEE_MANAGE"),
                List.of("HR_EMPLOYEES_VIEW", "HR_EMPLOYEES_EDIT", "HR_EMPLOYEES_DELETE", "HR_EMPLOYEES_SALARY_VIEW", "EMPLOYEE_VIEW", "USERS_MANAGE"));
        check("edit employee", put("/api/employees/999999"), json, List.of("HR_EMPLOYEES_EDIT", "EMPLOYEE_MANAGE"),
                List.of("HR_EMPLOYEES_VIEW", "HR_EMPLOYEES_CREATE", "HR_EMPLOYEES_DELETE", "EMPLOYEE_VIEW", "USERS_MANAGE"));
        check("employee status", put("/api/employees/999999/status"), "{\"status\":\"INACTIVE\"}", List.of("HR_EMPLOYEES_EDIT", "EMPLOYEE_MANAGE"),
                List.of("HR_EMPLOYEES_VIEW", "HR_EMPLOYEES_CREATE", "HR_EMPLOYEES_DELETE", "EMPLOYEE_VIEW"));
        check("delete employee", delete("/api/employees/999999"), null, List.of("HR_EMPLOYEES_DELETE", "EMPLOYEE_MANAGE"),
                List.of("HR_EMPLOYEES_VIEW", "HR_EMPLOYEES_CREATE", "HR_EMPLOYEES_EDIT", "EMPLOYEE_VIEW", "USERS_MANAGE"));
        check("add a position value", post("/api/employees/master-data/position"), "{\"value\":\"Cook\"}",
                List.of("HR_EMPLOYEES_CREATE", "HR_EMPLOYEES_EDIT", "EMPLOYEE_MANAGE"), List.of("HR_EMPLOYEES_VIEW", "HR_EMPLOYEES_DELETE", "EMPLOYEE_VIEW"));
    }

    @Test
    void expenseClaimsAndAdvancesAreReadWithTheEmployeeView() throws Exception {
        // no permissions of their own yet (RBAC purge 11.3): the employee view reads them, the legacy EMPLOYEE_VIEW / EMPLOYEE_MANAGE no longer do
        check("employee claims", get("/api/employee-expenses"), null, List.of("HR_EMPLOYEES_VIEW"), List.of("EMPLOYEE_VIEW", "EMPLOYEE_MANAGE", "HR_EMPLOYEES_CREATE"));
        check("employee advances", get("/api/employee-advances"), null, List.of("HR_EMPLOYEES_VIEW"), List.of("EMPLOYEE_VIEW", "EMPLOYEE_MANAGE", "HR_EMPLOYEES_EDIT"));
    }

    @Test
    void positionsAndDepartmentsAreReadByTheEmployeeViewAndWrittenByTheirOwnRight() throws Exception {
        List<String> read = List.of("HR_EMPLOYEES_VIEW", "EMPLOYEE_VIEW", "EMPLOYEE_MANAGE", "SETTINGS_MANAGE", "USERS_MANAGE");
        check("list positions", get("/api/positions"), null, withExtra(read, "HR_POSITIONS_MANAGE"),
                List.of("HR_EMPLOYEES_CREATE", "HR_EMPLOYEES_EDIT", "HR_DEPARTMENTS_MANAGE", "USERS_VIEW", "ROLES_VIEW"));
        check("list departments", get("/api/departments"), null, withExtra(read, "HR_DEPARTMENTS_MANAGE"),
                List.of("HR_EMPLOYEES_CREATE", "HR_EMPLOYEES_EDIT", "HR_POSITIONS_MANAGE", "USERS_VIEW", "ROLES_VIEW"));
        // each write has its own right; SETTINGS_MANAGE and USERS_MANAGE (V198 maps USERS_MANAGE onto both rights) keep working
        check("add a position", post("/api/positions"), "{\"title\":\"Cook\"}", List.of("HR_POSITIONS_MANAGE", "SETTINGS_MANAGE", "USERS_MANAGE"),
                List.of("HR_DEPARTMENTS_MANAGE", "HR_EMPLOYEES_VIEW", "HR_EMPLOYEES_CREATE", "EMPLOYEE_MANAGE", "EMPLOYEE_VIEW"));
        check("add a department", post("/api/departments"), "{\"name\":\"Kitchen\"}", List.of("HR_DEPARTMENTS_MANAGE", "SETTINGS_MANAGE", "USERS_MANAGE"),
                List.of("HR_POSITIONS_MANAGE", "HR_EMPLOYEES_VIEW", "HR_EMPLOYEES_CREATE", "EMPLOYEE_MANAGE", "EMPLOYEE_VIEW"));
    }

    private static List<String> withExtra(List<String> base, String extra) {
        return java.util.stream.Stream.concat(base.stream(), java.util.stream.Stream.of(extra)).toList();
    }

    // ── the salary field ────────────────────────────────────────────────

    @Test
    void theSalaryIsScrubbedFromEveryEmployeeResponseUnlessTheSalaryRightIsHeld() throws Exception {
        long id = createEmployee("Salaried", "1234.50");
        assertEquals(0, new BigDecimal("1234.50").compareTo(storedSalary(id)));
        String path = "/api/employees/" + id;

        // allowed to see it: the salary right (the legacy EMPLOYEE_VIEW / EMPLOYEE_MANAGE that always showed it were purged in 11.3)
        for (String permission : List.of("HR_EMPLOYEES_SALARY_VIEW")) {
            RequestPostProcessor who = perms(everywhere, "HR_EMPLOYEES_VIEW", permission);
            assertEquals(1234.5, ((Number) JsonPath.read(body(get(path), who, null), "$.baseSalary")).doubleValue(), 0.001, permission);
            assertEquals(1234.5, ((Number) ((List<?>) JsonPath.read(body(get("/api/employees"), who, null), "$[?(@.id==" + id + ")].baseSalary")).get(0)).doubleValue(), 0.001, permission);
            assertEquals(1234.5, ((Number) JsonPath.read(body(get(path + "/profile"), who, null), "$.employee.baseSalary")).doubleValue(), 0.001, permission);
        }

        // the view alone: the rest of the employee is there, the salary is not
        RequestPostProcessor viewOnly = perms(everywhere, "HR_EMPLOYEES_VIEW");
        String one = body(get(path), viewOnly, null);
        assertEquals("Salaried", JsonPath.read(one, "$.fullName"));
        assertNull(JsonPath.<Object>read(one, "$.baseSalary"), "get one");
        String list = body(get("/api/employees"), viewOnly, null);
        assertNull(((List<?>) JsonPath.read(list, "$[?(@.id==" + id + ")].baseSalary")).get(0), "list");
        String profile = body(get(path + "/profile"), viewOnly, null);
        assertNull(JsonPath.<Object>read(profile, "$.employee.baseSalary"), "profile");
        assertNull(JsonPath.<Object>read(profile, "$.currentMonthPayroll"), "the payroll figure is the salary seen another way");
        assertEquals(0, ((List<?>) JsonPath.read(profile, "$.payrollLines")).size());
        assertTrue(!one.contains("1234"), "the figure appears nowhere in the response");
        assertTrue(!list.contains("1234") && !profile.contains("1234"));
    }

    @Test
    void changingTheStatusOrTheEmployeeWithoutTheSalaryRightNeitherShowsNorTouchesTheSalary() throws Exception {
        long id = createEmployee("Untouched", "800");
        String path = "/api/employees/" + id;
        RequestPostProcessor editor = perms(everywhere, "HR_EMPLOYEES_VIEW", "HR_EMPLOYEES_EDIT");

        String statusResponse = body(put(path + "/status"), editor, "{\"status\":\"INACTIVE\"}");
        assertEquals("INACTIVE", JsonPath.read(statusResponse, "$.status"));
        assertNull(JsonPath.<Object>read(statusResponse, "$.baseSalary"));

        // the form sent back what it was shown - no salary, so 0 - and the stored salary stays
        String edited = body(put(path), editor, employeeJson("Renamed", "0"));
        assertEquals("Renamed", JsonPath.read(edited, "$.fullName"));
        assertNull(JsonPath.<Object>read(edited, "$.baseSalary"));
        assertEquals(0, new BigDecimal("800").compareTo(storedSalary(id)), "an edit without the salary right keeps the stored salary");
        // even a figure typed in is ignored
        body(put(path), editor, employeeJson("Renamed again", "999999"));
        assertEquals(0, new BigDecimal("800").compareTo(storedSalary(id)));

        // with the right, the salary is changed
        body(put(path), perms(everywhere, "HR_EMPLOYEES_EDIT", "HR_EMPLOYEES_SALARY_VIEW"), employeeJson("Renamed again", "900"));
        assertEquals(0, new BigDecimal("900").compareTo(storedSalary(id)));
        // ... and the purged EMPLOYEE_VIEW / EMPLOYEE_MANAGE no longer show it
        assertNull(JsonPath.<Object>read(body(get(path), perms(everywhere, "HR_EMPLOYEES_VIEW", "EMPLOYEE_VIEW", "EMPLOYEE_MANAGE"), null), "$.baseSalary"));
    }

    @Test
    void anEmployeeCreatedWithoutTheSalaryRightStartsAtZero() throws Exception {
        String created = body(post("/api/employees"), perms(everywhere, "HR_EMPLOYEES_CREATE"), employeeJson("No salary right", "5000"));
        assertNull(JsonPath.<Object>read(created, "$.baseSalary"));
        long id = ((Number) JsonPath.read(created, "$.id")).longValue();
        assertEquals(0, BigDecimal.ZERO.compareTo(storedSalary(id)), "a salary the creator cannot see is not stored");
        assertNotNull(id);
    }

    // ── user accounts: the guards ───────────────────────────────────────

    @Test
    void theUserListAcceptsTheViewPermissionTheLegacyOnesAndThePurchasingOnes() throws Exception {
        check("list users", get("/api/users"), null,
                List.of("USERS_VIEW", "USERS_MANAGE", "INV_PURCHASES_VIEW", "INV_SUPPLIERS_VIEW", "PURCHASE_MANAGE"),
                // SUPPLIER_MANAGE was retired (V206): the bare name no longer reads the user list
                List.of("USERS_CREATE", "USERS_ROLE_ASSIGN", "HR_EMPLOYEES_VIEW", "ROLES_VIEW", "ROLE_MANAGE", "INV_PURCHASES_CREATE", "SUPPLIER_MANAGE"));
    }

    @Test
    void userWritesEachNeedTheirOwnPermissionOrUsersManage() throws Exception {
        check("create user", post("/api/users"), "{\"email\":\"u-guard@hr.test\",\"fullName\":\"U\",\"password\":\"Passw0rd!\"}",
                List.of("USERS_CREATE", "USERS_MANAGE"), List.of("USERS_VIEW", "USERS_STATUS_MANAGE", "USERS_ROLE_ASSIGN", "USERS_PERMISSIONS_MANAGE", "ROLE_MANAGE"));
        check("enable / disable user", put("/api/users/999999/status"), "{\"active\":true}", List.of("USERS_STATUS_MANAGE", "USERS_MANAGE"),
                List.of("USERS_VIEW", "USERS_CREATE", "USERS_PERMISSIONS_MANAGE", "USERS_ROLE_ASSIGN"));
        check("user permissions (read)", get("/api/users/999999/permissions"), null, List.of("USERS_PERMISSIONS_MANAGE", "USERS_MANAGE"),
                List.of("USERS_VIEW", "USERS_CREATE", "USERS_ROLE_ASSIGN", "USERS_STATUS_MANAGE"));
        check("user permissions (write)", put("/api/users/999999/permissions"), "{\"permissions\":[]}", List.of("USERS_PERMISSIONS_MANAGE", "USERS_MANAGE"),
                List.of("USERS_VIEW", "USERS_CREATE", "USERS_ROLE_ASSIGN", "USERS_STATUS_MANAGE"));
        check("the role picker", get("/api/users/assignable-roles"), null, List.of("USERS_CREATE", "USERS_ROLE_ASSIGN", "USERS_MANAGE"),
                List.of("USERS_VIEW", "USERS_STATUS_MANAGE", "ROLE_MANAGE", "ROLES_VIEW"));
    }

    @Test
    void changingARolesNeedsTheAssignRightOrBothLegacyPermissions() throws Exception {
        String change = "{\"roles\":[\"CASHIER\"]}";
        MockHttpServletRequestBuilder request = put("/api/users/999999/roles");
        allowed(status(request, perms(onlyA, "USERS_ROLE_ASSIGN"), change), "USERS_ROLE_ASSIGN");
        for (String[] set : new String[][] {{"USERS_MANAGE", "ROLE_MANAGE"}, {"USERS_MANAGE"}, {"ROLE_MANAGE"}, {"USERS_CREATE", "USERS_STATUS_MANAGE"}, {"ROLES_PERMISSIONS_EDIT"}, {"USERS_VIEW", "ROLES_VIEW"}}) {
            denied(status(request, perms(onlyA, set), change), "change role with " + Arrays.toString(set));
        }
    }

    // ── roles and the catalogue: the guards ─────────────────────────────

    private long roleId(String name) {
        return jdbc.queryForObject("select id from roles where name = ?", Long.class, name);
    }

    @Test
    void roleReadsAndTheCatalogueAcceptTheirPermissionOrRoleManage() throws Exception {
        long cashier = roleId("CASHIER");
        check("list roles", get("/api/roles"), null, List.of("ROLES_VIEW", "ROLE_MANAGE"),
                List.of("ROLES_PERMISSIONS_EDIT", "ROLES_AUDIT_VIEW", "ROLES_CATALOG_VIEW", "ROLES_GRANT_ALL", "USERS_MANAGE"));
        check("what the caller may do about roles", get("/api/roles/access"), null, List.of("ROLES_VIEW", "ROLE_MANAGE"),
                List.of("ROLES_PERMISSIONS_EDIT", "ROLES_AUDIT_VIEW", "ROLES_CATALOG_VIEW", "USERS_MANAGE"));
        check("a role's permissions", get("/api/roles/" + cashier + "/permissions"), null, List.of("ROLES_VIEW", "ROLES_PERMISSIONS_EDIT", "ROLE_MANAGE"),
                List.of("ROLES_AUDIT_VIEW", "ROLES_CATALOG_VIEW", "ROLES_GRANT_ALL", "USERS_MANAGE"));
        check("role audit", get("/api/roles/audit"), null, List.of("ROLES_AUDIT_VIEW", "ROLE_MANAGE"),
                List.of("ROLES_VIEW", "ROLES_PERMISSIONS_EDIT", "ROLES_CATALOG_VIEW", "USERS_MANAGE"));
        check("permission catalogue", get("/api/permissions"), null, List.of("ROLES_CATALOG_VIEW", "ROLES_PERMISSIONS_EDIT", "ROLE_MANAGE"),
                List.of("ROLES_VIEW", "ROLES_AUDIT_VIEW", "ROLES_GRANT_ALL", "USERS_MANAGE"));
    }

    @Test
    void editingARoleAndGrantAllNeedTheirOwnRightOrRoleManage() throws Exception {
        long role = tmpRole();
        String none = "{\"permissions\":[]}";
        // a caller who may use every store: the permission decides
        for (String permission : List.of("ROLES_PERMISSIONS_EDIT")) {
            allowed(status(put("/api/roles/" + role + "/permissions"), perms(everywhere, permission), none), "edit a role with " + permission);
        }
        for (String permission : List.of("ROLES_VIEW", "ROLES_GRANT_ALL", "ROLES_CATALOG_VIEW", "ROLES_AUDIT_VIEW", "USERS_MANAGE", "ROLE_MANAGE")) {
            denied(status(put("/api/roles/" + role + "/permissions"), perms(everywhere, permission), none), "edit a role with " + permission);
        }
        // grant-all: its own right (the call then reaches the delegation rule: a non-king cannot hand out what they do not hold)
        for (String permission : List.of("ROLES_GRANT_ALL")) {
            var response = mockMvc.perform(put("/api/roles/" + role + "/permissions/grant-all").with(perms(everywhere, permission))).andReturn().getResponse();
            assertEquals(403, response.getStatus());
            assertTrue(response.getContentAsString().contains("cannot grant permissions you do not possess"), permission + ": " + response.getContentAsString());
        }
        for (String permission : List.of("ROLES_PERMISSIONS_EDIT", "ROLES_VIEW", "ROLE_MANAGE")) {
            var response = mockMvc.perform(put("/api/roles/" + role + "/permissions/grant-all").with(perms(everywhere, permission))).andReturn().getResponse();
            assertEquals(403, response.getStatus());
            assertTrue(!response.getContentAsString().contains("cannot grant permissions you do not possess"), permission + " is stopped at the guard");
        }
        // an owner may
        assertEquals(200, status(put("/api/roles/" + role + "/permissions/grant-all"), as(everywhere, "ROLE_OWNER"), null));
    }

    private long tmpRole() {
        jdbc.update("insert into roles (name, description, active) values ('TMP_HRT_ROLE', 't', true)");
        return roleId("TMP_HRT_ROLE");
    }

    // ── Top Management is a permission AND the all-stores scope - no role name ──

    @Test
    void editingARoleTemplateNeedsThePermissionAndTheAllStoresScope_notARoleName() throws Exception {
        long role = tmpRole();
        String none = "{\"permissions\":[]}";
        var path = "/api/roles/" + role + "/permissions";
        assertEquals(200, status(put(path), perms(everywhere, "ROLES_PERMISSIONS_EDIT"), none), "permission + every store");
        assertEquals(403, status(put(path), perms(everywhere, "ROLE_MANAGE"), none), "the legacy permission is no fallback any more, even with every store");

        var branch = mockMvc.perform(put(path).contentType(JSON).content(none).with(perms(onlyA, "ROLES_PERMISSIONS_EDIT"))).andReturn().getResponse();
        assertEquals(403, branch.getStatus());
        assertTrue(branch.getContentAsString().contains("Only Top Management"), "the permission without the scope is refused for being short of the scope: " + branch.getContentAsString());
        assertEquals(403, status(put(path), perms(onlyA, "ROLE_MANAGE"), none));

        // a role name opens nothing: SYSTEM_ADMIN without the permission is refused, with the permission but without every store it is refused too
        assertEquals(403, status(put(path), as(everywhere, "ROLE_SYSTEM_ADMIN"), none), "the role name alone");
        assertEquals(403, status(put(path), as(onlyA, "ROLE_SYSTEM_ADMIN", "PERM_ROLES_PERMISSIONS_EDIT"), none), "the role name does not stand in for the scope");
        assertEquals(200, status(put(path), as(everywhere, "ROLE_SYSTEM_ADMIN", "PERM_ROLES_PERMISSIONS_EDIT"), none), "the permission and the scope");
    }

    @Test
    void theEditableRolesListFollowsTheSamePermissionAndScopeRule() throws Exception {
        tmpRole();
        List<String> editable = JsonPath.read(body(get("/api/roles/access"), perms(everywhere, "ROLES_VIEW", "ROLES_PERMISSIONS_EDIT"), null), "$.editable");
        assertTrue(editable.contains("TMP_HRT_ROLE"), editable.toString());
        assertTrue(!editable.contains("OWNER"), "the OWNER role is never editable");
        assertTrue(!editable.contains("SYSTEM_ADMIN"), "only an owner edits SYSTEM_ADMIN");
        for (RequestPostProcessor who : List.of(perms(everywhere, "ROLES_VIEW"), perms(onlyA, "ROLES_VIEW", "ROLES_PERMISSIONS_EDIT"),
                as(everywhere, "ROLE_SYSTEM_ADMIN", "PERM_ROLES_VIEW"))) {
            List<String> none = JsonPath.read(body(get("/api/roles/access"), who, null), "$.editable");
            assertEquals(List.of(), none);
        }
        List<String> owner = JsonPath.read(body(get("/api/roles/access"), as(everywhere, "ROLE_OWNER"), null), "$.editable");
        assertTrue(owner.contains("TMP_HRT_ROLE") && owner.contains("SYSTEM_ADMIN"), owner.toString());
    }

    @Test
    void aUsersStoresAreManagedByThePermissionAndTheAllStoresScope_notARoleName() throws Exception {
        User target = fx.user("hrTarget");
        String one = "/api/users/" + target.getId() + "/stores/" + storeA.getId();
        String all = "/api/users/" + target.getId() + "/stores";

        assertEquals(403, status(put(one), perms(everywhere, "USERS_MANAGE"), null), "the legacy USERS_MANAGE is no fallback any more");
        for (String permission : List.of("USERS_STORES_MANAGE")) {
            RequestPostProcessor who = perms(everywhere, permission);
            assertEquals(200, status(put(one), who, null), permission);
            assertEquals(200, status(get(all), who, null), permission);
            assertEquals(200, status(delete(one), who, null), permission);
        }
        // the guard: another user right does not open the memberships
        for (String permission : List.of("USERS_VIEW", "USERS_CREATE", "USERS_PERMISSIONS_MANAGE", "USERS_STATUS_MANAGE", "ROLES_VIEW")) {
            assertEquals(403, status(put(one), perms(everywhere, permission), null), permission);
            assertEquals(403, status(get(all), perms(everywhere, permission), null), permission);
        }
        // a branch manager holds the permission but not the scope
        var branch = mockMvc.perform(put(one).with(perms(onlyA, "USERS_STORES_MANAGE"))).andReturn().getResponse();
        assertEquals(403, branch.getStatus());
        assertTrue(branch.getContentAsString().contains("Only Top Management"), branch.getContentAsString());
        assertEquals(403, status(get(all), perms(onlyA, "USERS_MANAGE"), null));
        assertEquals(403, status(delete(one), perms(onlyA, "USERS_MANAGE"), null));
        // a role name does not stand in for the scope
        assertEquals(403, status(put(one), as(onlyA, "ROLE_SYSTEM_ADMIN", "PERM_USERS_STORES_MANAGE"), null));
        assertEquals(200, status(put(one), as(everywhere, "ROLE_SYSTEM_ADMIN", "PERM_USERS_STORES_MANAGE"), null));
    }
}
