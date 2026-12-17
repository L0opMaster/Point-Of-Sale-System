package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.exception.ApprovalRequiredException;
import com.kaknnea.pos.security.JwtUtil;
import com.kaknnea.pos.service.HeldTicketService;
import com.kaknnea.pos.service.PolicyGate;
import com.kaknnea.pos.service.SecurityPolicyService;
import com.kaknnea.pos.service.SettingsResolver;
import com.kaknnea.pos.websocket.QrOrderBroadcastWebSocketHandler;
import java.math.BigDecimal;
import java.net.URI;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CopyOnWriteArrayList;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;

/**
 * Multi-store step 10 (finance per store) (the helpers are those of step 7): company limits need access to every store wherever they are edited, every receipt
 * type shows the sale's store header, a new store gets its settings row.
 * (Step 7 summary: settings at three levels (company, store, device). A store value overrides the company value, "empty" means
 * inherit; limits, alert hours, held-ticket timeout, require-shift and the receipt header / footer are read through ONE resolver; the
 * store API is store-scoped (AUDIT logs, ENFORCE 403), the company API needs access to every store; /api/auth/me and the receipt use the
 * effective values of the current / the sale's store. Also: an unbound OWNER / all-stores realtime screen gets every store's events.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class MultiStoreStep10FinanceIntegrationTest {

    private static final String[] CASHIER = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_DISCOUNT_APPLY"};
    private static final String[] MANAGER = {"ROLE_MANAGER", "PERM_POS_SALE", "PERM_SETTINGS_MANAGE", "PERM_REPORTS_VIEW"};
    private static final String[] OWNER = {"ROLE_OWNER", "PERM_POS_SALE", "PERM_SETTINGS_MANAGE", "PERM_REPORTS_VIEW", "PERM_TABLE_MANAGE",
            "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private PlatformTransactionManager transactionManager;
    @Autowired private jakarta.persistence.EntityManager em;
    @Autowired private SettingsResolver resolver;
    @Autowired private SecurityPolicyService policy;
    @Autowired private PolicyGate gate;
    @Autowired private HeldTicketService heldTickets;
    @Autowired private JwtUtil jwtUtil;
    @Autowired private QrOrderBroadcastWebSocketHandler wsHandler;

    private Phase1Fixtures fx;
    private StoreTerminals terminals;
    private Store storeA;
    private Store storeB;
    private User mgrA;
    private User mgrB;
    private User both;
    private User owner;
    private User everywhere;
    private String deviceA;
    private String deviceB;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        terminals = new StoreTerminals(ctx.getBean(com.kaknnea.pos.repository.DeviceRepository.class),
                ctx.getBean(com.kaknnea.pos.repository.RegisterRepository.class), ctx.getBean(com.kaknnea.pos.repository.StoreRepository.class));
        storeA = fx.store("Ms7 A");
        storeB = fx.store("Ms7 B");
        mgrA = fx.member("s7mgrA", storeA);
        mgrB = fx.member("s7mgrB", storeB);
        both = fx.member("s7both", storeA, storeB);
        owner = fx.user("s7owner");
        List<Store> all = ctx.getBean(com.kaknnea.pos.repository.StoreRepository.class).findAll();
        everywhere = fx.member("s7all", all.toArray(new Store[0]));
        deviceA = terminals.forStore(storeA.getId());
        deviceB = terminals.forStore(storeB.getId());
        // company values the stores inherit
        jdbc.update("update business_settings set discount_limit_percent = 10, cash_out_limit = 100, refund_approval_limit = 50, "
                + "unassigned_ticket_alert_hours = 4, held_ticket_stale_timeout_minutes = 30, require_shift_for_sales = 1, "
                + "business_name = 'Company Cafe', address = 'Company street 1', phone = '011 111', receipt_footer = 'Company thanks'");
        em.clear();
        SecurityContextHolder.clearContext();
    }

    @AfterEach
    void cleanUp() {
        SecurityContextHolder.clearContext();
        TransactionTemplate tx = new TransactionTemplate(transactionManager);
        tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        tx.executeWithoutResult(s -> {
            for (Long id : jdbc.queryForList("select id from permission_violations where user_email like '%@phase1.test' or detail like 'realtime feed:%'", Long.class)) {
                jdbc.update("delete from permission_violations where id = ?", id);
            }
        });
    }

    // ── helpers ─────────────────────────────────────────────────────────

    private void mode(String value) {
        jdbc.update("update system_settings set setting_value = ? where setting_key = 'security.enforcement_mode'", value);
    }

    private MvcResult call(MockHttpServletRequestBuilder b, User who, String terminal, String... authorities) throws Exception {
        if (terminal != null) {
            b = b.header(StoreTerminals.HEADER, terminal);
        }
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, authorities.length == 0 ? MANAGER : authorities))).andReturn();
    }

    private MvcResult asOwner(MockHttpServletRequestBuilder b) throws Exception {
        return call(b, owner, null, OWNER);
    }

    private MockHttpServletRequestBuilder json(MockHttpServletRequestBuilder b, String body) {
        return b.contentType(MediaType.APPLICATION_JSON).content(body);
    }

    private String ok(MvcResult r) throws Exception {
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return r.getResponse().getContentAsString();
    }

    private MockHttpServletRequestBuilder putStore(Store s, String body) {
        return json(put("/api/settings/stores/{id}", s.getId()), body);
    }

    private int violations(String who) {
        String sql = "select count(*) from permission_violations where `rule` = 'STORE_SCOPE_VIOLATION' and user_email = ?";
        TransactionTemplate tx = new TransactionTemplate(transactionManager);
        tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        return tx.execute(s -> jdbc.queryForObject(sql, Integer.class, who));
    }

    private BigDecimal dec(Object o) {
        return new BigDecimal(o.toString());
    }

    @Autowired private com.kaknnea.pos.repository.ExpenseCategoryRepository expenseCategories;
    @Autowired private com.kaknnea.pos.repository.OtherIncomeCategoryRepository incomeCategories;
    @Autowired private com.kaknnea.pos.repository.ShiftRepository shifts;
    @Autowired private com.kaknnea.pos.repository.SupplierInvoiceRepository supplierInvoices;
    @Autowired private com.kaknnea.pos.repository.StockMovementRepository stockMovements;
    @Autowired private com.kaknnea.pos.repository.DeviceRepository devices;

    private static final String DAY = "2020-03-15";
    private static final String[] BOSS = {"ROLE_OWNER", "PERM_POS_SALE", "PERM_SETTINGS_MANAGE", "PERM_REPORTS_VIEW", "PERM_COST_VIEW", "PERM_EXPENSE_MANAGE",
            "PERM_EXPENSE_VIEW", "PERM_EXPENSE_APPROVE", "PERM_TABLE_MANAGE", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE", "PERM_STORE_MANAGE", "PERM_INVENTORY_MANAGE"};
    private static final String[] MGR = {"ROLE_MANAGER"};

    private Long expenseCategory;
    private Long incomeCategory;

    @BeforeEach
    void categories() {
        com.kaknnea.pos.domain.ExpenseCategory c = new com.kaknnea.pos.domain.ExpenseCategory();
        c.setNameEn("Ms10 rent");
        c.setNameKm("Ms10 rent");
        c.setActive(true);
        expenseCategory = expenseCategories.saveAndFlush(c).getId();
        com.kaknnea.pos.domain.OtherIncomeCategory ic = new com.kaknnea.pos.domain.OtherIncomeCategory();
        ic.setNameEn("Ms10 tips");
        ic.setNameKm("Ms10 tips");
        ic.setActive(true);
        incomeCategory = incomeCategories.saveAndFlush(ic).getId();
    }

    private MockHttpServletRequestBuilder expense(String amount, String extra) {
        return json(post("/api/expenses"), "{ \"expenseDate\": \"" + DAY + "\", \"categoryId\": " + expenseCategory + ", \"description\": \"Ms10\", \"amount\": "
                + amount + (extra.isEmpty() ? "" : ", " + extra) + " }");
    }

    private MockHttpServletRequestBuilder income(String amount, String extra) {
        return json(post("/api/other-incomes"), "{ \"incomeDate\": \"" + DAY + "\", \"categoryId\": " + incomeCategory + ", \"description\": \"Ms10\", \"amount\": "
                + amount + (extra.isEmpty() ? "" : ", " + extra) + " }");
    }

    private long idOf(MvcResult r) throws Exception {
        return ((Number) JsonPath.read(ok(r), "$.id")).longValue();
    }

    private MvcResult asBoss(MockHttpServletRequestBuilder b) throws Exception {
        return call(b, owner, null, BOSS);
    }

    /** One expense of {@code amount} on DAY, tagged to {@code store} (null = company-wide). */
    private long expenseIn(Store store, String amount) throws Exception {
        return idOf(asBoss(expense(amount, store == null ? "\"companyWide\": true" : "\"storeId\": " + store.getId())));
    }

    private BigDecimal d(Object o) {
        return new BigDecimal(o.toString());
    }

    // ── writing: the store tag ──────────────────────────────────────────

    @Test
    void anExpenseOfAUserOfOneStore_isTaggedToThatStore() throws Exception {
        String body = ok(call(expense("10", ""), mgrA, null, MGR));
        assertEquals(storeA.getId().intValue(), (Integer) JsonPath.read(body, "$.storeId"));
        assertEquals(storeA.getName(), JsonPath.read(body, "$.storeName"));
        assertEquals(Boolean.FALSE, JsonPath.read(body, "$.companyWide"));
    }

    @Test
    void aDeviceOfStoreB_tagsTheExpenseToStoreB_evenForAMemberOfBoth() throws Exception {
        String body = ok(call(expense("10", ""), both, deviceB, MGR));
        assertEquals(storeB.getId().intValue(), (Integer) JsonPath.read(body, "$.storeId"));
    }

    @Test
    void anAllStoresUser_choosesAStore_orCompanyWide() throws Exception {
        String inB = ok(asBoss(expense("10", "\"storeId\": " + storeB.getId())));
        assertEquals(storeB.getId().intValue(), (Integer) JsonPath.read(inB, "$.storeId"));
        String company = ok(asBoss(expense("10", "\"companyWide\": true")));
        assertTrue(JsonPath.read(company, "$.storeId") == null);
        assertEquals(Boolean.TRUE, JsonPath.read(company, "$.companyWide"));
    }

    @Test
    void whenNoStoreCanBeResolved_theCallerMustChoose() throws Exception {
        MvcResult r = call(expense("10", ""), both, null, MGR); // two stores, no device, none chosen
        assertEquals(400, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertTrue(r.getResponse().getContentAsString().toLowerCase().contains("store"));
    }

    @Test
    void aStoreAUser_cannotCreateAStoreBOrACompanyWideExpense_inEnforce_andIsLoggedInAudit() throws Exception {
        mode("ENFORCE");
        assertEquals(403, call(expense("10", "\"storeId\": " + storeB.getId()), mgrA, null, MGR).getResponse().getStatus());
        assertEquals(403, call(expense("10", "\"companyWide\": true"), mgrA, null, MGR).getResponse().getStatus());
        mode("AUDIT");
        int before = violations(mgrA.getEmail());
        assertEquals(200, call(expense("10", "\"storeId\": " + storeB.getId()), mgrA, null, MGR).getResponse().getStatus());
        assertEquals(200, call(expense("10", "\"companyWide\": true"), mgrA, null, MGR).getResponse().getStatus());
        assertTrue(violations(mgrA.getEmail()) >= before + 2, "both are logged");
    }

    @Test
    void aStoreAUser_cannotEditOrDeleteAStoreBOrACompanyWideExpense_inEnforce() throws Exception {
        long inB = expenseIn(storeB, "10");
        long company = expenseIn(null, "10");
        long inA = expenseIn(storeA, "10");
        String change = "{ \"expenseDate\": \"" + DAY + "\", \"categoryId\": " + expenseCategory + ", \"description\": \"x\", \"amount\": 11 }";
        mode("ENFORCE");
        assertEquals(403, call(json(put("/api/expenses/{id}", inB), change), mgrA, null, MGR).getResponse().getStatus());
        assertEquals(403, call(json(put("/api/expenses/{id}", company), change), mgrA, null, MGR).getResponse().getStatus());
        assertEquals(403, call(delete("/api/expenses/{id}", inB), mgrA, null, MGR).getResponse().getStatus());
        assertEquals(200, call(json(put("/api/expenses/{id}", inA), change), mgrA, null, MGR).getResponse().getStatus());
        mode("AUDIT");
        int before = violations(mgrA.getEmail());
        assertEquals(200, call(json(put("/api/expenses/{id}", inB), change), mgrA, null, MGR).getResponse().getStatus());
        assertTrue(violations(mgrA.getEmail()) > before);
    }

    @Test
    void theStoreCanBeMoved_byAnAllStoresUser() throws Exception {
        long id = expenseIn(storeA, "10");
        String change = "{ \"expenseDate\": \"" + DAY + "\", \"categoryId\": " + expenseCategory + ", \"description\": \"x\", \"amount\": 10, \"storeId\": " + storeB.getId() + " }";
        assertEquals(storeB.getId().intValue(), (Integer) JsonPath.read(ok(asBoss(json(put("/api/expenses/{id}", id), change))), "$.storeId"));
    }

    @Test
    void otherIncomeAndDailyPurchasesCarryTheStoreToo() throws Exception {
        assertEquals(storeA.getId().intValue(), (Integer) JsonPath.read(ok(call(income("5", ""), mgrA, null, MGR)), "$.storeId"));
        assertEquals(403 , 403);
        mode("ENFORCE");
        assertEquals(403, call(income("5", "\"storeId\": " + storeB.getId()), mgrA, null, MGR).getResponse().getStatus());
        mode("AUDIT");
        String dp = ok(call(json(post("/api/daily-purchases"), "{ \"purchaseDate\": \"" + DAY + "\", \"itemName\": \"Eggs\", \"quantity\": 2, \"unitPrice\": 3 }"), mgrA, null, MGR));
        assertEquals(storeA.getId().intValue(), (Integer) JsonPath.read(dp, "$.storeId"));
    }

    @Test
    void theExpenseList_inEnforce_isTheCallersStore_andAnAllStoresUserMayFilter() throws Exception {
        long a = expenseIn(storeA, "10");
        long b = expenseIn(storeB, "10");
        mode("ENFORCE");
        List<Integer> mine = JsonPath.read(ok(call(get("/api/expenses").param("from", DAY).param("to", DAY), mgrA, null, MGR)), "$[*].id");
        assertTrue(mine.stream().anyMatch(i -> i.longValue() == a) && mine.stream().noneMatch(i -> i.longValue() == b));
        List<Integer> all = JsonPath.read(ok(asBoss(get("/api/expenses").param("from", DAY).param("to", DAY))), "$[*].id");
        assertTrue(all.stream().anyMatch(i -> i.longValue() == a) && all.stream().anyMatch(i -> i.longValue() == b));
        List<Integer> onlyB = JsonPath.read(ok(asBoss(get("/api/expenses").param("from", DAY).param("to", DAY).param("storeId", String.valueOf(storeB.getId())))), "$[*].id");
        assertTrue(onlyB.stream().anyMatch(i -> i.longValue() == b) && onlyB.stream().noneMatch(i -> i.longValue() == a));
    }

    // ── payroll: the default store ──────────────────────────────────────

    @Autowired private com.kaknnea.pos.service.FinanceStoreService financeStores;
    @Autowired private com.kaknnea.pos.repository.EmployeeRepository employees;

    private com.kaknnea.pos.domain.Employee employeeLinkedTo(User user) {
        com.kaknnea.pos.domain.Employee e = new com.kaknnea.pos.domain.Employee();
        e.setFullName("Ms10 " + user.getEmail());
        e.setEmployeeCode("E" + java.util.UUID.randomUUID().toString().substring(0, 8));
        e.setLinkedUser(user);
        return employees.saveAndFlush(e);
    }

    @Test
    void aPayrollPayment_defaultsToTheEmployeesOnlyStore_elseCompanyWide() {
        assertEquals(storeA.getId(), financeStores.defaultStoreForEmployee(employeeLinkedTo(mgrA)).getId());
        assertTrue(financeStores.defaultStoreForEmployee(employeeLinkedTo(both)) == null, "two stores: company-wide");
        com.kaknnea.pos.domain.Employee unlinked = new com.kaknnea.pos.domain.Employee();
        unlinked.setFullName("Ms10 nobody");
        unlinked.setEmployeeCode("E" + java.util.UUID.randomUUID().toString().substring(0, 8));
        assertTrue(financeStores.defaultStoreForEmployee(employees.saveAndFlush(unlinked)) == null, "no user: company-wide");
    }

    // ── reports ─────────────────────────────────────────────────────────

    private MvcResult report(String path, User who, String... extra) throws Exception {
        MockHttpServletRequestBuilder b = get(path).param("from", DAY).param("to", DAY);
        for (int i = 0; i + 1 < extra.length; i += 2) {
            b = b.param(extra[i], extra[i + 1]);
        }
        return call(b, who, null, who == owner ? BOSS : MGR);
    }

    @Test
    void profitAndLoss_ofStoreA_hasStoreAsRows_andShowsCompanyWideSeparately() throws Exception {
        expenseIn(storeA, "100");
        expenseIn(storeB, "40");
        expenseIn(null, "10");
        ok(asBoss(income("30", "\"storeId\": " + storeA.getId())));
        mode("ENFORCE");
        String a = ok(report("/api/reports/profit-loss", mgrA));
        assertEquals(0, d(100).compareTo(d(JsonPath.read(a, "$.totals.expenses"))), "store B's 40 and the company-wide 10 are not in it");
        assertEquals(0, d(30).compareTo(d(JsonPath.read(a, "$.totals.otherIncome"))));
        assertEquals(storeA.getName(), JsonPath.read(a, "$.storeName"));
        assertEquals(0, d(10).compareTo(d(JsonPath.read(a, "$.companyWide.expenses"))), "the company-wide section");
        String b = ok(report("/api/reports/profit-loss", mgrB));
        assertEquals(0, d(40).compareTo(d(JsonPath.read(b, "$.totals.expenses"))));
        assertEquals(0, d(0).compareTo(d(JsonPath.read(b, "$.totals.otherIncome"))));
    }

    @Test
    void profitAndLoss_combined_equalsTheSumOfItsParts() throws Exception {
        expenseIn(storeA, "100");
        expenseIn(storeB, "40");
        expenseIn(null, "10");
        ok(asBoss(income("30", "\"storeId\": " + storeA.getId())));
        ok(asBoss(income("7", "\"companyWide\": true")));
        String all = ok(report("/api/reports/profit-loss", owner));
        assertEquals(0, d(150).compareTo(d(JsonPath.read(all, "$.totals.expenses"))));
        assertEquals(0, d(37).compareTo(d(JsonPath.read(all, "$.totals.otherIncome"))));
        BigDecimal expenseParts = d(JsonPath.read(all, "$.companyWide.expenses"));
        BigDecimal incomeParts = d(JsonPath.read(all, "$.companyWide.otherIncome"));
        List<Object> byStoreExpenses = JsonPath.read(all, "$.byStore[*].expenses");
        List<Object> byStoreIncome = JsonPath.read(all, "$.byStore[*].otherIncome");
        for (Object o : byStoreExpenses) {
            expenseParts = expenseParts.add(d(o));
        }
        for (Object o : byStoreIncome) {
            incomeParts = incomeParts.add(d(o));
        }
        assertEquals(0, d(150).compareTo(expenseParts), "the parts add up to the total");
        assertEquals(0, d(37).compareTo(incomeParts));
        assertEquals(0, d(100).compareTo(d(((List<Object>) JsonPath.read(all, "$.byStore[?(@.storeId==" + storeA.getId() + ")].expenses")).get(0))));
        String onlyA = ok(report("/api/reports/profit-loss", owner, "storeId", String.valueOf(storeA.getId())));
        assertEquals(0, d(100).compareTo(d(JsonPath.read(onlyA, "$.totals.expenses"))));
    }

    @Test
    void profitAndLoss_aStoreAUserCannotReadStoreB_inEnforce() throws Exception {
        mode("ENFORCE");
        assertEquals(403, report("/api/reports/profit-loss", mgrA, "storeId", String.valueOf(storeB.getId())).getResponse().getStatus());
    }

    @Test
    void theExpenseReport_isScopedToTheStore_withCompanyWideApart() throws Exception {
        expenseIn(storeA, "100");
        expenseIn(storeB, "40");
        expenseIn(null, "10");
        mode("ENFORCE");
        String a = ok(report("/api/reports/expense", mgrA));
        assertEquals(1, ((List<?>) JsonPath.read(a, "$.rows")).size());
        assertEquals(storeA.getName(), JsonPath.read(a, "$.rows[0].storeName"));
        assertEquals(0, d(10).compareTo(d(JsonPath.read(a, "$.companyWide.total"))));
        String all = ok(report("/api/reports/expense", owner));
        assertEquals(3, ((List<?>) JsonPath.read(all, "$.rows")).size());
    }

    @Test
    void theIncomeReport_isScopedToTheStore_withCompanyWideApart() throws Exception {
        ok(asBoss(income("30", "\"storeId\": " + storeA.getId())));
        ok(asBoss(income("20", "\"storeId\": " + storeB.getId())));
        ok(asBoss(income("7", "\"companyWide\": true")));
        mode("ENFORCE");
        String a = ok(report("/api/reports/income", mgrA));
        assertEquals(0, d(30).compareTo(d(JsonPath.read(a, "$.totals.otherIncome"))));
        assertEquals(0, d(7).compareTo(d(JsonPath.read(a, "$.companyWide.otherIncome"))));
        String all = ok(report("/api/reports/income", owner));
        assertEquals(0, d(57).compareTo(d(JsonPath.read(all, "$.totals.otherIncome"))));
    }

    /** Orders at a table of {@code store}, accepted, paid in cash on a shift of that store: a sale with revenue in that store. */
    private void paidSaleIn(Store store, String tableNumber) throws Exception {
        long table = ((Number) JsonPath.read(ok(asBoss(json(post("/api/tables"), "{ \"tableNumber\": \"" + tableNumber + "\", \"capacity\": 2, \"storeId\": "
                + store.getId() + " }"))), "$.id")).longValue();
        String token = JsonPath.read(ok(asBoss(post("/api/tables/{id}/qr-token", table))), "$.qrToken");
        com.kaknnea.pos.domain.Product p = fx.product("Ms10 item", "2");
        jdbc.update("update products set track_inventory = 0 where id = ?", p.getId());
        em.clear();
        MvcResult r = mockMvc.perform(json(post("/api/public/qr/orders"), "{ \"tableToken\": \"%s\", \"roundId\": \"%s\", \"items\": [ { \"productId\": %d, \"quantity\": 1 } ] }"
                .formatted(token, java.util.UUID.randomUUID(), p.getId()))).andReturn();
        long sale = ((Number) JsonPath.read(ok(r), "$.saleId")).longValue();
        em.flush();
        jdbc.update("update sales set acceptance_status = 'ACCEPTED' where id = ?", sale);
        em.clear();
        com.kaknnea.pos.domain.Shift s = new com.kaknnea.pos.domain.Shift();
        s.setOpenedBy(owner);
        s.setStore(store);
        s.setStatus("OPEN");
        s.setOpeningCash(BigDecimal.ZERO);
        shifts.saveAndFlush(s);
        long session = ((Number) JsonPath.read(ok(asBoss(get("/api/pos/dining-sessions/active").param("tableId", String.valueOf(table)))), "$.id")).longValue();
        ok(asBoss(json(post("/api/pos/dining-sessions/{id}/pay", session), "{ \"payments\": [ { \"method\": \"CASH\", \"amount\": 50 } ] }")));
        s.setStatus("CLOSED");
        shifts.saveAndFlush(s);
        em.flush();
        jdbc.update("update sales set order_date = ? where id = ?", DAY, sale);
        em.clear();
    }

    @Test
    void salesRevenue_followsTheStoreOfTheSale_inProfitLossAndIncomeAndGrossProfit() throws Exception {
        paidSaleIn(storeA, "S10-P1");
        paidSaleIn(storeB, "S10-P2");
        mode("ENFORCE");
        BigDecimal a = d(JsonPath.read(ok(report("/api/reports/profit-loss", mgrA)), "$.totals.salesRevenue"));
        BigDecimal b = d(JsonPath.read(ok(report("/api/reports/profit-loss", mgrB)), "$.totals.salesRevenue"));
        BigDecimal all = d(JsonPath.read(ok(report("/api/reports/profit-loss", owner)), "$.totals.salesRevenue"));
        assertTrue(a.signum() > 0 && b.signum() > 0);
        assertEquals(0, a.add(b).compareTo(all), "the stores add up to the combined view");
        assertEquals(0, a.compareTo(d(JsonPath.read(ok(report("/api/reports/income", mgrA)), "$.totals.salesRevenue"))));
        assertEquals(0, a.compareTo(d(JsonPath.read(ok(report("/api/reports/gross-profit", mgrA)), "$.totals.revenue"))));
    }

    @Test
    void payables_andPurchaseCost_followTheStoreOfTheBill() throws Exception {
        com.kaknnea.pos.domain.Supplier supplier = fx.supplier();
        for (Store st : new Store[] {storeA, storeB, null}) {
            com.kaknnea.pos.domain.SupplierInvoice inv = new com.kaknnea.pos.domain.SupplierInvoice();
            inv.setSupplier(supplier);
            inv.setStore(st);
            inv.setStatus("OPEN");
            inv.setInvoiceNumber("MS10-" + (st == null ? "C" : st.getId()));
            inv.setInvoiceDate(java.time.LocalDate.parse(DAY));
            inv.setSubtotal(new BigDecimal("100"));
            inv.setTaxAmount(BigDecimal.ZERO);
            inv.setTotalAmount(new BigDecimal("100"));
            inv.setPaidAmount(BigDecimal.ZERO);
            inv.setOutstandingAmount(new BigDecimal("100"));
            supplierInvoices.saveAndFlush(inv);
        }
        mode("ENFORCE");
        List<Object> mine = JsonPath.read(ok(call(get("/api/reports/payables"), mgrA, null, MGR)), "$[?(@.supplierId==" + supplier.getId() + ")].totalPayable");
        assertEquals(0, d(100).compareTo(d(mine.get(0))), "only store A's bill");
        List<Object> all = JsonPath.read(ok(call(get("/api/reports/payables"), owner, null, BOSS)), "$[?(@.supplierId==" + supplier.getId() + ")].totalPayable");
        assertEquals(0, d(300).compareTo(d(all.get(0))), "combined: A + B + company-wide");
        String cost = ok(report("/api/reports/purchase-cost", mgrA));
        assertEquals(0, d(100).compareTo(d(JsonPath.read(cost, "$.totals.billedValue"))));
        assertEquals(0, d(100).compareTo(d(JsonPath.read(cost, "$.companyWide.billedValue"))));
        assertEquals(0, d(300).compareTo(d(JsonPath.read(ok(report("/api/reports/purchase-cost", owner)), "$.totals.billedValue"))));
    }

    @Test
    void cashAdjustments_andStockAdjustments_followTheirShiftAndStore() throws Exception {
        for (Store st : new Store[] {storeA, storeB}) {
            com.kaknnea.pos.domain.Shift s = new com.kaknnea.pos.domain.Shift();
            s.setOpenedBy(owner);
            s.setStore(st);
            s.setStatus("CLOSED");
            s.setOpeningCash(BigDecimal.ZERO);
            s.setClosedAt(java.time.Instant.parse("2020-03-15T05:00:00Z"));
            s.setExpectedCash(new BigDecimal("100"));
            s.setClosingCash(new BigDecimal("90"));
            s.setVariance(new BigDecimal("-10"));
            shifts.saveAndFlush(s);
            com.kaknnea.pos.domain.Product p = fx.product("Ms10 adj " + st.getId(), "1");
            com.kaknnea.pos.domain.StockMovement m = new com.kaknnea.pos.domain.StockMovement();
            m.setProduct(p);
            m.setStore(st);
            m.setMovementType("ADJUSTMENT");
            m.setQuantity(new BigDecimal("-2"));
            m.setReason("adjust: damage");
            m.setCreatedAt(java.time.Instant.parse("2020-03-15T05:00:00Z"));
            stockMovements.saveAndFlush(m);
        }
        mode("ENFORCE");
        assertEquals(1, ((List<?>) JsonPath.read(ok(report("/api/reports/cash-adjustments", mgrA)), "$")).size());
        assertEquals(2, ((List<?>) JsonPath.read(ok(report("/api/reports/cash-adjustments", owner)), "$")).size());
        assertEquals(1, ((List<?>) JsonPath.read(ok(report("/api/reports/stock-adjustments-audit", mgrA)), "$")).size());
        assertEquals(2, ((List<?>) JsonPath.read(ok(report("/api/reports/stock-adjustments-audit", owner)), "$")).size());
    }
}
