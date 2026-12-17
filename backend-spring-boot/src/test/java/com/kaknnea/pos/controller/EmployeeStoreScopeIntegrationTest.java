package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import java.util.Arrays;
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
 * Micro-step 12.1: who may put an employee in a store. A caller WITHOUT SYSTEM_GLOBAL_ACCESS (a branch manager) always creates an employee
 * inside their own store - the store is defaulted when there is one to default to, refused when it is not theirs - and links only a user
 * account of their own store; a SYSTEM_GLOBAL_ACCESS holder names any store (or none) and links anyone. Also {@code GET /api/auth/me}: the
 * {@code allStoresAccess} flag is the permission and nothing else. Mock users hold ONLY the listed authorities.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class EmployeeStoreScopeIntegrationTest {

    private static final String JSON = MediaType.APPLICATION_JSON_VALUE;

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;

    private Phase1Fixtures fx;
    private Store storeA;
    private Store storeB;
    private User managerA;   // a member of store A only
    private User managerAB;  // a member of A and B, not of every store that exists
    private User unbound;    // an account with no store
    private User inA;        // a user account of store A
    private User inB;        // a user account of store B
    private User topManagement;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        storeA = fx.store("Es A");
        storeB = fx.store("Es B");
        fx.store("Es C"); // keeps A + B from being "every store"
        managerA = fx.member("esManagerA", storeA);
        managerAB = fx.member("esManagerAB", storeA, storeB);
        unbound = fx.user("esUnbound");
        inA = fx.member("esInA", storeA);
        inB = fx.member("esInB", storeB);
        topManagement = fx.user("esTop");
    }

    private static RequestPostProcessor perms(User u, String... permissions) {
        return user(u.getEmail()).authorities(Arrays.stream(permissions).map(p -> new SimpleGrantedAuthority("PERM_" + p)).toList());
    }

    private RequestPostProcessor branchManager(User u) {
        return perms(u, "HR_EMPLOYEES_CREATE", "HR_EMPLOYEES_EDIT", "HR_EMPLOYEES_VIEW");
    }

    private RequestPostProcessor topManagement() {
        return perms(topManagement, "HR_EMPLOYEES_CREATE", "HR_EMPLOYEES_EDIT", "HR_EMPLOYEES_VIEW", "SYSTEM_GLOBAL_ACCESS");
    }

    private static String employee(String name, Long storeId, Long linkedUserId) {
        return "{\"fullName\":\"" + name + "\",\"baseSalary\":0,\"payType\":\"MONTHLY\",\"status\":\"ACTIVE\""
                + (storeId == null ? "" : ",\"storeId\":" + storeId)
                + (linkedUserId == null ? "" : ",\"linkedUserId\":" + linkedUserId) + "}";
    }

    private org.springframework.test.web.servlet.MvcResult send(MockHttpServletRequestBuilder b, RequestPostProcessor who, String body) throws Exception {
        if (body != null) {
            b.contentType(JSON).content(body);
        }
        return mockMvc.perform(b.with(who)).andReturn();
    }

    private int status(MockHttpServletRequestBuilder b, RequestPostProcessor who, String body) throws Exception {
        return send(b, who, body).getResponse().getStatus();
    }

    private String ok(MockHttpServletRequestBuilder b, RequestPostProcessor who, String body) throws Exception {
        var response = send(b, who, body).getResponse();
        assertEquals(200, response.getStatus(), response.getContentAsString());
        return response.getContentAsString();
    }

    private int employeeCount(String name) {
        return jdbc.queryForObject("select count(*) from employees where full_name = ?", Integer.class, name);
    }

    // ── creating an employee ────────────────────────────────────────────

    @Test
    void aBranchManagerWithOneStoreCreatesIntoThatStoreWithoutNamingIt() throws Exception {
        String created = ok(post("/api/employees"), branchManager(managerA), employee("Es default", null, null));
        assertEquals(storeA.getId().intValue(), (Integer) JsonPath.read(created, "$.storeId"));
    }

    @Test
    void aBranchManagerNamingTheirOwnStoreKeepsIt_andNamingAnotherIsRefusedBeforeAnythingIsSaved() throws Exception {
        String own = ok(post("/api/employees"), branchManager(managerAB), employee("Es own B", storeB.getId(), null));
        assertEquals(storeB.getId().intValue(), (Integer) JsonPath.read(own, "$.storeId"));

        assertEquals(403, status(post("/api/employees"), branchManager(managerA), employee("Es foreign", storeB.getId(), null)));
        assertEquals(0, employeeCount("Es foreign"), "the refusal happens before the save");
    }

    @Test
    void aBranchManagerWithSeveralStoresMustChoose_andOneWithNoStoreCannotHire() throws Exception {
        assertEquals(400, status(post("/api/employees"), branchManager(managerAB), employee("Es choose", null, null)));
        assertEquals(400, status(post("/api/employees"), branchManager(unbound), employee("Es nowhere", null, null)));
        assertEquals(0, employeeCount("Es choose") + employeeCount("Es nowhere"));
    }

    @Test
    void aSystemGlobalAccessHolderMayNameAnyStoreOrNone() throws Exception {
        String anywhere = ok(post("/api/employees"), topManagement(), employee("Es top B", storeB.getId(), null));
        assertEquals(storeB.getId().intValue(), (Integer) JsonPath.read(anywhere, "$.storeId"));
        String none = ok(post("/api/employees"), topManagement(), employee("Es top none", null, null));
        assertNull(JsonPath.<Object>read(none, "$.storeId"), "Top Management is not forced into a store");
    }

    // ── linking a user account ──────────────────────────────────────────

    @Test
    void aBranchManagerLinksOnlyAUserOfTheirOwnStore() throws Exception {
        ok(post("/api/employees"), branchManager(managerA), employee("Es link own", null, inA.getId()));
        assertEquals(403, status(post("/api/employees"), branchManager(managerA), employee("Es link foreign", null, inB.getId())));
        assertEquals(403, status(post("/api/employees"), branchManager(managerA), employee("Es link unbound", null, unbound.getId())));
        assertEquals(0, employeeCount("Es link foreign") + employeeCount("Es link unbound"));
        assertEquals(400, status(post("/api/employees"), branchManager(managerA), employee("Es link ghost", null, 987654321L)));
    }

    @Test
    void aSystemGlobalAccessHolderLinksAnyUser() throws Exception {
        ok(post("/api/employees"), topManagement(), employee("Es top link", storeA.getId(), inB.getId()));
    }

    @Test
    void anExistingLinkIsLeftAloneOnAnEdit_butANewForeignOneIsRefused() throws Exception {
        long id = ((Number) JsonPath.read(ok(post("/api/employees"), topManagement(), employee("Es keep", storeA.getId(), inB.getId())), "$.id")).longValue();
        // the form sends the link back unchanged: not a new link, so the manager is not locked out of editing the employee
        ok(put("/api/employees/" + id), branchManager(managerA), employee("Es keep renamed", null, inB.getId()));
        // a different foreign account is a new link
        long other = ((Number) JsonPath.read(ok(post("/api/employees"), topManagement(), employee("Es swap", storeA.getId(), inA.getId())), "$.id")).longValue();
        assertEquals(403, status(put("/api/employees/" + other), branchManager(managerA), employee("Es swap", null, inB.getId())));
    }

    // ── /api/auth/me ────────────────────────────────────────────────────

    @Test
    void allStoresAccessIsTheSystemGlobalAccessPermissionAndNothingElse() throws Exception {
        assertTrue((Boolean) JsonPath.read(ok(get("/api/auth/me"), perms(topManagement, "SYSTEM_GLOBAL_ACCESS"), null), "$.allStoresAccess"));
        assertFalse((Boolean) JsonPath.read(ok(get("/api/auth/me"), perms(managerA), null), "$.allStoresAccess"));
        assertFalse((Boolean) JsonPath.read(ok(get("/api/auth/me"), perms(managerAB, "USERS_STORES_MANAGE"), null), "$.allStoresAccess"));
    }
}
