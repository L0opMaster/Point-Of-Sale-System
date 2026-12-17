package com.kaknnea.pos.controller;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.test.context.support.WithMockUser;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;

/** Who may see profit, COGS, income and the expense screens: the backend decides, whatever the apps show. */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class FinancialPermissionsIntegrationTest {

    private static final String[] FINANCIAL_REPORTS = {
        "/api/reports/profit-loss", "/api/reports/cogs", "/api/reports/income", "/api/reports/gross-profit",
        "/api/reports/expense", "/api/reports/sales-by-item", "/api/reports/purchase-cost"
    };

    @Autowired private MockMvc mockMvc;
    @Autowired private org.springframework.jdbc.core.JdbcTemplate jdbc;

    private void assertReports(int expected) throws Exception {
        for (String path : FINANCIAL_REPORTS) {
            org.junit.jupiter.api.Assertions.assertEquals(expected,
                    mockMvc.perform(get(path).param("from", "2026-01-01").param("to", "2026-01-02"))
                            .andReturn().getResponse().getStatus(),
                    path);
        }
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT"})
    void aCashierCannotSeeProfitCogsIncomeOrExpenseReports() throws Exception {
        assertReports(403);
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT"})
    void aCashierCannotWriteExpensesOrOtherIncome() throws Exception {
        mockMvc.perform(post("/api/expenses").contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"expenseDate\": \"2026-01-01\", \"categoryId\": 1, \"description\": \"x\", \"amount\": 1 }"))
                .andExpect(status().isForbidden());
        mockMvc.perform(post("/api/other-incomes").contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"incomeDate\": \"2026-01-01\", \"categoryId\": 1, \"description\": \"x\", \"amount\": 1 }"))
                .andExpect(status().isForbidden());
    }

    @Test
    @org.springframework.security.test.context.support.WithMockUser(username = "manager@kaknnea.local", authorities = {"ROLE_MANAGER", "PERM_REPORTS_VIEW", "PERM_COST_VIEW"})
    void aManagerSeesTheFinancialReports() throws Exception {
        assertReports(200);
    }

    @Test
    @WithMockUser(username = "owner@kaknnea.local", authorities = {"ROLE_OWNER"})
    void anOwnerSeesTheFinancialReports() throws Exception {
        assertReports(200);
    }

    @Test
    @WithMockUser(username = "x@kaknnea.local", authorities = {"PERM_REPORTS_VIEW", "PERM_COST_VIEW"})
    void theReportsPermissionAloneOpensTheReports() throws Exception {
        assertReports(200);
    }

    @Test
    @WithMockUser(username = "accountant@kaknnea.local", authorities = {"ROLE_ACCOUNTANT", "PERM_REPORTS_VIEW"})
    void aUserWithoutTheRefundPermissionOrTillAccessCannotReachCustomerRefunds() throws Exception {
        mockMvc.perform(post("/api/pos/sales/1/refund").contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"method\": \"CASH\", \"amount\": 1 }"))
                .andExpect(status().isForbidden());
    }

    @Test
    @com.kaknnea.pos.testsupport.AsSeededRole(value = "ACCOUNTANT", username = "accountant@kaknnea.local")
    void anAccountantSeesTheFinancialReports() throws Exception {
        assertReports(200);
        mockMvc.perform(get("/api/expenses")).andExpect(status().isOk());
        mockMvc.perform(get("/api/other-incomes")).andExpect(status().isOk());
    }

    @Test
    @WithMockUser(username = "accountant@kaknnea.local", authorities = {"ROLE_ACCOUNTANT", "PERM_REPORTS_VIEW"})
    void viewingReportsDoesNotLetAnAccountantAddExpensesOrRefund() throws Exception {
        mockMvc.perform(post("/api/expenses").contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"expenseDate\": \"2026-01-01\", \"categoryId\": 1, \"description\": \"x\", \"amount\": 1 }"))
                .andExpect(status().isForbidden());
        mockMvc.perform(post("/api/pos/sales/1/refund").contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"method\": \"CASH\", \"amount\": 1 }"))
                .andExpect(status().isForbidden());
    }

    @Test
    void theSeededAccountantRoleHasTheReportPermissionAndNoAdministrativeOnes() {
        java.util.List<String> granted = jdbc.queryForList(
                "SELECT p.name FROM role_permissions rp JOIN roles r ON r.id = rp.role_id "
                        + "JOIN permissions p ON p.id = rp.permission_id WHERE r.name = 'ACCOUNTANT'", String.class);
        org.junit.jupiter.api.Assertions.assertTrue(granted.contains("REPORTS_VIEW"), granted.toString());
        for (String forbidden : new String[] {"USERS_MANAGE", "SETTINGS_MANAGE", "POS_SALE", "VOID_SALE", "PRODUCT_MANAGE"}) {
            org.junit.jupiter.api.Assertions.assertFalse(granted.contains(forbidden), forbidden + " in " + granted);
        }
    }
}
