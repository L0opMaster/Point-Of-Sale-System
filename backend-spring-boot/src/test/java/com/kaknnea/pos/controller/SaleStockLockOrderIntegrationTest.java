package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.LockSequence;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.ProductUnitConversion;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.ProductConversionDtos;
import com.kaknnea.pos.dto.ProductionDtos;
import com.kaknnea.pos.dto.SaleDtos;
import com.kaknnea.pos.dto.ShiftDtos;
import com.kaknnea.pos.dto.TransferDtos;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.service.ProductConversionService;
import com.kaknnea.pos.service.ProductionService;
import com.kaknnea.pos.service.SaleService;
import com.kaknnea.pos.service.ShiftService;
import com.kaknnea.pos.service.StockTransferService;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.Mockito;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.mock.mockito.SpyBean;
import org.springframework.context.ApplicationContext;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.TestPropertySource;

/**
 * Sale stock writers against the other multi-product stock writers, on the real database (committed data, real threads).
 *
 * <p><b>The conflict.</b> A multi-product sale names its products in LINE order; a transfer (or production, or
 * conversion) takes them in ascending product id. When a sale of [p2, p1] used to lock p2 first and a transfer of the same
 * two products held p1, each then waited for the product row the other held: an InnoDB lock cycle, one of them killed.
 * The sale now locks every product it moves, in ascending id, before it moves any - so it, too, asks for p1 first and
 * simply waits behind the transfer.
 *
 * <p><b>Determinism.</b> The transfer is parked (PauseOnStockLockConfig) after it holds the transfer row and p1's PRODUCT row
 * and right before it selects p1's stock row; the sale is then started and given time to run into it; only then is the
 * transfer released. No sleep decides the outcome - the sleep only lets the sale reach its first blocking lock.
 * Run against the previous SaleService this test fails with a lock-cycle error in one of the two operations.
 *
 * <p>The spied repositories record, for each writer, the order in which rows were actually first locked.
 */
@SpringBootTest
@Import(PauseOnStockLockConfig.class)
@TestPropertySource(locations = "classpath:application-test.properties")
class SaleStockLockOrderIntegrationTest {

    private static final String[] TRANSFERS = {"ROLE_CASHIER", "PERM_INV_TRANSFERS_VIEW", "PERM_INV_TRANSFERS_CREATE", "PERM_INV_TRANSFERS_COMPLETE", "PERM_INV_TRANSFERS_CANCEL"};
    private static final String[] INVENTORY = {"ROLE_CASHIER", "PERM_INVENTORY_MANAGE"};
    private static final String[] CASHIER = {"ROLE_CASHIER", "PERM_POS_SALE"};

    @Autowired private ApplicationContext ctx;
    @Autowired private SaleService saleService;
    @Autowired private ShiftService shiftService;
    @Autowired private StockTransferService transferService;
    @Autowired private ProductionService productionService;
    @Autowired private ProductConversionService conversionService;
    @Autowired private RegisterRepository registerRepository;
    @Autowired private UserRepository userRepository;
    @Autowired private JdbcTemplate jdbc;
    @SpyBean private ProductRepository productRepository;
    @SpyBean private StockItemRepository stockItemRepository;

    private Phase1Fixtures fx;
    private Store storeA;
    private Store storeB;
    private Product p1;
    private Product p2;
    private Product p3;
    private User member;
    private final List<Long> saleIds = new ArrayList<>();
    private final List<Long> registerIds = new ArrayList<>();
    private final List<Long> recipeIds = new ArrayList<>();

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        storeA = fx.store("Lock A");
        storeB = fx.store("Lock B");
        p1 = fx.product("Alpha", "2"); // created in this order: p1.id < p2.id < p3.id
        p2 = fx.product("Bravo", "2");
        p3 = fx.product("Charlie", "2");
        assertTrue(p1.getId() < p2.getId() && p2.getId() < p3.getId());
        for (Product p : List.of(p1, p2, p3)) {
            fx.stock(p, storeA, "50");
        }
        member = fx.member("locker", storeA, storeB);
    }

    @AfterEach
    void tearDown() {
        PauseOnStockLockConfig.reset();
        SecurityContextHolder.clearContext();
        deleteCashEventAudits();
        for (Long id : saleIds) {
            cleanupStatement("delete from cash_events where sale_id = " + id);
            cleanupStatement("delete from payments where sale_id = " + id);
            cleanupStatement("delete from sale_lines where sale_id = " + id);
            cleanupStatement("delete from sale_discounts where sale_id = " + id);
            cleanupStatement("delete from order_audit_log where sale_id = " + id);
            cleanupStatement("delete from audit_logs where entity = 'Sale' and entity_id = '" + id + "'");
        }
        for (Long registerId : registerIds) {
            for (Long shiftId : jdbc.queryForList("select id from shifts where register_id = ?", Long.class, registerId)) {
                cleanupStatement("delete from audit_logs where entity = 'Shift' and entity_id = '" + shiftId + "'");
                for (Long eventId : jdbc.queryForList("select id from cash_events where shift_id = ?", Long.class, shiftId)) {
                    cleanupStatement("delete from audit_logs where entity = 'CashEvent' and entity_id = '" + eventId + "'");
                }
                cleanupStatement("delete from payments where shift_id = " + shiftId);
            }
            cleanupStatement("delete from cash_events where shift_id in (select id from shifts where register_id = " + registerId + ")");
        }
        for (Long id : saleIds) {
            cleanupStatement("delete from sales where id = " + id);
        }
        for (Long registerId : registerIds) {
            cleanupStatement("delete from shift_z_reports where shift_id in (select id from shifts where register_id = " + registerId + ")");
            cleanupStatement("delete from shifts where register_id = " + registerId);
            cleanupStatement("delete from registers where id = " + registerId);
        }
        SeededUsersStoreAccess.revokeCommitted(jdbc);
        for (Long id : recipeIds) {
            cleanupStatement("delete from production_order_lines where production_order_id in (select id from production_orders where recipe_id = " + id + ")");
            cleanupStatement("delete from production_orders where recipe_id = " + id);
            cleanupStatement("delete from production_recipe_lines where recipe_id = " + id);
            cleanupStatement("delete from production_recipes where id = " + id);
        }
        fx.cleanUp();
        failIfCleanupFailed();
    }

    private final List<String> cleanupFailures = new ArrayList<>();

    /** Runs one cleanup statement; a failure is recorded (not swallowed) and reported once cleanup has tried everything. */
    private void cleanupStatement(String sql) {
        try {
            jdbc.update(sql);
        } catch (Exception e) {
            cleanupFailures.add(sql + " -> " + e);
        }
    }

    private List<Long> idsOf(String sql, Object arg) {
        try {
            return jdbc.queryForList(sql, Long.class, arg);
        } catch (Exception e) {
            cleanupFailures.add(sql + " [" + arg + "] -> " + e);
            return List.of();
        }
    }

    /**
     * The audit rows of the cash events THIS test created (those of its sales, and those of the shifts of its registers),
     * captured while the cash events still exist: the cash events are deleted afterwards, so their ids can no longer be found.
     */
    private void deleteCashEventAudits() {
        java.util.Set<Long> cashEventIds = new java.util.LinkedHashSet<>();
        for (Long saleId : saleIds) {
            cashEventIds.addAll(idsOf("select id from cash_events where sale_id = ?", saleId));
        }
        for (Long registerId : registerIds) {
            cashEventIds.addAll(idsOf("select id from cash_events where shift_id in (select id from shifts where register_id = ?)", registerId));
        }
        for (Long eventId : cashEventIds) {
            cleanupStatement("delete from audit_logs where entity = 'CashEvent' and entity_id = '" + eventId + "'");
        }
    }

    private void failIfCleanupFailed() {
        if (!cleanupFailures.isEmpty()) {
            IllegalStateException e = new IllegalStateException("test cleanup failed (" + cleanupFailures.size() + "): " + cleanupFailures);
            cleanupFailures.clear();
            throw e;
        }
    }

    // ── fixtures ────────────────────────────────────────────────────────

    /** An open shift for the seeded cashier at a register of storeA, and an UNPAID sale of 1 of each product, in the given order. */
    private long unpaidSale(Product... inLineOrder) {
        Register r = new Register();
        r.setStore(storeA);
        r.setCode("LK-" + UUID.randomUUID().toString().substring(0, 8));
        r.setName("Sale lock order");
        r = registerRepository.saveAndFlush(r);
        registerIds.add(r.getId());
        SeededUsersStoreAccess.grantCommitted(jdbc, storeA.getId());
        User cashier = userRepository.findByEmail("cashier@kaknnea.local").orElseThrow();
        Phase1Fixtures.signInAs(cashier, CASHIER);
        try {
            ShiftDtos.OpenShiftRequest open = new ShiftDtos.OpenShiftRequest();
            open.setOpeningCash(new BigDecimal("100"));
            open.setRegisterId(r.getId());
            shiftService.open(open);
            List<SaleDtos.SaleLineRequest> lines = new ArrayList<>();
            for (Product p : inLineOrder) {
                SaleDtos.SaleLineRequest line = new SaleDtos.SaleLineRequest();
                line.setProductId(p.getId());
                line.setQuantity(BigDecimal.ONE);
                lines.add(line);
            }
            SaleDtos.SaleCreateRequest create = new SaleDtos.SaleCreateRequest();
            create.setLines(lines);
            Long id = saleService.create(create).getId();
            saleIds.add(id);
            return id;
        } finally {
            SecurityContextHolder.clearContext();
        }
    }

    private Object pay(long saleId, int total) {
        SaleDtos.PaymentRequest payment = new SaleDtos.PaymentRequest();
        payment.setMethod("CASH");
        payment.setAmount(new BigDecimal(total));
        SaleDtos.PayRequest request = new SaleDtos.PayRequest();
        request.setPayments(List.of(payment));
        return saleService.pay(saleId, request);
    }

    private long draftTransfer(Store from, Store to, Object... productQty) {
        Phase1Fixtures.signInAs(member, TRANSFERS);
        try {
            TransferDtos.TransferCreateRequest r = new TransferDtos.TransferCreateRequest();
            r.setFromStoreId(from.getId());
            r.setToStoreId(to.getId());
            List<TransferDtos.TransferLineRequest> lines = new ArrayList<>();
            for (int i = 0; i < productQty.length; i += 2) {
                TransferDtos.TransferLineRequest line = new TransferDtos.TransferLineRequest();
                line.setProductId(((Product) productQty[i]).getId());
                line.setQuantity(new BigDecimal(String.valueOf(productQty[i + 1])));
                lines.add(line);
            }
            r.setLines(lines);
            return transferService.create(r).getId();
        } finally {
            SecurityContextHolder.clearContext();
        }
    }

    private List<String> sequence() {
        return LockSequence.firstAcquisitions(productRepository, stockItemRepository);
    }

    private void resetSpies() {
        Mockito.clearInvocations(productRepository, stockItemRepository);
    }

    private String P(Product p) {
        return "P" + p.getId();
    }

    private String S(Product p, Store s) {
        return "S" + p.getId() + "@" + s.getId();
    }

    // ── the conflict ────────────────────────────────────────────────────

    @Test
    void aSaleOfTwoProductsInOppositeLineOrderAndATransferOfTheSameProductsDoNotDeadlock() throws Exception {
        long sale = unpaidSale(p2, p1); // the receipt order is p2, p1 ...
        long transfer = draftTransfer(storeA, storeB, p1, 2, p2, 2); // ... the transfer's lines are p1, p2

        Phase1Ops.Op moving = Phase1Ops.prepare(member, TRANSFERS, () -> transferService.complete(transfer));
        Phase1Ops.Op selling = Phase1Ops.prepare(userRepository.findByEmail("cashier@kaknnea.local").orElseThrow(),
                CASHIER, () -> pay(sale, 100));

        // The transfer holds p1's product row; the sale arrives and must wait for p1 WITHOUT first taking p2.
        Phase1Ops.raceBehindAPausedOp(moving, selling);

        // A lock cycle would kill one of the two with a deadlock error; both must succeed.
        assertFalse(moving.failed(), "transfer: " + moving.message());
        assertFalse(selling.failed(), "sale: " + selling.message());
        assertEquals("COMPLETED", jdbc.queryForObject("select status from stock_transfers where id = ?", String.class, transfer));
        assertEquals("PAID", jdbc.queryForObject("select status from sales where id = ?", String.class, sale));
        assertEquals(0, new BigDecimal("47").compareTo(fx.qty(p1, storeA)), "50 - 1 sold - 2 transferred");
        assertEquals(0, new BigDecimal("47").compareTo(fx.qty(p2, storeA)));
        assertEquals(0, new BigDecimal("2").compareTo(fx.qty(p1, storeB)));
        assertEquals(0, new BigDecimal("2").compareTo(fx.qty(p2, storeB)));
        assertEquals(2, fx.movements(storeA, "SALE"));
        assertEquals(2, fx.movements(storeA, "TRANSFER_OUT"));
        assertEquals(2, fx.movements(storeB, "TRANSFER_IN"));
    }

    // ── first-acquisition order, on the real database ───────────────────

    @Test
    void aSaleLocksItsProductsInAscendingIdOrderOnTheRealDatabase_whateverTheLineOrder() {
        long sale = unpaidSale(p3, p1, p2);
        resetSpies();
        Phase1Fixtures.signInAs(userRepository.findByEmail("cashier@kaknnea.local").orElseThrow(), CASHIER);
        try {
            pay(sale, 150);
        } finally {
            SecurityContextHolder.clearContext();
        }
        assertEquals(List.of(P(p1), S(p1, storeA), P(p2), S(p2, storeA), P(p3), S(p3, storeA)), sequence());
        assertEquals(0, new BigDecimal("49").compareTo(fx.qty(p3, storeA)), "stock and totals are unaffected by the lock order");
        assertEquals(3, fx.movements(storeA, "SALE"));
    }

    @Test
    void aTransferLocksProductsAscending_andTheLowerStoreRowFirst_onTheRealDatabase() {
        // storeB was created after storeA, so A -> B has the LOWER store as the source and B -> A the HIGHER one.
        assertTrue(storeA.getId() < storeB.getId());
        fx.stock(p1, storeB, "5");
        fx.stock(p2, storeB, "5");
        fx.stock(p3, storeB, "5");
        long forward = draftTransfer(storeA, storeB, p3, 1, p1, 1, p2, 1);
        long backward = draftTransfer(storeB, storeA, p2, 1, p3, 1, p1, 1);
        for (long id : new long[] {forward, backward}) {
            resetSpies();
            Phase1Fixtures.signInAs(member, TRANSFERS);
            try {
                transferService.complete(id);
            } finally {
                SecurityContextHolder.clearContext();
            }
            assertEquals(List.of(P(p1), S(p1, storeA), S(p1, storeB), P(p2), S(p2, storeA), S(p2, storeB),
                    P(p3), S(p3, storeA), S(p3, storeB)), sequence(), "transfer " + id);
        }
    }

    @Test
    void aProductionStartLocksItsComponentsAscending_whateverTheRecipeOrder_onTheRealDatabase() {
        Product bread = fx.product("Bread", "0");
        fx.stock(bread, storeA, "0");
        ProductionDtos.RecipeRequest recipe = new ProductionDtos.RecipeRequest();
        recipe.setName("Lock order recipe " + System.nanoTime());
        recipe.setOutputProductId(bread.getId());
        recipe.setOutputQuantity(new BigDecimal("10"));
        List<ProductionDtos.RecipeLineRequest> lines = new ArrayList<>();
        for (Product p : new Product[] {p3, p1, p2}) { // named high, low, middle
            ProductionDtos.RecipeLineRequest l = new ProductionDtos.RecipeLineRequest();
            l.setComponentProductId(p.getId());
            l.setComponentQuantity(BigDecimal.ONE);
            lines.add(l);
        }
        recipe.setLines(lines);
        Phase1Fixtures.signInAs(member, INVENTORY);
        try {
            long recipeId = productionService.createRecipe(recipe).getId();
            recipeIds.add(recipeId);
            ProductionDtos.ProductionOrderRequest order = new ProductionDtos.ProductionOrderRequest();
            order.setRecipeId(recipeId);
            order.setStoreId(storeA.getId());
            order.setPlannedQuantity(new BigDecimal("10"));
            long orderId = productionService.createOrder(order).getId();
            resetSpies();
            productionService.startOrder(orderId);
        } finally {
            SecurityContextHolder.clearContext();
        }
        assertEquals(List.of(P(p1), S(p1, storeA), P(p2), S(p2, storeA), P(p3), S(p3, storeA)), sequence());
    }

    @Test
    void aConversionLocksTheLowerProductIdFirst_whicheverIsTheSource_onTheRealDatabase() {
        for (boolean highIsSource : new boolean[] {true, false}) {
            ProductUnitConversion c = highIsSource ? fx.conversion(p3, p1, "2") : fx.conversion(p1, p3, "2");
            ProductConversionDtos.ConversionExecuteRequest r = new ProductConversionDtos.ConversionExecuteRequest();
            r.setConversionId(c.getId());
            r.setStoreId(storeA.getId());
            r.setSourceQuantity(BigDecimal.ONE);
            resetSpies();
            Phase1Fixtures.signInAs(member, INVENTORY);
            try {
                conversionService.execute(r);
            } finally {
                SecurityContextHolder.clearContext();
            }
            assertEquals(List.of(P(p1), S(p1, storeA), P(p3), S(p3, storeA)), sequence(), "source is the higher id: " + highIsSource);
        }
    }
}
