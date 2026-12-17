package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.Unit;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.UnitRepository;
import java.math.BigDecimal;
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
 * Stage 6 review of the exact-or-reject rule: the stock-writing entry points that Stage 5 did not cover.
 * <ul>
 *   <li><b>Product conversion</b> - a source quantity, and the quantity it converts to, must be storable exactly (stock rows
 *       hold 6 decimals); a wider value used to be rounded by the database.</li>
 *   <li><b>Production</b> - order, completion and recipe quantities must be positive and storable exactly in their
 *       {@code DECIMAL(18,2)} columns. A negative planned quantity used to be accepted and, when the order was started,
 *       <i>added</i> the "consumed" ingredients to stock.</li>
 *   <li><b>Initial stock of a new product</b> - at most 6 decimals.</li>
 * </ul>
 * Every rejected request must change nothing; the control cases show that exact values still work.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class InventoryEntryPointScaleIntegrationTest {

    private static final String[] INVENTORY = {"ROLE_CASHIER", "PERM_INVENTORY_MANAGE", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private UnitRepository unitRepository;

    private Phase1Fixtures fx;
    private Store store;
    private Product pack;
    private Product single;
    private Product third;
    private Product flour;
    private Product bread;
    private com.kaknnea.pos.domain.ProductionRecipe recipe;
    private com.kaknnea.pos.domain.ProductUnitConversion toSingle;
    private com.kaknnea.pos.domain.ProductUnitConversion toThird;
    private User member;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        store = fx.store("Entry Scale");
        pack = fx.product("Pack", "6");
        single = fx.product("Single", "1");
        third = fx.product("Third", "1");
        fx.stock(pack, store, "10");
        toSingle = fx.conversion(pack, single, "6"); // 1 pack -> 6 singles
        toThird = fx.conversion(pack, third, "0.333333"); // 1 pack -> 0.333333
        flour = fx.product("Flour", "2");
        bread = fx.product("Bread", "0");
        fx.stock(flour, store, "20");
        recipe = fx.recipe(bread, "10", flour, "5"); // 5 flour make 10 bread
        member = fx.member("entryScale", store);
    }

    private MvcResult call(MockHttpServletRequestBuilder b, String body) throws Exception {
        return mockMvc.perform(b.contentType(MediaType.APPLICATION_JSON).content(body).with(Phase1Fixtures.as(member, INVENTORY)))
                .andReturn();
    }

    private int status(MockHttpServletRequestBuilder b, String body) throws Exception {
        return call(b, body).getResponse().getStatus();
    }

    private int convert(com.kaknnea.pos.domain.ProductUnitConversion rule, String qty) throws Exception {
        return status(post("/api/product-conversions/execute"),
                "{\"conversionId\":%d,\"sourceQuantity\":%s,\"storeId\":%d,\"reason\":\"t\"}".formatted(rule.getId(), qty, store.getId()));
    }

    private int createOrder(String planned) throws Exception {
        return status(post("/api/production/orders"),
                "{\"recipeId\":%d,\"storeId\":%d,\"plannedQuantity\":%s}".formatted(recipe.getId(), store.getId(), planned));
    }

    private int orders() {
        return fx.count("select count(*) from production_orders where store_id = ?", store.getId());
    }

    private BigDecimal stock(Product p) {
        return fx.qty(p, store);
    }

    // ── product conversion ──────────────────────────────────────────────────────

    @Test
    void aConversionOfMoreThanThreeDecimalsIsRejected_andNothingMoves() throws Exception {
        assertEquals(400, convert(toSingle, "0.0001"));
        assertEquals(0, stock(pack).compareTo(new BigDecimal("10")));
        assertEquals(0, fx.movements(store, "CONVERSION_OUT"));
        assertEquals(0, fx.movements(store, "CONVERSION_IN"));
    }

    @Test
    void aConversionWhoseResultCannotBeStoredExactlyIsRejected() throws Exception {
        // 0.5 x 0.333333 = 0.1666665 (7 decimals): the target row would silently hold 0.166667 or 0.166666
        assertEquals(400, convert(toThird, "0.5"));
        assertEquals(0, stock(pack).compareTo(new BigDecimal("10")));
        assertEquals(0, fx.movements(store, "CONVERSION_IN"));
    }

    @Test
    void anExactConversionStillWorks() throws Exception {
        assertEquals(200, convert(toSingle, "2.5"));
        assertEquals(0, stock(pack).compareTo(new BigDecimal("7.5")));
        assertEquals(0, stock(single).compareTo(new BigDecimal("15")));
        assertEquals(200, convert(toThird, "3")); // 0.999999: exact
        assertEquals(0, stock(third).compareTo(new BigDecimal("0.999999")));
    }

    // ── production orders ───────────────────────────────────────────────────────

    @Test
    void aProductionOrderWithANegativeOrZeroPlannedQuantityIsRejected() throws Exception {
        int before = orders();
        assertEquals(400, createOrder("-10"));
        assertEquals(400, createOrder("0"));
        assertEquals(before, orders());
    }

    @Test
    void aProductionOrderOfMoreThanThreeDecimalsIsRejected() throws Exception {
        int before = orders();
        assertEquals(400, createOrder("10.0005"));
        assertEquals(before, orders());
    }

    @Test
    void aValidProductionOrderIsStillAccepted() throws Exception {
        assertEquals(200, createOrder("10"));
        assertEquals(200, createOrder("2.125"));
    }

    @Test
    void completingWithMoreThanThreeDecimalsIsRejected_andTheOrderStaysInProgress() throws Exception {
        MvcResult created = call(post("/api/production/orders"),
                "{\"recipeId\":%d,\"storeId\":%d,\"plannedQuantity\":10}".formatted(recipe.getId(), store.getId()));
        long id = ((Number) JsonPath.read(created.getResponse().getContentAsString(), "$.id")).longValue();
        assertEquals(200, status(post("/api/production/orders/{id}/start", id), "{}"));

        assertEquals(400, status(post("/api/production/orders/{id}/complete", id), "{\"producedQuantity\":5.0005,\"wasteQuantity\":0}"));
        assertEquals(400, status(post("/api/production/orders/{id}/complete", id), "{\"producedQuantity\":5,\"wasteQuantity\":0.0001}"));
        assertEquals("IN_PROGRESS", fx.productionStatus(id));
        assertEquals(0, fx.movements(store, "PRODUCTION_IN"));

        assertEquals(200, status(post("/api/production/orders/{id}/complete", id), "{\"producedQuantity\":5.5,\"wasteQuantity\":0.5}"));
        assertEquals("COMPLETED", fx.productionStatus(id));
    }

    // ── recipes ─────────────────────────────────────────────────────────────────

    private String recipeBody(String outputQty, String componentQty) {
        return "{\"name\":\"R %d\",\"outputProductId\":%d,\"outputQuantity\":%s,\"lines\":[{\"componentProductId\":%d,\"componentQuantity\":%s}]}"
                .formatted(System.nanoTime(), bread.getId(), outputQty, flour.getId(), componentQty);
    }

    private int recipes() {
        return fx.count("select count(*) from production_recipes");
    }

    @Test
    void aRecipeWithANonPositiveOrOverPreciseQuantityIsRejected() throws Exception {
        int before = recipes();
        assertEquals(400, status(post("/api/production/recipes"), recipeBody("0", "5")));
        assertEquals(400, status(post("/api/production/recipes"), recipeBody("10", "-5")));
        assertEquals(400, status(post("/api/production/recipes"), recipeBody("10", "0")));
        assertEquals(400, status(post("/api/production/recipes"), recipeBody("10.0005", "5")));
        assertEquals(400, status(post("/api/production/recipes"), recipeBody("10", "5.0005")));
        assertEquals(before, recipes());
    }

    @Test
    void aValidRecipeIsStillAccepted() throws Exception {
        assertEquals(200, status(post("/api/production/recipes"), recipeBody("10", "5.125")));
    }

    // ── initial stock of a new product ──────────────────────────────────────────

    private int createProduct(String initialStock) throws Exception {
        Category category = categoryRepository.findAll().stream().findFirst().orElseGet(() -> {
            Category c = new Category();
            c.setNameEn("Entry");
            c.setNameKm("Entry");
            c.setActive(true);
            return categoryRepository.save(c);
        });
        Unit each = unitRepository.findByCode("KG").orElseThrow(); // allows fractions
        long n = System.nanoTime();
        return status(post("/api/products"), """
                { "sku": "ES-%d", "barcode": "ES-%d", "nameEn": "Entry scale item", "nameKm": "Entry", "cost": 1, "price": 2,
                  "taxRate": 0, "active": true, "sellable": true, "purchasable": true, "trackInventory": true,
                  "productType": "SALE_ITEM", "lowStockThreshold": 1, "categoryId": %d, "saleUnitId": %d,
                  "purchaseUnitId": %d, "stockUnitId": %d, "initialStock": %s }
                """.formatted(n, n, category.getId(), each.getId(), each.getId(), each.getId(), initialStock));
    }

    @Test
    void anInitialStockOfMoreThanThreeDecimalsIsRejected_andNoProductIsCreated() throws Exception {
        int before = fx.count("select count(*) from products");
        assertEquals(400, createProduct("1.2345"));
        assertEquals(before, fx.count("select count(*) from products"));
    }

    @Test
    void anExactInitialStockIsStillAccepted() throws Exception {
        assertEquals(200, createProduct("1.234"));
    }
}
