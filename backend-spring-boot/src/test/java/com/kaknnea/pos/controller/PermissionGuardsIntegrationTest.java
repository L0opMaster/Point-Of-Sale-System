package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import java.util.Arrays;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * Every guard is a PERMISSION check: a role name alone (ADMIN, MANAGER, ACCOUNTANT, CASHIER) opens nothing; the OWNER role
 * is the one structural bypass; the endpoints that used to be open to every signed-in user now need a permission.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class PermissionGuardsIntegrationTest {

    @Autowired private MockMvc mockMvc;

    private static RequestPostProcessor as(String... authorities) {
        return user("guard-test@kaknnea.local").authorities(Arrays.stream(authorities).map(SimpleGrantedAuthority::new).toList());
    }

    @Autowired private com.kaknnea.pos.repository.UserRepository userRepository;

    private static final String SALE_BODY = "{\"lines\":[{\"productId\":1,\"quantity\":1}]}";
    private static final String NEW_USER = "{\"email\":\"guard-new@kaknnea.test\",\"fullName\":\"G\",\"password\":\"Passw0rd!Strong1\"}";

    /** Argument binding and @Valid run BEFORE the method guard, so every request here carries valid parameters and a valid body. */
    private int status(MockHttpServletRequestBuilder request, RequestPostProcessor who) throws Exception {
        return statusWith(request, who, "{}");
    }

    private int statusWith(MockHttpServletRequestBuilder request, RequestPostProcessor who, String body) throws Exception {
        String path = ((org.springframework.mock.web.MockHttpServletRequest) request.buildRequest(new org.springframework.mock.web.MockServletContext())).getRequestURI();
        if (path.startsWith("/api/reports/") || path.startsWith("/api/owner/")) {
            request.param("date", "2026-01-01").param("from", "2026-01-01").param("to", "2026-01-02");
        }
        if (path.startsWith("/api/pos/predefined-tickets")) {
            request.param("storeId", "1");
        }
        return mockMvc.perform(request.with(who).contentType(MediaType.APPLICATION_JSON).content(body)).andReturn().getResponse().getStatus();
    }

    private long cashierId() {
        return userRepository.findByEmail("cashier@kaknnea.local").orElseThrow().getId();
    }

    // ── role names alone open nothing ───────────────────────────────────

    @Test
    void theAdminRoleNameNoLongerOpensAnything() throws Exception {
        RequestPostProcessor admin = as("ROLE_ADMIN");
        assertEquals(403, status(get("/api/roles"), admin));
        assertEquals(403, status(get("/api/permissions"), admin));
        assertEquals(403, statusWith(post("/api/users"), admin, NEW_USER));
        assertEquals(403, statusWith(post("/api/stores"), admin, "{\"name\":\"S\"}"));
        assertEquals(403, statusWith(put("/api/stores/1"), admin, "{\"name\":\"S\"}"));
        assertEquals(403, status(get("/api/reports/daily"), admin));
    }

    @Test
    void managerAccountantAndCashierRolesWithoutPermissionsOpenNothing() throws Exception {
        for (String role : new String[] {"ROLE_MANAGER", "ROLE_ACCOUNTANT", "ROLE_CASHIER"}) {
            RequestPostProcessor who = as(role);
            assertEquals(403, status(get("/api/reports/daily"), who), role);
            assertEquals(403, status(get("/api/pos/order-audit-log"), who), role);
            assertEquals(403, status(get("/api/pos/held-tickets"), who), role);
            assertEquals(403, status(get("/api/expenses"), who), role);
            assertEquals(403, status(get("/api/discounts"), who), role);
            assertEquals(403, status(get("/api/owner/eod"), who), role);
        }
    }

    // ── the owner bypass is structural ──────────────────────────────────

    @Test
    void theOwnerRoleReachesEveryAreaWithoutListedPermissions() throws Exception {
        RequestPostProcessor owner = as("ROLE_OWNER");
        for (String path : new String[] {"/api/roles", "/api/permissions", "/api/reports/daily", "/api/pos/order-audit-log",
                "/api/expenses", "/api/discounts", "/api/pos/held-tickets", "/api/employees"}) {
            assertNotEquals(403, status(get(path), owner), path);
        }
    }

    // ── permission-only access ──────────────────────────────────────────

    @Test
    void roleManageOpensTheRoleAndPermissionScreens() throws Exception {
        assertEquals(200, status(get("/api/roles"), as("PERM_ROLE_MANAGE")));
        assertEquals(200, status(get("/api/permissions"), as("PERM_ROLE_MANAGE")));
        assertEquals(403, status(get("/api/roles"), as("PERM_USERS_MANAGE", "PERM_POS_SALE")));
    }

    @Test
    void usersManageOpensUserAdministrationAndNothingElse() throws Exception {
        RequestPostProcessor who = as("PERM_USERS_MANAGE");
        assertNotEquals(403, statusWith(post("/api/users"), who, NEW_USER));
        assertNotEquals(403, statusWith(put("/api/users/" + cashierId() + "/status"), who, "{\"active\":true}"));
        assertEquals(403, status(get("/api/roles/1/permissions"), who));
        assertEquals(403, status(get("/api/reports/daily"), who));
    }

    @Test
    void storeManageAloneCreatesStores_andNothingElseDoes() throws Exception {
        assertNotEquals(403, statusWith(post("/api/stores"), as("PERM_STORE_MANAGE"), "{\"name\":\"Guard store\"}"));
        assertEquals(403, statusWith(post("/api/stores"), as("ROLE_OWNER_LOOKALIKE", "PERM_SETTINGS_MANAGE", "PERM_USERS_MANAGE"), "{\"name\":\"S\"}"));
    }

    @Test
    void ownerAndSystemAdminBothReachRoleAdministration() throws Exception {
        assertNotEquals(403, status(get("/api/roles"), as("ROLE_OWNER")));
        assertNotEquals(403, status(get("/api/roles"), as("ROLE_SYSTEM_ADMIN", "PERM_ROLE_MANAGE", "PERM_USERS_MANAGE")));
    }

    // ── previously unguarded endpoints ──────────────────────────────────

    @Test
    void heldTicketsPredefinedTicketsEstimatesAndPaymentReadsNeedAPermission() throws Exception {
        RequestPostProcessor nobody = as("ROLE_CASHIER");
        assertEquals(403, status(get("/api/pos/held-tickets"), nobody));
        assertEquals(403, status(get("/api/pos/predefined-tickets"), nobody));
        assertEquals(403, status(get("/api/pos/sales/estimates"), nobody));
        assertEquals(403, statusWith(post("/api/pos/sales/estimates"), nobody, SALE_BODY));
        assertEquals(403, status(get("/api/payments"), nobody));
        assertEquals(403, status(get("/api/payments/1"), nobody));
    }

    @Test
    void aTillPermissionOpensThoseSameEndpoints() throws Exception {
        // a till user holds POS_SALE and the register permissions (V191); the shared reads (held tickets, predefined tickets) answer to the register
        // permissions, the sale endpoints (estimates) still to POS_SALE until the sales purge
        RequestPostProcessor till = as("PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER");
        assertNotEquals(403, status(get("/api/pos/held-tickets"), till));
        assertNotEquals(403, status(get("/api/pos/predefined-tickets"), till));
        assertNotEquals(403, status(get("/api/pos/sales/estimates"), till));
    }

    @Test
    void voidAndDeleteOfASaleNeedAPermissionAboveSellingOnlyInEnforceMode_butTheEndpointStaysReachableForTills() throws Exception {
        // reachability: the endpoint itself admits a till user (the approval/violation rule is applied inside the service)
        assertNotEquals(403, status(put("/api/pos/sales/999999/void"), as("PERM_POS_SALE")));
        assertEquals(403, status(put("/api/pos/sales/999999/void"), as("ROLE_CASHIER")));
        assertEquals(403, status(delete("/api/pos/sales/999999"), as("ROLE_CASHIER")));
    }

    // ── the endpoints that were role-only now follow permissions ────────

    @Test
    void ownerReportsAndAuditLogFollowTheirOwnPermissions() throws Exception {
        assertNotEquals(403, status(get("/api/owner/eod"), as("PERM_OWNER_REPORT_VIEW")));
        assertEquals(403, status(get("/api/owner/eod"), as("PERM_REPORTS_VIEW")));
        assertNotEquals(403, status(get("/api/pos/order-audit-log"), as("PERM_ORDER_AUDIT_VIEW")));
        assertEquals(403, status(get("/api/pos/order-audit-log"), as("PERM_REPORTS_VIEW")));
    }

    @Test
    void expenseReadsUseTheNowDefinedViewPermission() throws Exception {
        assertNotEquals(403, status(get("/api/expenses"), as("PERM_EXPENSE_VIEW")));
        assertEquals(403, status(get("/api/expenses"), as("ROLE_CASHIER", "PERM_POS_SALE")));
        assertEquals(403, status(post("/api/expenses/1/approve"), as("PERM_EXPENSE_MANAGE")));
        assertNotEquals(403, status(post("/api/expenses/1/approve"), as("PERM_EXPENSE_APPROVE")));
    }

    @Test
    void anAccountantReadsReportsAndCostThroughPermissions() throws Exception {
        RequestPostProcessor accountant = as("ROLE_ACCOUNTANT", "PERM_REPORTS_VIEW", "PERM_COST_VIEW", "PERM_EXPENSE_VIEW", "PERM_EXPENSE_MANAGE");
        assertNotEquals(403, status(get("/api/reports/profit-loss"), accountant));
        assertNotEquals(403, status(get("/api/expenses"), accountant));
        assertEquals(403, statusWith(post("/api/pos/sales"), accountant, SALE_BODY));
    }
}
