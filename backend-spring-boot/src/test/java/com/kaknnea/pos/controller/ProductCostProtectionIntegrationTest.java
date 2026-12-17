package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.PurchaseOrder;
import com.kaknnea.pos.domain.PurchaseOrderLine;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.ProductDtos;
import com.kaknnea.pos.dto.PurchasingWorkflowDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.service.ProductService;
import com.kaknnea.pos.service.PurchasingWorkflowService;
import java.math.BigDecimal;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.mock.mockito.SpyBean;
import org.springframework.context.ApplicationContext;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;

/**
 * A product's cost belongs to the weighted-average receipts, not to the product form.
 *
 * <ul>
 *   <li>{@code PUT /api/products/{id}} (and every other save of a product) never writes {@code cost}: a form opened before a
 *       goods receipt and saved after it must not put the old cost back, and a receipt must not put the form's old price back
 *       either (so the entity writes only the columns it changed);</li>
 *   <li>{@code PUT /api/products/{id}/cost} is the one deliberate way to set a cost on an existing product: it needs a reason,
 *       takes the SAME product-row lock as a receipt, and leaves an audit entry.</li>
 * </ul>
 *
 * Committed mode (no test-wide transaction), like {@code GoodsReceiptConcurrencyIntegrationTest}: every operation is a real
 * transaction on its own thread, and a race is made deterministic by parking the receipt while it holds the product row.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Import(PauseOnStockLockConfig.class)
@TestPropertySource(locations = "classpath:application-test.properties")
class ProductCostProtectionIntegrationTest {

    private static final String[] PURCHASING = {"ROLE_CASHIER", "PERM_PURCHASE_MANAGE"};
    private static final String[] PRODUCTS = {"ROLE_CASHIER", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE"};

    @Autowired private ApplicationContext ctx;
    @Autowired private MockMvc mockMvc;
    @Autowired private ProductService productService;
    @Autowired private PurchasingWorkflowService purchasing;
    @Autowired private JdbcTemplate jdbc;
    @SpyBean private ProductRepository productRepository;
    @SpyBean private StockItemRepository stockItemRepository;

    private Phase1Fixtures fx;
    private GoodsReceiptFixtures gr;
    private Store store;
    private Product flour;
    private User member;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        gr = new GoodsReceiptFixtures(ctx, fx);
        store = fx.store("CostProt");
        flour = fx.product("Flour", "2"); // cost 2.00, price 50.00
        member = fx.member("costUser", store);
        fx.stock(flour, store, "10");
    }

    @AfterEach
    void tearDown() {
        PauseOnStockLockConfig.reset();
        SecurityContextHolder.clearContext();
        jdbc.update("delete from audit_logs where action = 'PRODUCT_COST_ADJUST' and entity_id = ?", String.valueOf(flour.getId()));
        gr.cleanUp();
        fx.cleanUp();
    }

    private Phase1Ops.Op receipt(PurchaseOrder po, PurchaseOrderLine line, String qty, String cost) {
        PurchasingWorkflowDtos.GoodsReceiptRequest request = gr.request(po, null, line, qty, cost);
        return Phase1Ops.prepare(member, PURCHASING, () -> purchasing.createGoodsReceipt(request));
    }

    private ProductDtos.ProductRequest formOf(Product p, String cost, String price) {
        ProductDtos.ProductRequest r = new ProductDtos.ProductRequest();
        r.setSku(p.getSku());
        r.setBarcode(p.getBarcode());
        r.setNameEn(p.getNameEn());
        r.setNameKm(p.getNameKm());
        r.setCost(new BigDecimal(cost));
        r.setPrice(new BigDecimal(price));
        r.setTaxRate(0.0);
        r.setActive(true);
        r.setSellable(true);
        r.setPurchasable(true);
        r.setTrackInventory(true);
        r.setProductType("SALE_ITEM");
        r.setCategoryId(p.getCategory().getId());
        return r;
    }

    private Phase1Ops.Op edit(String cost, String price) {
        ProductDtos.ProductRequest form = formOf(flour, cost, price);
        return Phase1Ops.prepare(member, PRODUCTS, () -> productService.update(flour.getId(), form));
    }

    private String priceOf(Product p) {
        return jdbc.queryForObject("select price from products where id = ?", BigDecimal.class, p.getId()).toPlainString();
    }

    // ── the product form never writes the cost ──────────────────────────────────

    @Test
    void anEditSavedWhileAReceiptIsInFlight_keepsTheReceiptsCost_andTheReceiptKeepsTheEditsPrice() throws Exception {
        PurchaseOrder po = gr.order(store, "APPROVED", flour, "10", "0");
        PurchaseOrderLine line = gr.lineOf(po, flour);
        Phase1Ops.Op receipt = receipt(po, line, "4", "5");
        // the form was opened when the cost was 2.00; it is saved while the receipt holds the product row
        Phase1Ops.Op edit = edit("2.00", "9.00");

        Phase1Ops.raceBehindAPausedOp(receipt, edit);

        assertFalse(receipt.failed(), String.valueOf(receipt.message()));
        assertFalse(edit.failed(), String.valueOf(edit.message()));
        assertEquals("2.86", fx.productCost(flour), "(2 x 10 + 5 x 4) / 14: the receipt's cost survives the edit");
        assertEquals("9.00", priceOf(flour), "and the receipt does not put the form's old price back");
        assertEquals(0, new BigDecimal("14").compareTo(fx.qty(flour, store)));
    }

    @Test
    void anEditSavedAfterAReceiptWithTheOldCostInItsBody_doesNotRestoreTheOldCost() throws Exception {
        PurchaseOrder po = gr.order(store, "APPROVED", flour, "10", "0");
        PurchaseOrderLine line = gr.lineOf(po, flour);
        Phase1Ops.Op receipt = receipt(po, line, "4", "5");
        receipt.start();
        assertFalse(receipt.failed(), String.valueOf(receipt.message()));
        assertEquals("2.86", fx.productCost(flour));

        Phase1Ops.Op edit = Phase1Ops.run(member, PRODUCTS, () -> productService.update(flour.getId(), formOf(flour, "2.00", "9.00")));
        assertFalse(edit.failed(), String.valueOf(edit.message()));

        assertEquals("2.86", fx.productCost(flour));
        assertEquals("9.00", priceOf(flour));
    }

    @Test
    void anEditWithAnyCostInTheBody_neverChangesTheCost() throws Exception {
        Phase1Ops.Op edit = Phase1Ops.run(member, PRODUCTS, () -> productService.update(flour.getId(), formOf(flour, "99.99", "7.00")));
        assertFalse(edit.failed(), String.valueOf(edit.message()));
        assertEquals("2.00", fx.productCost(flour));
        assertEquals("7.00", priceOf(flour));
    }

    @Test
    void creatingAProduct_stillSetsItsCost() throws Exception {
        ProductDtos.ProductRequest form = formOf(flour, "4.25", "9.00");
        form.setSku("COSTPROT-NEW-" + System.nanoTime());
        form.setBarcode("COSTPROT-BC-" + System.nanoTime());
        Phase1Ops.Op create = Phase1Ops.run(member, PRODUCTS, () -> productService.create(form));
        Object created = create.outcome();
        assertFalse(created instanceof Throwable, String.valueOf(created));
        Long id = ((ProductDtos.ProductResponse) created).getId();
        try {
            assertEquals("4.25", jdbc.queryForObject("select cost from products where id = ?", BigDecimal.class, id).toPlainString());
        } finally {
            jdbc.update("delete from stock_movements where product_id = ?", id);
            jdbc.update("delete from stock_items where product_id = ?", id);
            jdbc.update("delete from audit_logs where entity = 'Product' and entity_id = ?", String.valueOf(id));
            jdbc.update("delete from products where id = ?", id);
        }
    }

    // ── the deliberate cost adjustment ──────────────────────────────────────────

    private ProductDtos.CostAdjustRequest adjustment(String newCost, String reason) {
        ProductDtos.CostAdjustRequest r = new ProductDtos.CostAdjustRequest();
        r.setNewCost(newCost == null ? null : new BigDecimal(newCost));
        r.setReason(reason);
        return r;
    }

    @Test
    void aCostAdjustment_setsTheCost_andLeavesAnAuditEntryWithTheReasonAndBothCosts() throws Exception {
        Phase1Ops.Op adjust = Phase1Ops.run(member, PRODUCTS, () -> productService.adjustCost(flour.getId(), adjustment("3.10", "Supplier price list changed")));
        assertFalse(adjust.failed(), String.valueOf(adjust.message()));
        assertEquals("3.10", fx.productCost(flour));

        List<Map<String, Object>> rows = jdbc.queryForList(
                "select before_json, after_json from audit_logs where action = 'PRODUCT_COST_ADJUST' and entity = 'Product' and entity_id = ?",
                String.valueOf(flour.getId()));
        assertEquals(1, rows.size());
        String json = rows.get(0).get("before_json") + " " + rows.get(0).get("after_json");
        assertTrue(json.contains("Supplier price list changed"), json);
        assertTrue(json.contains("2.00") || json.contains("2"), "the old cost: " + json);
        assertTrue(json.contains("3.1"), "the new cost: " + json);
    }

    @Test
    void aCostAdjustment_needsAReason_andANonNegativeCostWithAtMostTwoDecimals() throws Exception {
        for (ProductDtos.CostAdjustRequest bad : List.of(adjustment("3.10", null), adjustment("3.10", "   "), adjustment("-1", "x"),
                adjustment("1.234", "x"), adjustment(null, "x"))) {
            Phase1Ops.Op adjust = Phase1Ops.run(member, PRODUCTS, () -> productService.adjustCost(flour.getId(), bad));
            assertTrue(adjust.failed());
            assertTrue(adjust.outcome() instanceof ApiException, String.valueOf(adjust.outcome()));
        }
        assertEquals("2.00", fx.productCost(flour), "nothing changed");
        assertEquals(0, jdbc.queryForObject("select count(*) from audit_logs where action = 'PRODUCT_COST_ADJUST' and entity_id = ?",
                Integer.class, String.valueOf(flour.getId())));
    }

    @Test
    void aCostAdjustment_waitsBehindAReceiptThatHoldsTheProductRow_andThenWins() throws Exception {
        PurchaseOrder po = gr.order(store, "APPROVED", flour, "10", "0");
        PurchaseOrderLine line = gr.lineOf(po, flour);
        Phase1Ops.Op receipt = receipt(po, line, "4", "5");
        Phase1Ops.Op adjust = Phase1Ops.prepare(member, PRODUCTS, () -> productService.adjustCost(flour.getId(), adjustment("3.50", "Manual correction")));

        // raceBehindAPausedOp fails unless the adjustment really WAITS for the receipt's product-row lock
        Phase1Ops.raceBehindAPausedOp(receipt, adjust);

        assertFalse(receipt.failed(), String.valueOf(receipt.message()));
        assertFalse(adjust.failed(), String.valueOf(adjust.message()));
        assertEquals("3.50", fx.productCost(flour), "the adjustment ran after the receipt and its value is what stays");
    }

    @Test
    void theHttpEndpoint_isForProductManagers_only() throws Exception {
        String body = "{\"newCost\": 3.10, \"reason\": \"Supplier price list changed\"}";
        int forbidden = mockMvc.perform(put("/api/products/{id}/cost", flour.getId()).contentType(MediaType.APPLICATION_JSON).content(body)
                .with(Phase1Fixtures.as(member, "ROLE_CASHIER", "PERM_INVENTORY_MANAGE", "PERM_POS_SALE"))).andReturn().getResponse().getStatus();
        assertEquals(403, forbidden);
        assertEquals("2.00", fx.productCost(flour));

        int ok = mockMvc.perform(put("/api/products/{id}/cost", flour.getId()).contentType(MediaType.APPLICATION_JSON).content(body)
                .with(Phase1Fixtures.as(member, "ROLE_CASHIER", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE"))).andReturn().getResponse().getStatus();
        assertEquals(200, ok);
        assertEquals("3.10", fx.productCost(flour));

        int noReason = mockMvc.perform(put("/api/products/{id}/cost", flour.getId()).contentType(MediaType.APPLICATION_JSON)
                .content("{\"newCost\": 4.00}").with(Phase1Fixtures.as(member, "ROLE_CASHIER", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE"))).andReturn().getResponse().getStatus();
        assertEquals(400, noReason);
        assertEquals("3.10", fx.productCost(flour));
    }
}
