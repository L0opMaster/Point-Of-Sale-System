package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.exception.ApprovalRequiredException;
import com.kaknnea.pos.service.PolicyGate;
import com.kaknnea.pos.service.SecurityPolicyService;
import java.math.BigDecimal;
import java.util.List;
import java.util.UUID;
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
import org.springframework.transaction.annotation.Transactional;

/**
 * Multi-store step 10, ONE-STORE database: the finance writes and the finance reports give the same totals as before the store tag - and
 * the reports carry no per-store sections. Uses only the old APIs (a request with no store fields), so the same class runs unchanged
 * against the code as it was before Step 10: the proof that a one-store shop sees no difference. (The shared test database holds exactly one committed store.)
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class MultiStoreStep10SingleStoreAsTodayIntegrationTest {

    private static final String[] MGR = {"ROLE_MANAGER"};
    private static final String[] OWNER = {"ROLE_OWNER", "PERM_POS_SALE", "PERM_SETTINGS_MANAGE", "PERM_REPORTS_VIEW", "PERM_TABLE_MANAGE", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private jakarta.persistence.EntityManager em;
    @Autowired private SecurityPolicyService policy;
    @Autowired private PolicyGate gate;

    private Phase1Fixtures fx;
    private User cashier;
    private User owner;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        assertEquals(1, ctx.getBean(com.kaknnea.pos.repository.StoreRepository.class).findAll().size(), "needs a one-store database");
        cashier = fx.user("s7one-cashier");
        owner = fx.user("s7one-owner");
        jdbc.update("update business_settings set discount_limit_percent = 8, cash_out_limit = 70, refund_approval_limit = 40, "
                + "business_name = 'Solo Cafe', address = 'Solo street', phone = '099', receipt_footer = 'Solo thanks'");
        em.clear();
        SecurityContextHolder.clearContext();
    }

    @AfterEach
    void clear() {
        SecurityContextHolder.clearContext();
    }

    private String body(MockHttpServletRequestBuilder b, User who, String... authorities) throws Exception {
        MvcResult r = mockMvc.perform(b.with(Phase1Fixtures.as(who, authorities))).andReturn();
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return r.getResponse().getContentAsString();
    }

    private void mode(String m) {
        jdbc.update("update system_settings set setting_value = ? where setting_key = 'security.enforcement_mode'", m);
    }

    @Autowired private com.kaknnea.pos.repository.ExpenseCategoryRepository expenseCategories;
    @Autowired private com.kaknnea.pos.repository.OtherIncomeCategoryRepository incomeCategories;

    private static final String DAY = "2020-03-15";

    private String sendJson(MockHttpServletRequestBuilder b, String body, User who, String... authorities) throws Exception {
        return body(b.contentType(MediaType.APPLICATION_JSON).content(body), who, authorities);
    }

    @Test
    void financeTotals_areTheSameAsBefore_inAuditAndEnforce_andReportsHaveNoStoreSections() throws Exception {
        com.kaknnea.pos.domain.ExpenseCategory c = new com.kaknnea.pos.domain.ExpenseCategory();
        c.setNameEn("Solo rent");
        c.setNameKm("Solo rent");
        c.setActive(true);
        long cat = expenseCategories.saveAndFlush(c).getId();
        com.kaknnea.pos.domain.OtherIncomeCategory ic = new com.kaknnea.pos.domain.OtherIncomeCategory();
        ic.setNameEn("Solo tips");
        ic.setNameKm("Solo tips");
        ic.setActive(true);
        long icat = incomeCategories.saveAndFlush(ic).getId();
        for (String m : List.of("AUDIT", "ENFORCE")) {
            mode(m);
            sendJson(post("/api/expenses"), "{ \"expenseDate\": \"" + DAY + "\", \"categoryId\": " + cat + ", \"description\": \"rent\", \"amount\": 100 }", cashier, MGR);
            sendJson(post("/api/other-incomes"), "{ \"incomeDate\": \"" + DAY + "\", \"categoryId\": " + icat + ", \"description\": \"tip\", \"amount\": 30 }", cashier, MGR);
            sendJson(post("/api/daily-purchases"), "{ \"purchaseDate\": \"" + DAY + "\", \"itemName\": \"Eggs\", \"quantity\": 2, \"unitPrice\": 3 }", cashier, MGR);
        }
        for (String m : List.of("AUDIT", "ENFORCE")) {
            mode(m);
            String pl = body(get("/api/reports/profit-loss").param("from", DAY).param("to", DAY), cashier, MGR);
            assertEquals(0, new BigDecimal("200").compareTo(new BigDecimal(JsonPath.read(pl, "$.totals.expenses").toString())), m);
            assertEquals(0, new BigDecimal("60").compareTo(new BigDecimal(JsonPath.read(pl, "$.totals.otherIncome").toString())), m);
            assertEquals(0, new BigDecimal("12").compareTo(new BigDecimal(JsonPath.read(pl, "$.totals.dailyPurchases").toString())), m);
            assertEquals(false, pl.contains("byStore") && !pl.contains("\"byStore\":null"), "a one-store shop's profit and loss has no per-store breakdown: " + m);
            assertEquals(false, pl.contains("\"companyWide\":{"), "and no company-wide section: " + m);
            String ex = body(get("/api/reports/expense").param("from", DAY).param("to", DAY), cashier, MGR);
            assertEquals(0, new BigDecimal("200").compareTo(new BigDecimal(JsonPath.read(ex, "$.totals.totalAmount").toString())), m);
            assertEquals(false, ex.contains("\"companyWide\":{"), m);
            String inc = body(get("/api/reports/income").param("from", DAY).param("to", DAY), cashier, MGR);
            assertEquals(0, new BigDecimal("60").compareTo(new BigDecimal(JsonPath.read(inc, "$.totals.otherIncome").toString())), m);
            assertEquals(false, inc.contains("\"companyWide\":{"), m);
            List<Integer> listed = JsonPath.read(body(get("/api/expenses").param("from", DAY).param("to", DAY), cashier, MGR), "$[*].id");
            assertEquals(2, listed.size(), m);
        }
    }
}
