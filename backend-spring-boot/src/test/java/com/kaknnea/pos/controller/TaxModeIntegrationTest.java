package com.kaknnea.pos.controller;

import static org.hamcrest.Matchers.is;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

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
import jakarta.persistence.EntityManager;
import java.math.BigDecimal;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.test.context.support.WithMockUser;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;

/**
 * The Item Tax / Global Tax mode switch (V143): two toggles that behave as a
 * single either/or choice — turning one on turns the other off — plus a third
 * state where both are off (no tax at all). {@link TaxSnapshotIntegrationTest}
 * already covers PER_ITEM mode (the default, via the legacy {@code taxEnabled}
 * alias) and the frozen-snapshot/refund/reprint guarantees; this covers the
 * new GLOBAL mode and the exclusivity/both-off behavior specifically.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class TaxModeIntegrationTest {

    private static final String CASHIER = "cashier@kaknnea.local";

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager entityManager;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private UserRepository userRepository;
    @Autowired private ShiftRepository shiftRepository;
    @Autowired private BusinessSettingsRepository businessSettingsRepository;

    private Category category;
    private Product coffee; // 100.00, own switch ON, own rate 10%
    private Product cake; // 100.00, own switch OFF, own rate 10% kept on file

    @BeforeEach
    void setUp() {
        BusinessSettings settings = businessSettingsRepository.findFirstByOrderByIdAsc()
                .orElseGet(BusinessSettings::new);
        if (settings.getId() == null) {
            settings.setBusinessName("Tax Mode Test Shop");
            settings.setCurrency("USD");
        }
        settings.setItemTaxModeEnabled(true);
        settings.setGlobalTaxModeEnabled(false);
        settings.setTaxRate(0);
        settings.setRequireShiftForSales(true);
        businessSettingsRepository.saveAndFlush(settings);

        category = new Category();
        category.setNameEn("Tax Mode Test");
        category.setNameKm("Tax Mode Test");
        category.setActive(true);
        category = categoryRepository.save(category);

        coffee = product("Coffee", true, 0.10);
        cake = product("Cake", false, 0.10);

        User cashier = userRepository.findByEmail(CASHIER)
                .orElseThrow(() -> new IllegalStateException("Seeded cashier@kaknnea.local not found"));
        Shift shift = new Shift();
        shift.setOpenedBy(cashier);
        shift.setStatus("OPEN");
        shift.setOpeningCash(BigDecimal.ZERO);
        shiftRepository.save(shift);
    }

    private Product product(String name, boolean taxEnabled, double taxRate) {
        String suffix = UUID.randomUUID().toString().substring(0, 8);
        Product product = new Product();
        product.setSku("TM-" + name + "-" + suffix);
        product.setBarcode("TMBC-" + name + "-" + suffix);
        product.setNameEn(name + " " + suffix);
        product.setNameKm(name);
        product.setPrice(new BigDecimal("100.00"));
        product.setCost(new BigDecimal("1.00"));
        product.setTaxEnabled(taxEnabled);
        product.setTaxRate(taxRate);
        product.setActive(true);
        product.setSellable(true);
        product.setCategory(category);
        return productRepository.saveAndFlush(product);
    }

    private void setTaxMode(String body) throws Exception {
        mockMvc.perform(put("/api/settings/tax")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body))
                .andExpect(status().isOk());
    }

    private long createSale(Product... products) throws Exception {
        StringBuilder lines = new StringBuilder();
        for (Product product : products) {
            if (lines.length() > 0) {
                lines.append(",");
            }
            lines.append("{ \"productId\": ").append(product.getId()).append(", \"quantity\": 1 }");
        }
        String response = mockMvc.perform(post("/api/pos/sales")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"lines\": [" + lines + "] }"))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(response, "$.id")).longValue();
    }

    private String sale(long saleId) throws Exception {
        entityManager.flush();
        entityManager.clear();
        return mockMvc.perform(get("/api/pos/sales/{id}", saleId))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
    }

    private static double num(String json, String path) {
        return ((Number) JsonPath.read(json, path)).doubleValue();
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE"})
    void itemTaxMode_isTheDefault_andBehavesExactlyAsPerItemAlwaysHas() throws Exception {
        long saleId = createSale(coffee, cake);

        String json = sale(saleId);
        assertEquals("PER_ITEM", JsonPath.read(json, "$.taxMode"));
        assertEquals(10.00, num(json, "$.taxAmount"), 0.001, "coffee 10% + cake untaxed");
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE"})
    void globalTaxMode_taxesEveryLineAtTheOneFlatRate_ignoringEachItemsOwnSwitchAndRate() throws Exception {
        setTaxMode("{ \"globalTaxModeEnabled\": true, \"taxRate\": 0.05 }");

        long saleId = createSale(coffee, cake);

        String json = sale(saleId);
        assertEquals("GLOBAL", JsonPath.read(json, "$.taxMode"));
        // Coffee (own rate 10%) and Cake (own switch OFF) are BOTH taxed at 5%.
        assertEquals(5.00, num(json, "$.lines[0].taxAmount"), 0.001);
        assertEquals(5.00, num(json, "$.lines[1].taxAmount"), 0.001);
        assertEquals(10.00, num(json, "$.taxAmount"), 0.001);
        assertEquals(0.05, num(json, "$.lines[0].taxRate"), 0.0001);
        assertEquals(0.05, num(json, "$.lines[1].taxRate"), 0.0001);

        // The catalog advertises the same flat rate for every product too, so
        // every app's cart preview agrees with what the backend will charge.
        mockMvc.perform(get("/api/products/pos-catalog").param("q", coffee.getNameEn()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[0].effectiveTaxRate", is(0.05)));
        mockMvc.perform(get("/api/products/pos-catalog").param("q", cake.getNameEn()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[0].effectiveTaxRate", is(0.05)));
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE"})
    void turningGlobalTaxOn_automaticallyTurnsItemTaxOff_andViceVersa() throws Exception {
        setTaxMode("{ \"globalTaxModeEnabled\": true, \"taxRate\": 0.05 }");
        mockMvc.perform(get("/api/settings/tax"))
                .andExpect(status().isOk())
                .andExpectAll(
                        jsonPath("$.globalTaxModeEnabled", is(true)),
                        jsonPath("$.itemTaxModeEnabled", is(false)));

        setTaxMode("{ \"itemTaxModeEnabled\": true }");
        mockMvc.perform(get("/api/settings/tax"))
                .andExpect(status().isOk())
                .andExpectAll(
                        jsonPath("$.itemTaxModeEnabled", is(true)),
                        jsonPath("$.globalTaxModeEnabled", is(false)));
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE"})
    void bothTogglesOff_chargesNoTaxAtAll() throws Exception {
        setTaxMode("{ \"itemTaxModeEnabled\": false }");
        mockMvc.perform(get("/api/settings/tax"))
                .andExpect(status().isOk())
                .andExpectAll(
                        jsonPath("$.itemTaxModeEnabled", is(false)),
                        jsonPath("$.globalTaxModeEnabled", is(false)),
                        jsonPath("$.taxEnabled", is(false)));

        long saleId = createSale(coffee, cake);

        String json = sale(saleId);
        assertEquals("NONE", JsonPath.read(json, "$.taxMode"));
        assertEquals(0.00, num(json, "$.taxAmount"), 0.001);
        assertEquals(200.00, num(json, "$.grandTotal"), 0.001);
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE"})
    void switchingModesAfterASale_leavesTheOldSaleFrozenAtItsOriginalMode() throws Exception {
        setTaxMode("{ \"globalTaxModeEnabled\": true, \"taxRate\": 0.05 }");
        long globalSaleId = createSale(coffee);
        String beforeSwitch = sale(globalSaleId);
        assertEquals(5.00, num(beforeSwitch, "$.taxAmount"), 0.001);

        // Switch to per-item, then raise the global rate — neither should move
        // the already-priced GLOBAL-mode sale.
        setTaxMode("{ \"itemTaxModeEnabled\": true }");
        setTaxMode("{ \"globalTaxModeEnabled\": true, \"taxRate\": 0.20 }");

        String after = sale(globalSaleId);
        assertEquals("GLOBAL", JsonPath.read(after, "$.taxMode"));
        assertEquals(5.00, num(after, "$.taxAmount"), 0.001, "frozen at the 5% it was actually sold at");

        long newSaleId = createSale(coffee);
        assertEquals(20.00, num(sale(newSaleId), "$.taxAmount"), 0.001, "a brand new sale picks up the new 20%");
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE"})
    void theOldLegacyTaxEnabledFlag_stillWorks_asAnAliasForItemTaxModeOnGlobalOff() throws Exception {
        setTaxMode("{ \"taxEnabled\": true }");
        mockMvc.perform(get("/api/settings/tax"))
                .andExpect(status().isOk())
                .andExpectAll(
                        jsonPath("$.itemTaxModeEnabled", is(true)),
                        jsonPath("$.globalTaxModeEnabled", is(false)));

        setTaxMode("{ \"taxEnabled\": false }");
        mockMvc.perform(get("/api/settings/tax"))
                .andExpect(status().isOk())
                .andExpectAll(
                        jsonPath("$.itemTaxModeEnabled", is(false)),
                        jsonPath("$.globalTaxModeEnabled", is(false)));
    }
}
