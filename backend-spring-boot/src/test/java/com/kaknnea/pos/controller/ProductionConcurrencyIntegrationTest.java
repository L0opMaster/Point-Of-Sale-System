package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.ProductionRecipe;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.ProductionDtos;
import com.kaknnea.pos.dto.SaleDtos;
import com.kaknnea.pos.dto.ShiftDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.service.ProductionService;
import com.kaknnea.pos.service.SaleService;
import com.kaknnea.pos.service.ShiftService;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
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
 * Phase 1: production orders are moved by real, concurrent requests - so these tests commit their data and use real
 * threads. A race is made deterministic by pausing one operation while it holds its early locks (the order row, the
 * product row): the second operation must then WAIT, and when released must see the first one's result.
 */
@SpringBootTest
@Import(PauseOnStockLockConfig.class)
@TestPropertySource(locations = "classpath:application-test.properties")
class ProductionConcurrencyIntegrationTest {

    private static final String[] INVENTORY = {"ROLE_CASHIER", "PERM_INVENTORY_MANAGE"};

    @Autowired private ApplicationContext ctx;
    @Autowired private ProductionService productionService;
    @Autowired private SaleService saleService;
    @Autowired private ShiftService shiftService;
    @Autowired private RegisterRepository registerRepository;
    @Autowired private UserRepository userRepository;
    @Autowired private JdbcTemplate jdbc;

    private Phase1Fixtures fx;
    private Store store;
    private Product component;
    private Product output;
    private ProductionRecipe recipe;
    private User member;

    private final List<Long> saleIds = new ArrayList<>();
    private final List<Long> registerIds = new ArrayList<>();

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        store = fx.store("Conc");
        component = fx.product("Flour", "2");
        output = fx.product("Bread", "0");
        fx.stock(component, store, "20");
        recipe = fx.recipe(output, "10", component, "5"); // 5 of the component make 10 of the output
        member = fx.member("producer", store);
    }

    @AfterEach
    void tearDown() {
        PauseOnStockLockConfig.reset();
        SecurityContextHolder.clearContext();
        for (Long id : saleIds) {
            quietly("delete from cash_events where sale_id = " + id);
            quietly("delete from payments where sale_id = " + id);
            quietly("delete from sale_lines where sale_id = " + id);
            quietly("delete from sale_discounts where sale_id = " + id);
            quietly("delete from order_audit_log where sale_id = " + id);
            quietly("delete from audit_logs where entity = 'Sale' and entity_id = '" + id + "'");
        }
        for (Long registerId : registerIds) {
            for (Long shiftId : jdbc.queryForList("select id from shifts where register_id = ?", Long.class, registerId)) {
                quietly("delete from audit_logs where entity = 'Shift' and entity_id = '" + shiftId + "'");
                for (Long eventId : jdbc.queryForList("select id from cash_events where shift_id = ?", Long.class, shiftId)) {
                    quietly("delete from audit_logs where entity = 'CashEvent' and entity_id = '" + eventId + "'");
                }
                quietly("delete from payments where shift_id = " + shiftId);
            }
            quietly("delete from cash_events where shift_id in (select id from shifts where register_id = " + registerId + ")");
        }
        for (Long id : saleIds) {
            quietly("delete from sales where id = " + id);
        }
        for (Long registerId : registerIds) {
            quietly("delete from shift_z_reports where shift_id in (select id from shifts where register_id = " + registerId + ")");
            quietly("delete from shifts where register_id = " + registerId);
            quietly("delete from registers where id = " + registerId);
        }
        SeededUsersStoreAccess.revokeCommitted(jdbc);
        fx.cleanUp();
    }

    private void quietly(String sql) {
        try {
            jdbc.update(sql);
        } catch (Exception ignored) {
            // a row already gone
        }
    }

    // ── helpers ─────────────────────────────────────────────────────────

    private long draftOrder() {
        Phase1Fixtures.signInAs(member, INVENTORY);
        try {
            ProductionDtos.ProductionOrderRequest r = new ProductionDtos.ProductionOrderRequest();
            r.setRecipeId(recipe.getId());
            r.setStoreId(store.getId());
            r.setPlannedQuantity(new BigDecimal("10"));
            return productionService.createOrder(r).getId();
        } finally {
            SecurityContextHolder.clearContext();
        }
    }

    private long inProgressOrder() {
        long id = draftOrder();
        Phase1Fixtures.signInAs(member, INVENTORY);
        try {
            productionService.startOrder(id);
        } finally {
            SecurityContextHolder.clearContext();
        }
        return id;
    }

    private Phase1Ops.Op start(long id) {
        return Phase1Ops.prepare(member, INVENTORY, () -> productionService.startOrder(id));
    }

    private Phase1Ops.Op complete(long id, String produced, String waste) {
        ProductionDtos.CompleteOrderRequest r = new ProductionDtos.CompleteOrderRequest();
        r.setProducedQuantity(new BigDecimal(produced));
        r.setWasteQuantity(new BigDecimal(waste));
        return Phase1Ops.prepare(member, INVENTORY, () -> productionService.completeOrder(id, r));
    }

    private Phase1Ops.Op cancel(long id) {
        ProductionDtos.CancelOrderRequest r = new ProductionDtos.CancelOrderRequest();
        r.setReason("race");
        return Phase1Ops.prepare(member, INVENTORY, () -> productionService.cancelOrder(id, r));
    }

    private static int successes(Phase1Ops.Op... ops) throws Exception {
        int n = 0;
        for (Phase1Ops.Op op : ops) {
            if (!op.failed()) {
                n++;
            }
        }
        return n;
    }

    // ── two starts: stock is deducted once ──────────────────────────────

    @Test
    void twoConcurrentStartsDeductTheComponentsOnce() throws Exception {
        long id = draftOrder();
        Phase1Ops.Op a = Phase1Ops.prepare(member, INVENTORY, () -> productionService.startOrder(id));
        Phase1Ops.Op b = start(id);

        Phase1Ops.raceBehindAPausedOp(a, b);

        assertEquals(1, successes(a, b), "exactly one start wins");
        Phase1Ops.Op loser = a.failed() ? a : b;
        assertTrue(loser.outcome() instanceof ApiException);
        assertEquals("Only DRAFT orders can be started", loser.message());
        assertEquals(0, new BigDecimal("15").compareTo(fx.qty(component, store)), "5 consumed once, not twice");
        assertEquals(1, fx.movements(store, "PRODUCTION_OUT"));
        assertEquals("IN_PROGRESS", fx.productionStatus(id));
    }

    // ── two completions: the output is added once ───────────────────────

    @Test
    void twoConcurrentCompletionsAddTheOutputOnce() throws Exception {
        long id = inProgressOrder();
        Phase1Ops.Op a = complete(id, "10", "2");
        Phase1Ops.Op b = complete(id, "10", "2");

        Phase1Ops.raceBehindAPausedOp(a, b);

        assertEquals(1, successes(a, b));
        assertEquals("Only IN_PROGRESS orders can be completed", (a.failed() ? a : b).message());
        assertEquals(0, new BigDecimal("8").compareTo(fx.qty(output, store)), "produced 10 minus waste 2, added once");
        assertEquals(1, fx.movements(store, "PRODUCTION_IN"));
        assertEquals(1, fx.movements(store, "WASTE"));
        assertEquals("COMPLETED", fx.productionStatus(id));
    }

    // ── start racing cancel: a consistent end state ─────────────────────

    @Test
    void aCancelRacingAStartLeavesAConsistentState() throws Exception {
        long id = draftOrder();
        Phase1Ops.Op start = Phase1Ops.prepare(member, INVENTORY, () -> productionService.startOrder(id));
        Phase1Ops.Op cancel = cancel(id);

        // The start holds the order and the component when the cancel arrives: the cancel must wait, then see
        // IN_PROGRESS and give the components back.
        Phase1Ops.raceBehindAPausedOp(start, cancel);

        assertFalse(start.failed(), String.valueOf(start.message()));
        assertFalse(cancel.failed(), String.valueOf(cancel.message()));
        assertEquals("CANCELLED", fx.productionStatus(id));
        assertEquals(0, new BigDecimal("20").compareTo(fx.qty(component, store)), "the components are back");
        assertEquals(1, fx.movements(store, "PRODUCTION_OUT"));
        assertEquals(1, fx.movements(store, "PRODUCTION_CANCEL"));
    }

    @Test
    void whicheverOfAStartAndACancelWinsTheEndStateIsConsistent() throws Exception {
        for (int round = 0; round < 6; round++) {
            long id = draftOrder();
            Phase1Ops.Op start = start(id);
            Phase1Ops.Op cancel = cancel(id);
            start.start();
            cancel.start();
            start.outcome();
            cancel.outcome();

            assertEquals("CANCELLED", fx.productionStatus(id), "round " + round);
            assertEquals(0, new BigDecimal("20").compareTo(fx.qty(component, store)), "nothing stays consumed, round " + round);
            int out = fx.movements(store, "PRODUCTION_OUT");
            assertEquals(out, fx.movements(store, "PRODUCTION_CANCEL"), "every deduction was given back, round " + round);
            jdbc.update("delete from stock_movements where store_id = ?", store.getId());
        }
    }

    // ── production competing with a sale ────────────────────────────────

    @Test
    void aProductionStartCannotBypassTheLocksASaleTakes() throws Exception {
        // 10 on hand. The order will consume 8; a sale of 3 of the same item is open. Both together need 11.
        recipeNeeding("8");
        long order = draftOrder();
        long saleId = unpaidSaleOfTheComponent("3");

        Phase1Ops.Op production = Phase1Ops.prepare(member, INVENTORY, () -> productionService.startOrder(order));
        Phase1Ops.Op sale = Phase1Ops.prepare(userRepository.findByEmail("cashier@kaknnea.local").orElseThrow(),
                new String[] {"ROLE_CASHIER", "PERM_POS_SALE"}, () -> pay(saleId));

        // Production holds the order row and the component's product row when the sale tries to take the same stock.
        Phase1Ops.raceBehindAPausedOp(production, sale);

        assertFalse(production.failed(), String.valueOf(production.message()));
        assertTrue(sale.failed(), "the sale must see the production's deduction, not the stock from before it");
        assertTrue(sale.message().contains("Insufficient stock"), sale.message());
        BigDecimal left = fx.qty(component, store);
        assertEquals(0, new BigDecimal("2").compareTo(left), "10 - 8 consumed by production; the sale took nothing");
        assertTrue(left.signum() >= 0);
    }

    private void recipeNeeding(String componentQty) {
        recipe = fx.recipe(output, "10", component, componentQty);
        jdbc.update("update stock_items set quantity = 10 where product_id = ? and store_id = ?", component.getId(), store.getId());
    }

    private Object pay(long saleId) {
        SaleDtos.PaymentRequest payment = new SaleDtos.PaymentRequest();
        payment.setMethod("CASH");
        payment.setAmount(new BigDecimal("150"));
        SaleDtos.PayRequest request = new SaleDtos.PayRequest();
        request.setPayments(List.of(payment));
        return saleService.pay(saleId, request);
    }

    /** An open shift for the seeded cashier at a register of {@link #store}, and an UNPAID sale of the component. */
    private long unpaidSaleOfTheComponent(String qty) {
        Register r = new Register();
        r.setStore(store);
        r.setCode("PC-" + UUID.randomUUID().toString().substring(0, 8));
        r.setName("Production vs sale");
        r = registerRepository.saveAndFlush(r);
        registerIds.add(r.getId());
        SeededUsersStoreAccess.grantCommitted(jdbc, store.getId());
        User cashier = userRepository.findByEmail("cashier@kaknnea.local").orElseThrow();
        Phase1Fixtures.signInAs(cashier, "ROLE_CASHIER", "PERM_POS_SALE");
        try {
            ShiftDtos.OpenShiftRequest open = new ShiftDtos.OpenShiftRequest();
            open.setOpeningCash(new BigDecimal("100"));
            open.setRegisterId(r.getId());
            shiftService.open(open);
            SaleDtos.SaleLineRequest line = new SaleDtos.SaleLineRequest();
            line.setProductId(component.getId());
            line.setQuantity(new BigDecimal(qty));
            SaleDtos.SaleCreateRequest create = new SaleDtos.SaleCreateRequest();
            create.setLines(List.of(line));
            Long id = saleService.create(create).getId();
            saleIds.add(id);
            return id;
        } finally {
            SecurityContextHolder.clearContext();
        }
    }
}
