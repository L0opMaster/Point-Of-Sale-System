package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.ProductionRecipe;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.Supplier;
import com.kaknnea.pos.domain.Unit;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.UnitRepository;
import com.kaknnea.pos.repository.UserRepository;
import java.math.BigDecimal;
import java.time.LocalDate;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.http.MediaType;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.annotation.Transactional;

/**
 * The per-unit rule: a unit whose {@code allows_fraction} flag is false (EACH, BOX, ... after V162) only takes whole
 * quantities wherever a user enters one; a unit that allows fractions (KG) takes up to 3 decimals. A product without a unit
 * has no rule. Each path is tested with a whole-only product (a fraction must be rejected, and nothing may change) and a
 * fractional product (the same request must work).
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class UnitFractionRuleIntegrationTest {

    private static final String[] ALL = {"ROLE_OWNER", "ROLE_CASHIER", "PERM_INVENTORY_MANAGE", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE",
            "PERM_INV_TRANSFERS_VIEW", "PERM_INV_TRANSFERS_CREATE", "PERM_INV_TRANSFERS_COMPLETE", "PERM_INV_TRANSFERS_CANCEL", "PERM_PURCHASE_MANAGE", "PERM_POS_SALE", "PERM_REPORTS_VIEW", "PERM_SETTINGS_MANAGE"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private UnitRepository unitRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private UserRepository userRepository;
    @Autowired private ShiftRepository shiftRepository;
    @Autowired private BusinessSettingsRepository businessSettingsRepository;

    private Phase1Fixtures fx;
    private Store storeA;
    private Store storeB;
    private User user;
    private Unit each;
    private Unit kg;
    private Product whole;
    private Product fractional;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        storeA = fx.store("Unit A");
        storeB = fx.store("Unit B");
        user = fx.member("unitUser", storeA, storeB);
        each = unitRepository.findByCode("EACH").orElseThrow();
        kg = unitRepository.findByCode("KG").orElseThrow();
        whole = unitProduct("Whole", each);
        fractional = unitProduct("Weighed", kg);
        fx.stock(whole, storeA, "50");
        fx.stock(fractional, storeA, "50");
    }

    private Product unitProduct(String name, Unit unit) {
        Product p = fx.product(name, "2");
        p.setSaleUnit(unit);
        p.setPurchaseUnit(unit);
        p.setStockUnit(unit);
        return productRepository.saveAndFlush(p);
    }

    private MvcResult call(MockHttpServletRequestBuilder b, String body) throws Exception {
        if (body != null) {
            b = b.contentType(MediaType.APPLICATION_JSON).content(body);
        }
        return mockMvc.perform(b.with(Phase1Fixtures.as(user, ALL))).andReturn();
    }

    private int status(MockHttpServletRequestBuilder b, String body) throws Exception {
        return call(b, body).getResponse().getStatus();
    }

    // ── the flag itself ─────────────────────────────────────────────────────────

    @Test
    void v162MakesTheCountUnitsWholeOnly_andWeightAndVolumeUnitsKeepFractions() {
        assertEquals(false, each.isAllowsFraction());
        for (String code : new String[] {"BOX", "CASE", "PACK", "BOTTLE"}) {
            assertEquals(false, unitRepository.findByCode(code).orElseThrow().isAllowsFraction(), code);
        }
        for (String code : new String[] {"KG", "G", "L", "ML"}) {
            assertEquals(true, unitRepository.findByCode(code).orElseThrow().isAllowsFraction(), code);
        }
    }

    @Test
    void theUnitApiExposesTheFlag_andANewCountUnitDefaultsToWholeOnly() throws Exception {
        String list = call(get("/api/units").param("size", "100"), null).getResponse().getContentAsString();
        java.util.List<Boolean> eachFlag = JsonPath.read(list, "$.content[?(@.code == 'EACH')].allowsFraction");
        java.util.List<Boolean> kgFlag = JsonPath.read(list, "$.content[?(@.code == 'KG')].allowsFraction");
        assertEquals(false, eachFlag.get(0));
        assertEquals(true, kgFlag.get(0));

        String code = "T" + Long.toString(System.nanoTime(), 36).toUpperCase();
        String body = "{\"code\":\"%s\",\"nameEn\":\"Tray\",\"nameKm\":\"Tray\",\"symbol\":\"tr\",\"baseUnitGroup\":\"COUNT\",\"baseUnit\":true,\"conversionFactor\":1}"
                .formatted(code);
        MvcResult created = call(post("/api/units"), body);
        assertEquals(200, created.getResponse().getStatus(), created.getResponse().getContentAsString());
        assertEquals(false, JsonPath.read(created.getResponse().getContentAsString(), "$.allowsFraction"));
        long id = ((Number) JsonPath.read(created.getResponse().getContentAsString(), "$.id")).longValue();

        // an administrator can change it
        MvcResult changed = call(put("/api/units/{id}", id), body.replace("\"baseUnit\":true", "\"baseUnit\":true,\"allowsFraction\":true"));
        assertEquals(200, changed.getResponse().getStatus(), changed.getResponse().getContentAsString());
        assertEquals(true, JsonPath.read(changed.getResponse().getContentAsString(), "$.allowsFraction"));
    }

    // ── stock-in, adjustments, counts ───────────────────────────────────────────

    private int stockIn(Product p, String qty) throws Exception {
        return status(post("/api/inventory/stocks/in"), "{\"productId\":%d,\"storeId\":%d,\"quantity\":%s}".formatted(p.getId(), storeA.getId(), qty));
    }

    private int adjust(Product p, String qty) throws Exception {
        return status(post("/api/inventory/stocks/adjust"), "{\"productId\":%d,\"storeId\":%d,\"quantity\":%s}".formatted(p.getId(), storeA.getId(), qty));
    }

    @Test
    void stockIn_aFractionIsRefusedForAWholeUnit_andAcceptedForKilograms() throws Exception {
        assertEquals(400, stockIn(whole, "2.5"));
        assertEquals(0, fx.qty(whole, storeA).compareTo(new BigDecimal("50")));
        assertEquals(200, stockIn(whole, "3"));
        assertEquals(200, stockIn(fractional, "2.5"));
    }

    @Test
    void adjust_aFractionIsRefusedForAWholeUnit_andAcceptedForKilograms() throws Exception {
        assertEquals(400, adjust(whole, "-2.5"));
        assertEquals(0, fx.qty(whole, storeA).compareTo(new BigDecimal("50")));
        assertEquals(200, adjust(whole, "-2"));
        assertEquals(200, adjust(fractional, "-2.5"));
    }

    // ── transfers ───────────────────────────────────────────────────────────────

    private int transfer(Product p, String qty) throws Exception {
        return status(post("/api/inventory/transfers"),
                "{\"fromStoreId\":%d,\"toStoreId\":%d,\"lines\":[{\"productId\":%d,\"quantity\":%s}]}".formatted(storeA.getId(), storeB.getId(), p.getId(), qty));
    }

    @Test
    void transfer_aFractionIsRefusedForAWholeUnit_andAcceptedForKilograms() throws Exception {
        int before = fx.count("select count(*) from stock_transfers");
        assertEquals(400, transfer(whole, "1.5"));
        assertEquals(before, fx.count("select count(*) from stock_transfers"));
        assertEquals(200, transfer(whole, "2"));
        assertEquals(200, transfer(fractional, "1.5"));
    }

    // ── purchasing ──────────────────────────────────────────────────────────────

    private int legacyPurchase(Product p, String qty) throws Exception {
        Supplier supplier = fx.supplier();
        return status(post("/api/purchases"), "{\"supplierId\":%d,\"storeId\":%d,\"lines\":[{\"productId\":%d,\"quantity\":%s,\"unitCost\":4}]}"
                .formatted(supplier.getId(), storeA.getId(), p.getId(), qty));
    }

    private int purchaseOrder(Product p, String qty) throws Exception {
        Supplier supplier = fx.supplier();
        return status(post("/api/purchase-orders"), """
                { "supplierId": %d, "storeId": %d, "orderDeadline": "%s", "expectedArrival": "%s", "taxRate": 0,
                  "lines": [ { "productId": %d, "quantity": %s, "unitCost": 5 } ] }
                """.formatted(supplier.getId(), storeA.getId(), LocalDate.now().plusDays(1), LocalDate.now().plusDays(2), p.getId(), qty));
    }

    @Test
    void legacyPurchase_aFractionIsRefusedForAWholeUnit_andAcceptedForKilograms() throws Exception {
        assertEquals(400, legacyPurchase(whole, "1.5"));
        assertEquals(200, legacyPurchase(whole, "2"));
        assertEquals(200, legacyPurchase(fractional, "1.5"));
    }

    @Test
    void purchaseOrder_aFractionIsRefusedForAWholeUnit_andAcceptedForKilograms() throws Exception {
        assertEquals(400, purchaseOrder(whole, "1.5"));
        assertEquals(200, purchaseOrder(whole, "2"));
        assertEquals(200, purchaseOrder(fractional, "1.5"));
    }

    @Test
    void goodsReceipt_aFractionOfAWholeUnitIsRefused() throws Exception {
        Supplier supplier = fx.supplier();
        MvcResult po = call(post("/api/purchase-orders"), """
                { "supplierId": %d, "storeId": %d, "orderDeadline": "%s", "expectedArrival": "%s", "taxRate": 0,
                  "lines": [ { "productId": %d, "quantity": 10, "unitCost": 5 } ] }
                """.formatted(supplier.getId(), storeA.getId(), LocalDate.now().plusDays(1), LocalDate.now().plusDays(2), whole.getId()));
        String json = po.getResponse().getContentAsString();
        long poId = ((Number) JsonPath.read(json, "$.id")).longValue();
        long lineId = ((Number) JsonPath.read(json, "$.lines[0].id")).longValue();
        assertEquals(200, status(post("/api/purchase-orders/{id}/approve", poId), null));

        String grn = "{\"purchaseOrderId\":%d,\"storeId\":%d,\"lines\":[{\"purchaseOrderLineId\":%d,\"productId\":%d,\"quantity\":%s,\"unitCost\":5}]}";
        assertEquals(400, status(post("/api/goods-receipts"), grn.formatted(poId, storeA.getId(), lineId, whole.getId(), "2.5")));
        assertEquals(200, status(post("/api/goods-receipts"), grn.formatted(poId, storeA.getId(), lineId, whole.getId(), "2")));
    }

    // ── production and conversion ───────────────────────────────────────────────

    @Test
    void production_aFractionOfAWholeOutputUnitIsRefused() throws Exception {
        Product flour = unitProduct("Flour", kg);
        fx.stock(flour, storeA, "100");
        ProductionRecipe recipe = fx.recipe(whole, "10", flour, "5");
        String order = "{\"recipeId\":%d,\"storeId\":%d,\"plannedQuantity\":%s}";
        assertEquals(400, status(post("/api/production/orders"), order.formatted(recipe.getId(), storeA.getId(), "2.5")));
        assertEquals(200, status(post("/api/production/orders"), order.formatted(recipe.getId(), storeA.getId(), "2")));
    }

    @Test
    void production_aFractionalComponentQuantityOfAWholeComponentUnitIsRefused() throws Exception {
        String recipe = "{\"name\":\"R %d\",\"outputProductId\":%d,\"outputQuantity\":10,\"lines\":[{\"componentProductId\":%d,\"componentQuantity\":%s}]}";
        assertEquals(400, status(post("/api/production/recipes"), recipe.formatted(System.nanoTime(), fractional.getId(), whole.getId(), "1.5")));
        assertEquals(200, status(post("/api/production/recipes"), recipe.formatted(System.nanoTime(), fractional.getId(), whole.getId(), "2")));
    }

    @Test
    void conversion_aFractionalSourceQuantityOfAWholeUnitIsRefused() throws Exception {
        Product single = unitProduct("Single", each);
        var rule = fx.conversion(whole, single, "6");
        String body = "{\"conversionId\":%d,\"sourceQuantity\":%s,\"storeId\":%d,\"reason\":\"t\"}";
        assertEquals(400, status(post("/api/product-conversions/execute"), body.formatted(rule.getId(), "1.5", storeA.getId())));
        assertEquals(200, status(post("/api/product-conversions/execute"), body.formatted(rule.getId(), "2", storeA.getId())));
    }

    // ── sale lines ──────────────────────────────────────────────────────────────

    @Test
    void sale_aFractionIsRefusedForAWholeSaleUnit_andAcceptedForKilograms() throws Exception {
        com.kaknnea.pos.domain.BusinessSettings settings = businessSettingsRepository.findFirstByOrderByIdAsc()
                .orElseGet(com.kaknnea.pos.domain.BusinessSettings::new);
        if (settings.getId() == null) {
            settings.setBusinessName("Unit Shop");
            settings.setCurrency("USD");
            settings.setTaxRate(0);
        }
        settings.setRequireShiftForSales(true);
        settings.setLoyaltyEnabled(false);
        businessSettingsRepository.saveAndFlush(settings);
        Shift shift = new Shift();
        shift.setOpenedBy(userRepository.findByEmail(user.getEmail()).orElseThrow());
        shift.setStatus("OPEN");
        shift.setOpeningCash(BigDecimal.ZERO);
        shift.setStore(storeA);
        shiftRepository.saveAndFlush(shift);

        String sale = "{\"lines\":[{\"productId\":%d,\"quantity\":%s}]}";
        assertEquals(400, status(post("/api/pos/sales"), sale.formatted(whole.getId(), "2.5")));
        assertEquals(200, status(post("/api/pos/sales"), sale.formatted(whole.getId(), "2")));
        assertEquals(200, status(post("/api/pos/sales"), sale.formatted(fractional.getId(), "2.5")));
    }

    // ── no unit, no rule ────────────────────────────────────────────────────────

    @Test
    void aProductWithoutAUnitHasNoWholeNumberRule() throws Exception {
        Product plain = fx.product("Plain", "1");
        fx.stock(plain, storeA, "5");
        assertEquals(200, stockIn(plain, "2.5"));
    }
}
