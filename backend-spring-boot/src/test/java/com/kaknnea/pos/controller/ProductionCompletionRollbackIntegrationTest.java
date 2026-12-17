package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.argThat;
import static org.mockito.Mockito.atLeastOnce;
import static org.mockito.Mockito.verify;

import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.StockMovement;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.ProductionDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.StockMovementRepository;
import com.kaknnea.pos.service.ProductionService;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.List;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.mock.mockito.SpyBean;
import org.springframework.context.ApplicationContext;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.TestPropertySource;

/**
 * Committed-mode (no test-wide transaction) production tests: every service call is its own real transaction on its
 * own thread / connection, and the assertions read the database through a separate connection.
 *
 * <ul>
 *   <li>Completion that waited behind a start answers with the line quantities the start COMMITTED, not the snapshot it
 *       took before it started waiting.
 *   <li>A start that fails on its second component rolls back the first component's deduction (and everything else).
 * </ul>
 */
@SpringBootTest
@Import(PauseOnStockLockConfig.class)
@TestPropertySource(locations = "classpath:application-test.properties")
class ProductionCompletionRollbackIntegrationTest {

    private static final String[] INVENTORY = {"ROLE_CASHIER", "PERM_INVENTORY_MANAGE"};

    @Autowired private ApplicationContext ctx;
    @Autowired private ProductionService productionService;
    @Autowired private JdbcTemplate jdbc;
    @SpyBean private StockMovementRepository stockMovementRepository;

    private Phase1Fixtures fx;
    private Store store;
    private User member;
    private final List<Long> recipeIds = new ArrayList<>();

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        store = fx.store("Rollback");
        member = fx.member("rollbacker", store);
    }

    @AfterEach
    void tearDown() {
        PauseOnStockLockConfig.reset();
        SecurityContextHolder.clearContext();
        for (Long id : recipeIds) {
            jdbc.update("delete from production_recipe_lines where recipe_id = ?", id);
        }
        fx.cleanUp(); // production orders, movements, stock, products ... children first
        for (Long id : recipeIds) {
            jdbc.update("delete from production_recipes where id = ?", id);
        }
    }

    private ProductionDtos.RecipeResponse recipe(Product output, Object... componentAndQty) {
        ProductionDtos.RecipeRequest r = new ProductionDtos.RecipeRequest();
        r.setName("Rollback recipe " + System.nanoTime());
        r.setOutputProductId(output.getId());
        r.setOutputQuantity(new BigDecimal("10"));
        List<ProductionDtos.RecipeLineRequest> lines = new ArrayList<>();
        for (int i = 0; i < componentAndQty.length; i += 2) {
            ProductionDtos.RecipeLineRequest l = new ProductionDtos.RecipeLineRequest();
            l.setComponentProductId(((Product) componentAndQty[i]).getId());
            l.setComponentQuantity(new BigDecimal((String) componentAndQty[i + 1]));
            lines.add(l);
        }
        r.setLines(lines);
        Phase1Fixtures.signInAs(member, INVENTORY);
        try {
            ProductionDtos.RecipeResponse created = productionService.createRecipe(r);
            recipeIds.add(created.getId());
            return created;
        } finally {
            SecurityContextHolder.clearContext();
        }
    }

    private long draftOrder(long recipeId) {
        ProductionDtos.ProductionOrderRequest r = new ProductionDtos.ProductionOrderRequest();
        r.setRecipeId(recipeId);
        r.setStoreId(store.getId());
        r.setPlannedQuantity(new BigDecimal("10"));
        Phase1Fixtures.signInAs(member, INVENTORY);
        try {
            return productionService.createOrder(r).getId();
        } finally {
            SecurityContextHolder.clearContext();
        }
    }

    private BigDecimal consumed(long orderId, Product component) {
        return jdbc.queryForObject("select consumed_quantity from production_order_lines where production_order_id = ? and component_product_id = ?",
                BigDecimal.class, orderId, component.getId());
    }

    // ── 3. completion that waited behind a start ────────────────────────

    @Test
    void aCompletionThatWaitedBehindAStartAnswersWithTheCommittedConsumedQuantities() throws Exception {
        Product flour = fx.product("Flour", "2");
        Product sugar = fx.product("Sugar", "2");
        Product bread = fx.product("Bread", "0");
        fx.stock(flour, store, "20");
        fx.stock(sugar, store, "20");
        fx.stock(bread, store, "0");
        long order = draftOrder(recipe(bread, flour, "5", sugar, "3").getId());

        Phase1Ops.Op start = Phase1Ops.prepare(member, INVENTORY, () -> productionService.startOrder(order));
        ProductionDtos.CompleteOrderRequest done = new ProductionDtos.CompleteOrderRequest();
        done.setProducedQuantity(new BigDecimal("10"));
        done.setWasteQuantity(new BigDecimal("2"));
        Phase1Ops.Op complete = Phase1Ops.prepare(member, INVENTORY, () -> productionService.completeOrder(order, done));

        // The start is parked holding the order row, its lines and the first component's product row; the completion
        // arrives, does its pre-lock reads (its snapshot: consumed = 0) and must WAIT for the order lock.
        Phase1Ops.raceBehindAPausedOp(start, complete);

        assertFalse(start.failed(), String.valueOf(start.message()));
        assertFalse(complete.failed(), String.valueOf(complete.message()));
        ProductionDtos.ProductionOrderResponse response = (ProductionDtos.ProductionOrderResponse) complete.outcome();
        assertEquals("COMPLETED", response.getStatus());
        assertEquals(2, response.getLines().size());
        for (ProductionDtos.ProductionOrderLineResponse line : response.getLines()) {
            BigDecimal expected = line.getComponentProductId().equals(flour.getId()) ? new BigDecimal("5") : new BigDecimal("3");
            assertEquals(0, expected.compareTo(line.getConsumedQuantity()),
                    "the response must carry what the start consumed (" + expected + "), not the pre-wait 0: " + line);
        }
        // ... and it is what is persisted
        assertEquals(0, new BigDecimal("5").compareTo(consumed(order, flour)));
        assertEquals(0, new BigDecimal("3").compareTo(consumed(order, sugar)));
        assertEquals("COMPLETED", fx.productionStatus(order));
        // stock: components deducted once, output added once (produced 10 - waste 2)
        assertEquals(0, new BigDecimal("15").compareTo(fx.qty(flour, store)));
        assertEquals(0, new BigDecimal("17").compareTo(fx.qty(sugar, store)));
        assertEquals(0, new BigDecimal("8").compareTo(fx.qty(bread, store)));
        assertEquals(2, fx.movements(store, "PRODUCTION_OUT"));
        assertEquals(1, fx.movements(store, "PRODUCTION_IN"));
        assertEquals(1, fx.movements(store, "WASTE"));
    }

    // ── 4. a failed start rolls the whole transaction back ──────────────

    @Test
    void aStartThatFailsOnALaterComponentRollsBackTheEarlierDeduction() {
        // Created in this order so the first component has the LOWER product id: the lines are processed by ascending
        // component id, so it is deducted FIRST and the second one fails after it.
        Product flour = fx.product("Flour", "2");
        Product sugar = fx.product("Sugar", "2");
        Product bread = fx.product("Bread", "0");
        assertTrue(flour.getId() < sugar.getId());
        fx.stock(flour, store, "20");
        fx.stock(sugar, store, "1"); // the recipe needs 3: insufficient
        fx.stock(bread, store, "7");
        long order = draftOrder(recipe(bread, flour, "5", sugar, "3").getId());

        Phase1Fixtures.signInAs(member, INVENTORY);
        ApiException failure;
        try {
            failure = assertThrows(ApiException.class, () -> productionService.startOrder(order));
        } finally {
            SecurityContextHolder.clearContext();
        }
        assertTrue(failure.getMessage().startsWith("Insufficient stock for Sugar"), failure.getMessage());

        // The first component really was deducted inside the failed transaction - its movement was written ...
        verify(stockMovementRepository, atLeastOnce()).save(argThat((StockMovement m) ->
                "PRODUCTION_OUT".equals(m.getMovementType()) && m.getProduct().getId().equals(flour.getId())
                        && m.getQuantity().compareTo(new BigDecimal("-5")) == 0));
        // ... and then rolled back, as seen from another connection:
        assertEquals(0, new BigDecimal("20").compareTo(fx.qty(flour, store)), "the first component's deduction is rolled back");
        assertEquals(0, new BigDecimal("1").compareTo(fx.qty(sugar, store)), "the insufficient component is untouched");
        assertEquals(0, new BigDecimal("7").compareTo(fx.qty(bread, store)), "no output stock was added");
        assertEquals("DRAFT", fx.productionStatus(order), "the order did not move");
        assertEquals(0, fx.movements(store), "no movement of any kind survived");
        assertEquals(0, new BigDecimal("0").compareTo(consumed(order, flour)), "no consumption recorded on the first line");
        assertEquals(0, new BigDecimal("0").compareTo(consumed(order, sugar)));
        assertEquals(null, jdbc.queryForObject("select started_at from production_orders where id = ?", java.sql.Timestamp.class, order));

        // the rollback released everything: the order can be started once the stock is there
        jdbc.update("update stock_items set quantity = 10 where product_id = ? and store_id = ?", sugar.getId(), store.getId());
        Phase1Fixtures.signInAs(member, INVENTORY);
        try {
            assertEquals("IN_PROGRESS", productionService.startOrder(order).getStatus());
        } finally {
            SecurityContextHolder.clearContext();
        }
        assertEquals(0, new BigDecimal("15").compareTo(fx.qty(flour, store)));
        assertEquals(0, new BigDecimal("7").compareTo(fx.qty(sugar, store)));
    }
}
