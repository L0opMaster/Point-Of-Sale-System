package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.AuditLog;
import com.kaknnea.pos.domain.ExpenseCategory;
import com.kaknnea.pos.domain.OtherIncomeCategory;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.AuditLogRepository;
import com.kaknnea.pos.repository.ExpenseCategoryRepository;
import com.kaknnea.pos.repository.OtherIncomeCategoryRepository;
import com.kaknnea.pos.testsupport.AsSeededRole;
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
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * Finance (Expenses and Other Income), the granular permissions (V197): every guard accepts the new permission OR its legacy equivalents and nothing
 * else, and every create / update / approve / delete leaves an audit row with the amount, category and store. Mock users hold ONLY the listed
 * permissions (no role is sent, so nothing is inherited from it).
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class FinanceGranularPermissionsIntegrationTest {

    private static final String JSON = MediaType.APPLICATION_JSON_VALUE;
    private static final String DAY = "2026-03-02";

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private AuditLogRepository auditLogs;
    @Autowired private ExpenseCategoryRepository expenseCategories;
    @Autowired private OtherIncomeCategoryRepository incomeCategories;

    private User actor;
    private Store store;
    private long expenseCategory;
    private long incomeCategory;

    @BeforeEach
    void setUp() {
        Phase1Fixtures fx = new Phase1Fixtures(ctx);
        store = fx.store("Fin Granular");
        actor = fx.member("finGranular", store);
        ExpenseCategory e = new ExpenseCategory();
        e.setNameEn("Granular rent");
        e.setNameKm("Granular rent");
        e.setActive(true);
        expenseCategory = expenseCategories.saveAndFlush(e).getId();
        OtherIncomeCategory i = new OtherIncomeCategory();
        i.setNameEn("Granular interest");
        i.setNameKm("Granular interest");
        i.setActive(true);
        incomeCategory = incomeCategories.saveAndFlush(i).getId();
    }

    private RequestPostProcessor as(String... permissions) {
        // exactly these permissions: the legacy names are no fallback any more (RBAC purge 11.3), so a principal is not expanded the way a migrated user is
        return user(actor.getEmail()).authorities(java.util.stream.Stream.concat(Arrays.stream(permissions).map(p -> "PERM_" + p), java.util.stream.Stream.of("TEST_NO_LEGACY_EXPANSION"))
                .map(SimpleGrantedAuthority::new).toList());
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

    /** Allowed = the guard let the call through (the call itself may then answer 400 for the made-up id). */
    private void assertAllowed(int status, String what) {
        assertTrue(status != 403 && status != 401, what + " should be allowed but was " + status);
    }

    private void assertDenied(int status, String what) {
        assertEquals(403, status, what);
    }

    /** Every set in {@code allowed} opens the call, every set in {@code denied} gets a 403. */
    private void check(String what, MockHttpServletRequestBuilder request, String body, List<String[]> allowed, List<String[]> denied) throws Exception {
        for (String[] permissions : allowed) {
            if (permissions.length == 1 && PURGED.contains(permissions[0])) {
                assertDenied(status(request, as(permissions), body), what + " with the purged " + permissions[0]);
            } else {
                assertAllowed(status(request, as(permissions), body), what + " with " + Arrays.toString(permissions));
            }
        }
        for (String[] permissions : denied) {
            assertDenied(status(request, as(permissions), body), what + " with " + Arrays.toString(permissions));
        }
    }

    private static List<String[]> sets(String... singles) {
        return Arrays.stream(singles).map(s -> new String[] {s}).toList();
    }

    private String expenseBody(String amount) {
        return "{\"expenseDate\":\"" + DAY + "\",\"categoryId\":" + expenseCategory + ",\"description\":\"Granular\",\"amount\":" + amount + "}";
    }

    private String incomeBody(String amount) {
        return "{\"incomeDate\":\"" + DAY + "\",\"categoryId\":" + incomeCategory + ",\"description\":\"Granular\",\"amount\":" + amount + "}";
    }

    // ── expenses: the guards ────────────────────────────────────────────

    @Test
    void expenseReadsAcceptTheViewPermissionOrTheLegacyOnes() throws Exception {
        List<String[]> allowed = sets("FINANCE_EXPENSES_VIEW", "EXPENSE_VIEW", "EXPENSE_MANAGE");
        List<String[]> denied = sets("FINANCE_INCOME_VIEW", "FINANCE_EXPENSES_CREATE", "FINANCE_EXPENSES_APPROVE", "EXPENSE_APPROVE", "REPORTS_VIEW");
        check("list expenses", get("/api/expenses"), null, allowed, denied);
        check("expense summary", get("/api/expenses/summary"), null, allowed, denied);
        assertDenied(status(get("/api/expenses"), as(), null), "no permission at all");
    }

    @Test
    void expenseWritesEachNeedTheirOwnPermissionOrExpenseManage() throws Exception {
        check("create expense", post("/api/expenses"), expenseBody("5"), sets("FINANCE_EXPENSES_CREATE", "EXPENSE_MANAGE"),
                sets("FINANCE_EXPENSES_VIEW", "FINANCE_EXPENSES_EDIT", "FINANCE_EXPENSES_DELETE", "FINANCE_EXPENSES_APPROVE", "FINANCE_EXPENSES_CATEGORIES_MANAGE",
                        "FINANCE_INCOME_CREATE", "EXPENSE_VIEW", "EXPENSE_APPROVE"));
        check("edit expense", put("/api/expenses/999999"), expenseBody("5"), sets("FINANCE_EXPENSES_EDIT", "EXPENSE_MANAGE"),
                sets("FINANCE_EXPENSES_VIEW", "FINANCE_EXPENSES_CREATE", "FINANCE_EXPENSES_DELETE", "FINANCE_EXPENSES_APPROVE", "FINANCE_INCOME_EDIT", "EXPENSE_VIEW", "EXPENSE_APPROVE"));
        check("delete expense", delete("/api/expenses/999999"), null, sets("FINANCE_EXPENSES_DELETE", "EXPENSE_MANAGE"),
                sets("FINANCE_EXPENSES_VIEW", "FINANCE_EXPENSES_CREATE", "FINANCE_EXPENSES_EDIT", "FINANCE_EXPENSES_APPROVE", "FINANCE_INCOME_DELETE", "EXPENSE_VIEW", "EXPENSE_APPROVE"));
        // approving is its own right: EXPENSE_MANAGE does not approve
        List<String[]> approve = sets("FINANCE_EXPENSES_APPROVE", "EXPENSE_APPROVE");
        List<String[]> notApprove = sets("EXPENSE_MANAGE", "FINANCE_EXPENSES_VIEW", "FINANCE_EXPENSES_CREATE", "FINANCE_EXPENSES_EDIT", "FINANCE_INCOME_APPROVE");
        check("approve expense", post("/api/expenses/999999/approve"), null, approve, notApprove);
        check("revert expense", post("/api/expenses/999999/revert"), null, approve, notApprove);
    }

    @Test
    void expenseCategoriesAreReadByTheFormPermissionsButOnlyManagedByTheCategoriesPermission() throws Exception {
        check("list expense categories", get("/api/expense-categories"), null,
                sets("FINANCE_EXPENSES_VIEW", "FINANCE_EXPENSES_CREATE", "FINANCE_EXPENSES_EDIT", "FINANCE_EXPENSES_CATEGORIES_MANAGE", "EXPENSE_MANAGE"),
                sets("FINANCE_EXPENSES_DELETE", "FINANCE_EXPENSES_APPROVE", "FINANCE_INCOME_VIEW", "FINANCE_INCOME_CATEGORIES_MANAGE", "EXPENSE_VIEW", "EXPENSE_APPROVE"));
        List<String[]> manage = sets("FINANCE_EXPENSES_CATEGORIES_MANAGE", "EXPENSE_MANAGE");
        List<String[]> notManage = sets("FINANCE_EXPENSES_VIEW", "FINANCE_EXPENSES_CREATE", "FINANCE_EXPENSES_EDIT", "FINANCE_INCOME_CATEGORIES_MANAGE", "EXPENSE_VIEW");
        String category = "{\"nameEn\":\"Cat\",\"nameKm\":\"Cat\"}";
        check("create expense category", post("/api/expense-categories"), category, manage, notManage);
        check("edit expense category", put("/api/expense-categories/999999"), category, manage, notManage);
        check("delete expense category", delete("/api/expense-categories/999999"), null, manage, notManage);
    }

    // ── other income: the guards ────────────────────────────────────────

    @Test
    void incomeReadsAcceptTheViewPermissionOrTheLegacyOnes() throws Exception {
        List<String[]> allowed = sets("FINANCE_INCOME_VIEW", "REPORTS_VIEW", "EXPENSE_VIEW", "EXPENSE_MANAGE");
        List<String[]> denied = sets("FINANCE_EXPENSES_VIEW", "FINANCE_INCOME_CREATE", "FINANCE_INCOME_APPROVE", "EXPENSE_APPROVE");
        check("list other income", get("/api/other-incomes"), null, allowed, denied);
        check("other income summary", get("/api/other-incomes/summary"), null, allowed, denied);
        assertDenied(status(get("/api/other-incomes"), as(), null), "no permission at all");
    }

    @Test
    void incomeWritesEachNeedTheirOwnPermissionOrExpenseManage() throws Exception {
        check("create other income", post("/api/other-incomes"), incomeBody("5"), sets("FINANCE_INCOME_CREATE", "EXPENSE_MANAGE"),
                sets("FINANCE_INCOME_VIEW", "FINANCE_INCOME_EDIT", "FINANCE_INCOME_DELETE", "FINANCE_INCOME_APPROVE", "FINANCE_INCOME_CATEGORIES_MANAGE",
                        "FINANCE_EXPENSES_CREATE", "EXPENSE_VIEW", "EXPENSE_APPROVE", "REPORTS_VIEW"));
        check("edit other income", put("/api/other-incomes/999999"), incomeBody("5"), sets("FINANCE_INCOME_EDIT", "EXPENSE_MANAGE"),
                sets("FINANCE_INCOME_VIEW", "FINANCE_INCOME_CREATE", "FINANCE_INCOME_DELETE", "FINANCE_INCOME_APPROVE", "FINANCE_EXPENSES_EDIT", "EXPENSE_VIEW", "REPORTS_VIEW"));
        check("delete other income", delete("/api/other-incomes/999999"), null, sets("FINANCE_INCOME_DELETE", "EXPENSE_MANAGE"),
                sets("FINANCE_INCOME_VIEW", "FINANCE_INCOME_CREATE", "FINANCE_INCOME_EDIT", "FINANCE_INCOME_APPROVE", "FINANCE_EXPENSES_DELETE", "EXPENSE_VIEW", "REPORTS_VIEW"));
        List<String[]> approve = sets("FINANCE_INCOME_APPROVE", "EXPENSE_APPROVE");
        List<String[]> notApprove = sets("EXPENSE_MANAGE", "FINANCE_INCOME_VIEW", "FINANCE_INCOME_CREATE", "FINANCE_INCOME_EDIT", "FINANCE_EXPENSES_APPROVE");
        check("approve other income", post("/api/other-incomes/999999/approve"), null, approve, notApprove);
        check("revert other income", post("/api/other-incomes/999999/revert"), null, approve, notApprove);
    }

    @Test
    void incomeCategoriesAreReadByTheFormPermissionsButOnlyManagedByTheCategoriesPermission() throws Exception {
        check("list income categories", get("/api/other-income-categories"), null,
                sets("FINANCE_INCOME_VIEW", "FINANCE_INCOME_CREATE", "FINANCE_INCOME_EDIT", "FINANCE_INCOME_CATEGORIES_MANAGE", "REPORTS_VIEW", "EXPENSE_MANAGE"),
                sets("FINANCE_INCOME_DELETE", "FINANCE_INCOME_APPROVE", "FINANCE_EXPENSES_VIEW", "FINANCE_EXPENSES_CATEGORIES_MANAGE", "EXPENSE_VIEW", "EXPENSE_APPROVE"));
        List<String[]> manage = sets("FINANCE_INCOME_CATEGORIES_MANAGE", "EXPENSE_MANAGE");
        List<String[]> notManage = sets("FINANCE_INCOME_VIEW", "FINANCE_INCOME_CREATE", "FINANCE_INCOME_EDIT", "FINANCE_EXPENSES_CATEGORIES_MANAGE", "REPORTS_VIEW");
        String category = "{\"nameEn\":\"Cat\",\"nameKm\":\"Cat\"}";
        check("create income category", post("/api/other-income-categories"), category, manage, notManage);
        check("edit income category", put("/api/other-income-categories/999999"), category, manage, notManage);
        check("delete income category", delete("/api/other-income-categories/999999"), null, manage, notManage);
    }

    /** The seeded roles: the accountant (V197: all 12) approves, the manager (EXPENSE_MANAGE, no EXPENSE_APPROVE) does not. */
    @Test
    @AsSeededRole(value = "ACCOUNTANT", username = "accountant@kaknnea.local")
    void theSeededAccountantMayApproveAndWriteBoth() throws Exception {
        assertAllowed(mockMvc.perform(post("/api/expenses/999999/approve")).andReturn().getResponse().getStatus(), "accountant approves an expense");
        assertAllowed(mockMvc.perform(post("/api/other-incomes/999999/approve")).andReturn().getResponse().getStatus(), "accountant approves an income");
        assertAllowed(mockMvc.perform(delete("/api/expenses/999999")).andReturn().getResponse().getStatus(), "accountant deletes an expense");
    }

    @Test
    @AsSeededRole(value = "MANAGER", username = "manager@kaknnea.local")
    void theSeededManagerWritesButCannotApprove() throws Exception {
        assertAllowed(mockMvc.perform(delete("/api/expenses/999999")).andReturn().getResponse().getStatus(), "manager deletes an expense");
        assertAllowed(mockMvc.perform(delete("/api/other-incomes/999999")).andReturn().getResponse().getStatus(), "manager deletes an income");
        assertDenied(mockMvc.perform(post("/api/expenses/999999/approve")).andReturn().getResponse().getStatus(), "manager approves an expense");
        assertDenied(mockMvc.perform(post("/api/other-incomes/999999/approve")).andReturn().getResponse().getStatus(), "manager approves an income");
    }

    // ── the audit trail ─────────────────────────────────────────────────

    private List<AuditLog> auditRows(String action, String entity, long id) {
        return auditLogs.findAll().stream()
                .filter(l -> action.equals(l.getAction()) && entity.equals(l.getEntity()) && String.valueOf(id).equals(l.getEntityId())).toList();
    }

    private long idOf(String body) {
        return ((Number) JsonPath.read(body, "$.id")).longValue();
    }

    private String send(MockHttpServletRequestBuilder request, String body, String... permissions) throws Exception {
        if (body != null) {
            request.contentType(JSON).content(body);
        }
        var result = mockMvc.perform(request.with(as(permissions))).andReturn().getResponse();
        assertEquals(200, result.getStatus(), result.getContentAsString());
        return result.getContentAsString();
    }

    @Test
    void anExpenseCreateUpdateApproveAndDeleteEachLeaveAnAuditRowWithAmountCategoryAndStore() throws Exception {
        long id = idOf(send(post("/api/expenses"), expenseBody("12.50").replace("}", ",\"storeId\":" + store.getId() + "}"), "FINANCE_EXPENSES_CREATE"));

        List<AuditLog> created = auditRows("EXPENSE_CREATE", "Expense", id);
        assertEquals(1, created.size());
        assertEquals(actor.getId(), created.get(0).getActor().getId());
        assertEquals(null, created.get(0).getBeforeJson());
        String after = created.get(0).getAfterJson();
        assertTrue(after.contains("12.5"), after);
        assertTrue(after.contains("Granular rent (#" + expenseCategory + ")"), after);
        assertTrue(after.contains(store.getName() + " (#" + store.getId() + ")"), after);

        send(put("/api/expenses/" + id), expenseBody("20").replace("}", ",\"storeId\":" + store.getId() + "}"), "FINANCE_EXPENSES_EDIT");
        List<AuditLog> updated = auditRows("EXPENSE_UPDATE", "Expense", id);
        assertEquals(1, updated.size());
        assertTrue(updated.get(0).getBeforeJson().contains("12.5"), updated.get(0).getBeforeJson());
        assertTrue(updated.get(0).getAfterJson().contains("20"), updated.get(0).getAfterJson());

        // a created expense is already approved; approving a pending one (reset by hand) is the audited transition
        assertEquals(0, auditRows("EXPENSE_APPROVE", "Expense", id).size());
        send(post("/api/expenses/" + id + "/approve"), null, "FINANCE_EXPENSES_APPROVE");
        assertEquals(0, auditRows("EXPENSE_APPROVE", "Expense", id).size(), "approving an approved expense changes nothing, so it logs nothing");
        resetStatus("expenses", id);
        send(post("/api/expenses/" + id + "/approve"), null, "FINANCE_EXPENSES_APPROVE");
        List<AuditLog> approved = auditRows("EXPENSE_APPROVE", "Expense", id);
        assertEquals(1, approved.size());
        assertTrue(approved.get(0).getBeforeJson().contains("DRAFT"), approved.get(0).getBeforeJson());
        assertTrue(approved.get(0).getAfterJson().contains("APPROVED"), approved.get(0).getAfterJson());

        send(delete("/api/expenses/" + id), null, "FINANCE_EXPENSES_DELETE");
        List<AuditLog> deleted = auditRows("EXPENSE_DELETE", "Expense", id);
        assertEquals(1, deleted.size());
        assertTrue(deleted.get(0).getBeforeJson().contains("\"active\":true"), deleted.get(0).getBeforeJson());
        assertTrue(deleted.get(0).getAfterJson().contains("\"active\":false"), deleted.get(0).getAfterJson());
        assertTrue(deleted.get(0).getBeforeJson().contains("20"), "the deleted amount is kept: " + deleted.get(0).getBeforeJson());
    }

    @Test
    void anOtherIncomeCreateUpdateApproveAndDeleteEachLeaveAnAuditRowWithAmountCategoryAndStore() throws Exception {
        long id = idOf(send(post("/api/other-incomes"), incomeBody("7.25").replace("}", ",\"storeId\":" + store.getId() + "}"), "FINANCE_INCOME_CREATE"));

        List<AuditLog> created = auditRows("OTHER_INCOME_CREATE", "OtherIncome", id);
        assertEquals(1, created.size());
        assertEquals(actor.getId(), created.get(0).getActor().getId());
        String after = created.get(0).getAfterJson();
        assertTrue(after.contains("7.25"), after);
        assertTrue(after.contains("Granular interest (#" + incomeCategory + ")"), after);
        assertTrue(after.contains(store.getName() + " (#" + store.getId() + ")"), after);

        send(put("/api/other-incomes/" + id), incomeBody("9").replace("}", ",\"storeId\":" + store.getId() + "}"), "FINANCE_INCOME_EDIT");
        List<AuditLog> updated = auditRows("OTHER_INCOME_UPDATE", "OtherIncome", id);
        assertEquals(1, updated.size());
        assertTrue(updated.get(0).getBeforeJson().contains("7.25"), updated.get(0).getBeforeJson());

        resetStatus("other_incomes", id);
        send(post("/api/other-incomes/" + id + "/approve"), null, "FINANCE_INCOME_APPROVE");
        assertEquals(1, auditRows("OTHER_INCOME_APPROVE", "OtherIncome", id).size());

        send(delete("/api/other-incomes/" + id), null, "FINANCE_INCOME_DELETE");
        List<AuditLog> deleted = auditRows("OTHER_INCOME_DELETE", "OtherIncome", id);
        assertEquals(1, deleted.size());
        assertTrue(deleted.get(0).getAfterJson().contains("\"active\":false"), deleted.get(0).getAfterJson());
    }

    @Test
    void aRefusedCallLeavesNoAuditRow() throws Exception {
        long before = auditLogs.count();
        assertDenied(status(post("/api/expenses"), as("FINANCE_EXPENSES_VIEW"), expenseBody("3")), "create without the right");
        assertDenied(status(post("/api/other-incomes"), as("FINANCE_INCOME_VIEW"), incomeBody("3")), "create without the right");
        assertEquals(before, auditLogs.count());
    }

    @Autowired private jakarta.persistence.EntityManager entityManager;

    /** Puts a row back to DRAFT behind the entity manager's back: flush what is pending first, then drop the cached entity so the service re-reads it. */
    private void resetStatus(String table, long id) {
        entityManager.flush();
        jdbc.update("update " + table + " set status = 'DRAFT' where id = ?", id);
        entityManager.clear();
    }
}
