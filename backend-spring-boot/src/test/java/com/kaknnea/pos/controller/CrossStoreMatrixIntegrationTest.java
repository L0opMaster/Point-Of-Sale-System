package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.DeviceRepository;
import java.math.BigDecimal;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.annotation.Transactional;

/**
 * Phase A of the master refactoring plan: the cross-store matrix. For every store-bearing GET a Store A branch manager (the SEEDED
 * MANAGER role, no SYSTEM_GLOBAL_ACCESS) must receive Store A data only - never a Store B row, id or name - and Store B's manager the
 * mirror image; top management (SYSTEM_GLOBAL_ACCESS) sees both, which also proves the probes are not vacuous.
 *
 * <p>The HR money endpoints (employee expenses and advances, payroll runs) were captured as a known-leak baseline in Phase A and closed
 * in Phase C: claims and advances are filtered to the caller's stores (a single record of another store is a 403, writes included), and
 * payroll is Top Management only. {@link #hrMoney_aBranchManagerSeesAndTouchesTheirOwnStoreOnly} now holds them to the same strict rule as
 * every other row of the matrix.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class CrossStoreMatrixIntegrationTest {

    /** The seeded branch-manager role: expands to its real permissions (HR view/edit, users, devices, catalog ...; no payroll since V202). */
    private static final String[] BRANCH_MANAGER = {"ROLE_MANAGER"};

    private static final String[] TOP_MANAGEMENT = {"ROLE_OWNER", "PERM_SYSTEM_GLOBAL_ACCESS", "PERM_HR_EMPLOYEES_VIEW", "PERM_HR_EMPLOYEES_CREATE",
            "PERM_HR_EMPLOYEES_EDIT", "PERM_PAYROLL_VIEW", "PERM_PAYROLL_MANAGE", "PERM_USERS_VIEW", "PERM_SHIFTS_REGISTERS_VIEW",
            "PERM_POS_REGISTER_VIEW", "PERM_CATALOG_ITEMS_VIEW", "PERM_INV_STOCK_LEVELS_VIEW"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private DeviceRepository devices;

    private Phase1Fixtures fx;
    private Store storeA;
    private Store storeB;
    private User managerA;
    private User managerB;
    private User owner;
    private User userInA;
    private User userInB;
    private String deviceA;
    private String deviceB;
    private String tokenA;
    private String tokenB;
    private long employeeAId;
    private long employeeBId;
    private Product inBoth;

    @BeforeEach
    void setUp() throws Exception {
        fx = new Phase1Fixtures(ctx);
        StoreTerminals terminals = new StoreTerminals(devices, ctx.getBean(com.kaknnea.pos.repository.RegisterRepository.class),
                ctx.getBean(com.kaknnea.pos.repository.StoreRepository.class));
        String token = UUID.randomUUID().toString().substring(0, 8);
        tokenA = "MxEmpA" + token;
        tokenB = "MxEmpB" + token;

        storeA = fx.store("Mx A");
        storeB = fx.store("Mx B");
        fx.store("Mx C"); // keeps A + B from being "every store that exists"
        managerA = fx.member("mxManagerA", storeA);
        managerB = fx.member("mxManagerB", storeB);
        userInA = fx.member("mxUserInA", storeA);
        userInB = fx.member("mxUserInB", storeB);
        owner = fx.user("mxOwner");
        deviceA = terminals.forStore(storeA.getId());
        deviceB = terminals.forStore(storeB.getId());

        employeeAId = createEmployee(tokenA, storeA);
        employeeBId = createEmployee(tokenB, storeB);

        inBoth = fx.product("Mx catalog", "2");
        fx.stock(inBoth, storeA, "5");
        fx.stock(inBoth, storeB, "3");
    }

    // ── helpers ─────────────────────────────────────────────────────────

    private MvcResult call(MockHttpServletRequestBuilder b, User who, String terminalId, String... authorities) throws Exception {
        if (terminalId != null) {
            b = b.header(StoreTerminals.HEADER, terminalId);
        }
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, authorities))).andReturn();
    }

    private String ok(MockHttpServletRequestBuilder b, User who, String terminalId, String... authorities) throws Exception {
        MvcResult r = call(b, who, terminalId, authorities);
        assertEquals(200, r.getResponse().getStatus(), b + " -> " + r.getResponse().getContentAsString());
        return r.getResponse().getContentAsString();
    }

    private long createEmployee(String name, Store store) throws Exception {
        String body = "{\"fullName\":\"" + name + "\",\"baseSalary\":100,\"payType\":\"MONTHLY\",\"status\":\"ACTIVE\",\"storeId\":" + store.getId() + "}";
        String created = ok(post("/api/employees").contentType(MediaType.APPLICATION_JSON).content(body), owner, null, TOP_MANAGEMENT);
        return ((Number) JsonPath.read(created, "$.id")).longValue();
    }

    private long idOf(String body) {
        return ((Number) JsonPath.read(body, "$.id")).longValue();
    }

    private String postJson(String url, String json) throws Exception {
        return ok(post(url).contentType(MediaType.APPLICATION_JSON).content(json), owner, null, TOP_MANAGEMENT);
    }

    /** What a managers's refusal or answer must look like: a 4xx, or a 200 that holds none of the other store's markers. */
    private void assertNoForeignData(MvcResult r, String what, String... foreignMarkers) throws Exception {
        int status = r.getResponse().getStatus();
        String body = r.getResponse().getContentAsString();
        if (status == 200) {
            for (String marker : foreignMarkers) {
                assertFalse(body.contains(marker), what + " leaked '" + marker + "': " + body);
            }
        } else {
            assertTrue(status >= 400 && status < 500, what + " must be refused (4xx) or clean, was " + status + ": " + body);
        }
    }

    private List<String> terminalIds(String body) {
        return JsonPath.read(body, "$[*].terminalId");
    }

    private List<String> emails(String body) {
        return JsonPath.read(body, "$[*].email");
    }

    private List<String> names(String body) {
        return JsonPath.read(body, "$[*].fullName");
    }

    // ── employees ───────────────────────────────────────────────────────

    @Test
    void employees_aBranchManagerSeesTheirOwnStoreOnly() throws Exception {
        List<String> seenByA = names(ok(get("/api/employees"), managerA, null, BRANCH_MANAGER));
        assertTrue(seenByA.contains(tokenA), "Store A's manager sees Store A's employee");
        assertFalse(seenByA.contains(tokenB), "...and never Store B's");

        List<String> seenByB = names(ok(get("/api/employees"), managerB, null, BRANCH_MANAGER));
        assertTrue(seenByB.contains(tokenB));
        assertFalse(seenByB.contains(tokenA));
    }

    @Test
    void employees_aBranchManagerCannotOpenTheOtherStoresEmployeeByIdEither() throws Exception {
        assertNoForeignData(call(get("/api/employees/{id}", employeeBId), managerA, null, BRANCH_MANAGER), "employee by id", tokenB);
        assertNoForeignData(call(get("/api/employees/{id}/profile", employeeBId), managerA, null, BRANCH_MANAGER), "employee profile", tokenB);
    }

    // ── users ───────────────────────────────────────────────────────────

    @Test
    void users_aBranchManagerSeesAccountsOfTheirOwnStoreOnly() throws Exception {
        List<String> seenByA = emails(ok(get("/api/users"), managerA, null, BRANCH_MANAGER));
        assertTrue(seenByA.contains(userInA.getEmail()));
        assertFalse(seenByA.contains(userInB.getEmail()), "Store B's account is not Store A's manager's to see");
        assertFalse(seenByA.contains(managerB.getEmail()));

        List<String> seenByB = emails(ok(get("/api/users"), managerB, null, BRANCH_MANAGER));
        assertTrue(seenByB.contains(userInB.getEmail()));
        assertFalse(seenByB.contains(userInA.getEmail()));
    }

    // ── devices ─────────────────────────────────────────────────────────

    @Test
    void devices_aBranchManagerSeesTheirOwnStoresDevicesOnly() throws Exception {
        List<String> seenByA = terminalIds(ok(get("/api/devices"), managerA, null, BRANCH_MANAGER));
        assertTrue(seenByA.contains(deviceA));
        assertFalse(seenByA.contains(deviceB));

        List<String> seenByB = terminalIds(ok(get("/api/devices"), managerB, null, BRANCH_MANAGER));
        assertTrue(seenByB.contains(deviceB));
        assertFalse(seenByB.contains(deviceA));
    }

    @Test
    void devices_askingForTheOtherStoreByIdGivesNothingOfIt() throws Exception {
        assertNoForeignData(call(get("/api/devices").param("storeId", String.valueOf(storeB.getId())), managerA, null, BRANCH_MANAGER),
                "devices?storeId=B", deviceB);
        assertNoForeignData(call(get("/api/devices").param("storeId", String.valueOf(storeB.getId())), managerA, deviceA, BRANCH_MANAGER),
                "devices?storeId=B on A's register", deviceB);
    }

    // ── catalog (stock is per store) ────────────────────────────────────

    private BigDecimal available(String body) {
        List<Object> v = JsonPath.read(body, "$[?(@.id==" + inBoth.getId() + ")].availableSaleQty");
        assertEquals(1, v.size(), "the product is missing from the catalog");
        return new BigDecimal(v.get(0).toString());
    }

    @Test
    void catalog_aBranchManagerSeesOnlyTheirOwnStoresStock() throws Exception {
        // on the register of their store, and on no register at all (single membership)
        assertEquals(0, new BigDecimal("5").compareTo(available(ok(get("/api/products/pos-catalog"), managerA, deviceA, BRANCH_MANAGER))));
        assertEquals(0, new BigDecimal("5").compareTo(available(ok(get("/api/products/pos-catalog"), managerA, null, BRANCH_MANAGER))));
        assertEquals(0, new BigDecimal("3").compareTo(available(ok(get("/api/products/pos-catalog"), managerB, deviceB, BRANCH_MANAGER))));
        assertEquals(0, new BigDecimal("3").compareTo(available(ok(get("/api/products/pos-catalog"), managerB, null, BRANCH_MANAGER))));
    }

    @Test
    void catalog_aBranchManagerCannotPointItAtTheOtherStore() throws Exception {
        String other = String.valueOf(storeB.getId());
        for (String terminal : new String[] {null, deviceA}) {
            int status = call(get("/api/products/pos-catalog").param("storeId", other), managerA, terminal, BRANCH_MANAGER).getResponse().getStatus();
            assertEquals(403, status, "pos-catalog?storeId=B, terminal " + terminal);
            int inventory = call(get("/api/products/inventory-catalog").param("storeId", other), managerA, terminal, BRANCH_MANAGER).getResponse().getStatus();
            assertEquals(403, inventory, "inventory-catalog?storeId=B, terminal " + terminal);
        }
    }

    // ── top management: proves the probes above are not vacuous ─────────

    @Test
    void topManagement_seesBothStores() throws Exception {
        List<String> employees = names(ok(get("/api/employees"), owner, null, TOP_MANAGEMENT));
        assertTrue(employees.contains(tokenA) && employees.contains(tokenB));

        List<String> accounts = emails(ok(get("/api/users"), owner, null, TOP_MANAGEMENT));
        assertTrue(accounts.contains(userInA.getEmail()) && accounts.contains(userInB.getEmail()));

        List<String> allDevices = terminalIds(ok(get("/api/devices"), owner, null, TOP_MANAGEMENT));
        assertTrue(allDevices.contains(deviceA) && allDevices.contains(deviceB));

        assertEquals(0, new BigDecimal("3").compareTo(available(
                ok(get("/api/products/pos-catalog").param("storeId", String.valueOf(storeB.getId())), owner, null, TOP_MANAGEMENT))));
    }

    // ── HR money (closed in Phase C) ────────────────────────────────────

    @Test
    void hrMoney_aBranchManagerSeesAndTouchesTheirOwnStoreOnly() throws Exception {
        // data in BOTH stores, written by top management
        long claimA = idOf(postJson("/api/employee-expenses", "{\"employeeId\":" + employeeAId + ",\"expenseDate\":\"2026-01-15\",\"description\":\"" + tokenA + " claim\",\"amount\":10}"));
        long claimB = idOf(postJson("/api/employee-expenses", "{\"employeeId\":" + employeeBId + ",\"expenseDate\":\"2026-01-15\",\"description\":\"" + tokenB + " claim\",\"amount\":20}"));
        long advanceA = idOf(postJson("/api/employee-advances", "{\"employeeId\":" + employeeAId + ",\"advanceDate\":\"2026-01-15\",\"amount\":30}"));
        long advanceB = idOf(postJson("/api/employee-advances", "{\"employeeId\":" + employeeBId + ",\"advanceDate\":\"2026-01-15\",\"amount\":40}"));
        long run = idOf(postJson("/api/payroll-runs", "{\"periodStart\":\"2026-01-01\",\"periodEnd\":\"2026-01-31\",\"payDate\":\"2026-01-31\"}"));
        postJson("/api/payroll-runs/" + run + "/generate-lines", "{}");

        // non-vacuity: top management sees both stores' claims and advances, and both employees in the run
        String allClaims = ok(get("/api/employee-expenses"), owner, null, TOP_MANAGEMENT);
        assertTrue(allClaims.contains(tokenA + " claim") && allClaims.contains(tokenB + " claim"));
        String allAdvances = ok(get("/api/employee-advances"), owner, null, TOP_MANAGEMENT);
        assertTrue(allAdvances.contains(tokenA) && allAdvances.contains(tokenB));
        assertTrue(ok(get("/api/payroll-runs/{id}", run), owner, null, TOP_MANAGEMENT).contains(tokenB));

        // lists: own store's rows only
        String claims = ok(get("/api/employee-expenses"), managerA, null, BRANCH_MANAGER);
        assertTrue(claims.contains(tokenA + " claim"), "Store A's own claim is visible to Store A's manager");
        assertFalse(claims.contains(tokenB), "...and Store B's never");
        String advances = ok(get("/api/employee-advances"), managerA, null, BRANCH_MANAGER);
        assertTrue(advances.contains(tokenA));
        assertFalse(advances.contains(tokenB));

        // by employee, by id: another store's is refused outright (403), not an empty list
        assertEquals(403, call(get("/api/employee-expenses").param("employeeId", String.valueOf(employeeBId)), managerA, null, BRANCH_MANAGER).getResponse().getStatus());
        assertEquals(403, call(get("/api/employee-advances").param("employeeId", String.valueOf(employeeBId)), managerA, null, BRANCH_MANAGER).getResponse().getStatus());
        assertEquals(403, call(get("/api/employee-advances/{id}", advanceB), managerA, null, BRANCH_MANAGER).getResponse().getStatus());
        assertEquals(200, call(get("/api/employee-advances/{id}", advanceA), managerA, null, BRANCH_MANAGER).getResponse().getStatus());

        // writes follow the same rule: no claim or advance for, and no decision on, another store's employee
        assertEquals(403, call(post("/api/employee-expenses").contentType(MediaType.APPLICATION_JSON)
                .content("{\"employeeId\":" + employeeBId + ",\"expenseDate\":\"2026-01-16\",\"description\":\"x\",\"amount\":5}"), managerA, null, BRANCH_MANAGER).getResponse().getStatus());
        assertEquals(403, call(post("/api/employee-advances").contentType(MediaType.APPLICATION_JSON)
                .content("{\"employeeId\":" + employeeBId + ",\"advanceDate\":\"2026-01-16\",\"amount\":5}"), managerA, null, BRANCH_MANAGER).getResponse().getStatus());
        assertEquals(403, call(post("/api/employee-expenses/{id}/approve", claimB), managerA, null, BRANCH_MANAGER).getResponse().getStatus());
        assertEquals(200, call(post("/api/employee-expenses/{id}/approve", claimA), managerA, null, BRANCH_MANAGER).getResponse().getStatus());
        assertEquals(403, call(post("/api/employee-advances/{id}/cancel", advanceB), managerA, null, BRANCH_MANAGER).getResponse().getStatus());

        // payroll: Top Management only - the seeded manager does not hold it, and a manager GIVEN it (custom role, per-user grant) is refused too
        String[] managerWithPayroll = {"ROLE_MANAGER", "PERM_PAYROLL_VIEW", "PERM_PAYROLL_MANAGE"};
        for (String[] who : new String[][] {BRANCH_MANAGER, managerWithPayroll}) {
            assertEquals(403, call(get("/api/payroll-runs"), managerA, null, who).getResponse().getStatus(), "payroll runs list");
            assertEquals(403, call(get("/api/payroll-runs/{id}", run), managerA, null, who).getResponse().getStatus(), "payroll run detail");
            assertEquals(403, call(post("/api/payroll-runs").contentType(MediaType.APPLICATION_JSON)
                    .content("{\"periodStart\":\"2026-02-01\",\"periodEnd\":\"2026-02-28\",\"payDate\":\"2026-02-28\"}"), managerA, null, who).getResponse().getStatus(), "payroll run create");
            assertEquals(403, call(post("/api/payroll-runs/{id}/generate-lines", run).contentType(MediaType.APPLICATION_JSON).content("{}"), managerA, null, who)
                    .getResponse().getStatus(), "payroll generate lines");
        }
        assertEquals(200, call(get("/api/payroll-runs"), owner, null, TOP_MANAGEMENT).getResponse().getStatus());
        assertFalse(jdbc.queryForList("select 1 from role_permissions rp join roles r on r.id = rp.role_id join permissions p on p.id = rp.permission_id "
                + "where r.name = 'MANAGER' and p.name like 'PAYROLL%'").size() > 0, "the seeded MANAGER role holds no payroll permission (V202)");
    }
}
