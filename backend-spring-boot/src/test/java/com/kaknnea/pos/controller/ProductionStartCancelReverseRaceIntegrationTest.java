package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.ProductionRecipe;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.ProductionDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.service.ProductionService;
import java.math.BigDecimal;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.TestPropertySource;

/**
 * The reverse of ProductionConcurrencyIntegrationTest's start-then-cancel: here the CANCEL holds the order row lock and
 * the START arrives and waits. Cancel of a DRAFT order wins (it was first to the lock); the start, once released, sees
 * CANCELLED under the lock and is refused with the ordinary 400 "Only DRAFT orders can be started", having deducted
 * nothing - and the cancel of a DRAFT order restocked nothing either.
 */
@SpringBootTest
@Import(PauseOnOrderWriteConfig.class)
@TestPropertySource(locations = "classpath:application-test.properties")
class ProductionStartCancelReverseRaceIntegrationTest {

    private static final String[] INVENTORY = {"ROLE_CASHIER", "PERM_INVENTORY_MANAGE"};

    @Autowired private ApplicationContext ctx;
    @Autowired private ProductionService productionService;
    @Autowired private JdbcTemplate jdbc;

    private Phase1Fixtures fx;
    private Store store;
    private Product component;
    private Product output;
    private ProductionRecipe recipe;
    private User member;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        store = fx.store("Reverse");
        component = fx.product("Flour", "2");
        output = fx.product("Bread", "0");
        fx.stock(component, store, "20");
        fx.stock(output, store, "3");
        recipe = fx.recipe(output, "10", component, "5");
        member = fx.member("reverser", store);
    }

    @AfterEach
    void tearDown() {
        PauseOnOrderWriteConfig.reset();
        SecurityContextHolder.clearContext();
        fx.cleanUp();
    }

    private long draftOrder() {
        ProductionDtos.ProductionOrderRequest r = new ProductionDtos.ProductionOrderRequest();
        r.setRecipeId(recipe.getId());
        r.setStoreId(store.getId());
        r.setPlannedQuantity(new BigDecimal("10"));
        Phase1Fixtures.signInAs(member, INVENTORY);
        try {
            return productionService.createOrder(r).getId();
        } finally {
            SecurityContextHolder.clearContext();
        }
    }

    @Test
    void aStartWaitingBehindACancelLosesAndDeductsNothing() throws Exception {
        long id = draftOrder();
        ProductionDtos.CancelOrderRequest why = new ProductionDtos.CancelOrderRequest();
        why.setReason("changed my mind");
        Phase1Ops.Op cancel = Phase1Ops.prepare(member, INVENTORY, () -> productionService.cancelOrder(id, why));
        Phase1Ops.Op start = Phase1Ops.prepare(member, INVENTORY, () -> productionService.startOrder(id));

        // The cancel holds the order row and is parked just before writing CANCELLED ...
        CountDownLatch reached = PauseOnOrderWriteConfig.pause(cancel.thread);
        cancel.start();
        assertTrue(reached.await(20, TimeUnit.SECONDS), "the cancel never reached its order update");
        // ... the start arrives (its pre-lock reads see DRAFT) and must wait for the lock instead of running through.
        start.start();
        Thread.sleep(1500);
        assertFalse(start.isDone(), "the start ran straight through instead of waiting for the cancel's order lock");
        assertEquals("DRAFT", fx.productionStatus(id), "nothing is committed while the cancel is parked");
        PauseOnOrderWriteConfig.release();

        // the cancel wins
        assertFalse(cancel.failed(), String.valueOf(cancel.message()));
        assertEquals("CANCELLED", ((ProductionDtos.ProductionOrderResponse) cancel.outcome()).getStatus());
        // the start loses with the established 400, not a 500 / deadlock / lock timeout
        assertTrue(start.failed());
        assertInstanceOf(ApiException.class, start.outcome());
        assertEquals("Only DRAFT orders can be started", start.message());

        assertEquals("CANCELLED", fx.productionStatus(id));
        assertEquals(0, new BigDecimal("20").compareTo(fx.qty(component, store)), "no component was deducted - and none restocked");
        assertEquals(0, new BigDecimal("3").compareTo(fx.qty(output, store)), "no output stock appeared");
        assertEquals(0, fx.movements(store), "no PRODUCTION_OUT, PRODUCTION_CANCEL or any other movement");
        assertEquals(0, jdbc.queryForObject("select count(*) from production_order_lines where production_order_id = ? and consumed_quantity <> 0",
                Integer.class, id), "no line records consumption");
        assertEquals(null, jdbc.queryForObject("select started_at from production_orders where id = ?", java.sql.Timestamp.class, id));
    }
}
