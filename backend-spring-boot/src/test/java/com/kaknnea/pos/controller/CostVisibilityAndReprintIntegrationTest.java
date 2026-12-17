package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.UserRepository;
import java.math.BigDecimal;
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
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/** Cost reaches only COST_VIEW holders; an old receipt is reprinted only by someone who can view reports. */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class CostVisibilityAndReprintIntegrationTest {

    @Autowired private MockMvc mockMvc;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private jakarta.persistence.EntityManager em;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private UserRepository userRepository;
    @Autowired private ShiftRepository shiftRepository;
    @Autowired private BusinessSettingsRepository businessSettingsRepository;

    private Product product;
    private Shift shift;

    private static RequestPostProcessor as(String email, String... authorities) {
        return user(email).authorities(java.util.Arrays.stream(authorities).map(SimpleGrantedAuthority::new).toList());
    }

    @BeforeEach
    void setUp() {
        BusinessSettings settings = businessSettingsRepository.findFirstByOrderByIdAsc().orElseGet(BusinessSettings::new);
        if (settings.getId() == null) {
            settings.setBusinessName("Cost Shop");
            settings.setCurrency("USD");
            settings.setTaxRate(0);
        }
        settings.setTaxEnabled(false);
        settings.setRequireShiftForSales(true);
        settings.setLoyaltyEnabled(false);
        businessSettingsRepository.saveAndFlush(settings);
        Category category = new Category();
        category.setNameEn("Cost");
        category.setNameKm("Cost");
        category.setActive(true);
        category = categoryRepository.save(category);
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        product = new Product();
        product.setSku("CV-" + sfx);
        product.setBarcode("CVBC-" + sfx);
        product.setNameEn("Item " + sfx);
        product.setNameKm("Item");
        product.setPrice(new BigDecimal("20"));
        product.setCost(new BigDecimal("12.50"));
        product.setTaxEnabled(false);
        product.setTaxRate(0);
        product.setActive(true);
        product.setSellable(true);
        product.setTrackInventory(false);
        product.setCategory(category);
        product = productRepository.saveAndFlush(product);
        User cashier = userRepository.findByEmail("cashier@kaknnea.local").orElseThrow();
        shift = new Shift();
        shift.setOpenedBy(cashier);
        shift.setStatus("OPEN");
        shift.setOpeningCash(BigDecimal.ZERO);
        shift = shiftRepository.saveAndFlush(shift);
    }

    private Object cost(RequestPostProcessor who) throws Exception {
        String json = mockMvc.perform(get("/api/products/{id}", product.getId()).with(who)).andReturn().getResponse().getContentAsString();
        return JsonPath.read(json, "$.cost");
    }

    @Test
    void aCashierNeverReceivesTheProductCost_butAManagerAndAnAccountantDo() throws Exception {
        assertNull(cost(as("cashier@kaknnea.local", "PERM_POS_SALE", "PERM_POS_REGISTER_VIEW")));
        assertNotNull(cost(as("manager@kaknnea.local", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE", "PERM_COST_VIEW")));
        assertEquals(12.5, ((Number) cost(as("accountant@kaknnea.local", "PERM_REPORTS_VIEW", "PERM_COST_VIEW", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE"))).doubleValue());
    }

    @Test
    void theCostReportsNeedCostViewAsWellAsReportsView() throws Exception {
        for (String path : new String[] {"/api/reports/profit-loss", "/api/reports/cogs", "/api/reports/gross-profit", "/api/reports/purchase-cost"}) {
            int without = mockMvc.perform(get(path).param("from", "2026-01-01").param("to", "2026-01-02").with(as("a@x", "PERM_REPORTS_VIEW")))
                    .andReturn().getResponse().getStatus();
            assertEquals(403, without, path);
            int with = mockMvc.perform(get(path).param("from", "2026-01-01").param("to", "2026-01-02").with(as("a@x", "PERM_REPORTS_VIEW", "PERM_COST_VIEW")))
                    .andReturn().getResponse().getStatus();
            org.junit.jupiter.api.Assertions.assertNotEquals(403, with, path);
        }
    }

    // ── receipt reprint ────────────────────────────────────────────────

    private long paidSale() throws Exception {
        RequestPostProcessor cashier = as("cashier@kaknnea.local", "PERM_POS_SALE", "PERM_PAYMENT_PROCESS");
        String created = mockMvc.perform(post("/api/pos/sales").with(cashier).contentType(MediaType.APPLICATION_JSON)
                .content("{ \"lines\": [ { \"productId\": %d, \"quantity\": 1 } ] }".formatted(product.getId()))).andReturn().getResponse().getContentAsString();
        long id = ((Number) JsonPath.read(created, "$.id")).longValue();
        mockMvc.perform(post("/api/pos/sales/{id}/pay", id).with(cashier).contentType(MediaType.APPLICATION_JSON)
                .content("{ \"payments\": [ { \"method\": \"CASH\", \"amount\": 20 } ] }"));
        return id;
    }

    private int receipt(long id, RequestPostProcessor who) throws Exception {
        return mockMvc.perform(get("/api/pos/sales/{id}/receipt", id).with(who)).andReturn().getResponse().getStatus();
    }

    @Test
    void aCashierReprintsTodaysReceiptButAnOldOneOnlyWhenAuditing() throws Exception {
        long id = paidSale();
        RequestPostProcessor cashier = as("cashier@kaknnea.local", "PERM_POS_SALE");
        assertEquals(200, receipt(id, cashier));
        jdbc.update("update shifts set status = 'CLOSED' where id = ?", shift.getId());
        jdbc.update("update sales set created_at = date_sub(now(), interval 3 day) where id = ?", id);
        em.flush();
        em.clear(); // the next read must see the rows as the database now has them
        // AUDIT (default): allowed and logged
        jdbc.update("update system_settings set setting_value = 'AUDIT' where setting_key = 'security.enforcement_mode'");
        assertEquals(200, receipt(id, cashier));
        assertEquals(1, jdbc.queryForObject("select count(*) from permission_violations where `rule` = 'RECEIPT_REPRINT_LIMIT' and mode = 'AUDIT' and sale_id = ?", Integer.class, id));
        // ENFORCE: refused for the cashier, still allowed for a manager
        jdbc.update("update system_settings set setting_value = 'ENFORCE' where setting_key = 'security.enforcement_mode'");
        assertEquals(403, receipt(id, cashier));
        assertEquals(200, receipt(id, as("manager@kaknnea.local", "PERM_POS_SALE", "PERM_REPORTS_VIEW")));
    }
}
