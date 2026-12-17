package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;

import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.TransferDtos;
import com.kaknnea.pos.service.StockTransferService;
import java.math.BigDecimal;
import java.util.List;
import java.util.concurrent.CyclicBarrier;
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
 * Phase 1: completing a transfer moves stock between two stores. Real threads and committed data: a transfer completes
 * once however many requests race for it, and transfers in opposite directions on the same product neither deadlock
 * nor lose stock.
 */
@SpringBootTest
@Import(PauseOnStockLockConfig.class)
@TestPropertySource(locations = "classpath:application-test.properties")
class StockTransferConcurrencyIntegrationTest {

    private static final String[] TRANSFERS = {"ROLE_CASHIER", "PERM_INV_TRANSFERS_VIEW", "PERM_INV_TRANSFERS_CREATE", "PERM_INV_TRANSFERS_COMPLETE", "PERM_INV_TRANSFERS_CANCEL"};

    @Autowired private ApplicationContext ctx;
    @Autowired private StockTransferService transferService;
    @Autowired private JdbcTemplate jdbc;

    private Phase1Fixtures fx;
    private Store west;
    private Store east;
    private Product cola;
    private User both;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        west = fx.store("West");
        east = fx.store("East");
        cola = fx.product("Cola", "1");
        both = fx.member("both", west, east);
    }

    @AfterEach
    void tearDown() {
        PauseOnStockLockConfig.reset();
        SecurityContextHolder.clearContext();
        fx.cleanUp();
    }

    private long draft(Store from, Store to, Object... productQty) {
        Phase1Fixtures.signInAs(both, TRANSFERS);
        try {
            TransferDtos.TransferCreateRequest r = new TransferDtos.TransferCreateRequest();
            r.setFromStoreId(from.getId());
            r.setToStoreId(to.getId());
            java.util.ArrayList<TransferDtos.TransferLineRequest> lines = new java.util.ArrayList<>();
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

    private Phase1Ops.Op complete(long id) {
        return Phase1Ops.prepare(both, TRANSFERS, () -> transferService.complete(id));
    }

    private String status(long id) {
        return jdbc.queryForObject("select status from stock_transfers where id = ?", String.class, id);
    }

    // ── a transfer completes once ───────────────────────────────────────

    @Test
    void twoConcurrentCompletionsMoveTheStockOnce() throws Exception {
        fx.stock(cola, west, "10");
        fx.stock(cola, east, "4");
        long id = draft(west, east, cola, 3);
        Phase1Ops.Op a = complete(id);
        Phase1Ops.Op b = complete(id);

        Phase1Ops.raceBehindAPausedOp(a, b);

        assertEquals(1, (a.failed() ? 0 : 1) + (b.failed() ? 0 : 1), "exactly one completion wins");
        assertEquals("Transfer already completed", (a.failed() ? a : b).message());
        assertEquals(0, new BigDecimal("7").compareTo(fx.qty(cola, west)), "left the source once");
        assertEquals(0, new BigDecimal("7").compareTo(fx.qty(cola, east)), "reached the destination once");
        assertEquals(1, fx.movements(west, "TRANSFER_OUT"));
        assertEquals(1, fx.movements(east, "TRANSFER_IN"));
        assertEquals("COMPLETED", status(id));
    }

    @Test
    void aCompletionAndACancelOfTheSameTransferCannotBothApply() throws Exception {
        fx.stock(cola, west, "10");
        fx.stock(cola, east, "4");
        long id = draft(west, east, cola, 3);
        Phase1Ops.Op complete = complete(id);
        Phase1Ops.Op cancel = Phase1Ops.prepare(both, TRANSFERS, () -> transferService.cancel(id));

        Phase1Ops.raceBehindAPausedOp(complete, cancel);

        assertFalse(complete.failed(), String.valueOf(complete.message()));
        assertEquals("Only draft transfers can be cancelled", cancel.message(), "the cancel waited, then found it completed");
        assertEquals("COMPLETED", status(id));
        assertEquals(0, new BigDecimal("7").compareTo(fx.qty(cola, west)));
    }

    // ── opposite directions: no deadlock, nothing lost ──────────────────

    @Test
    void oppositeDirectionTransfersOfTheSameProductNeitherDeadlockNorLoseStock() throws Exception {
        fx.stock(cola, west, "1000");
        fx.stock(cola, east, "1000");
        int rounds = 15;
        for (int round = 0; round < rounds; round++) {
            long westToEast = draft(west, east, cola, 2);
            long eastToWest = draft(east, west, cola, 3);
            CyclicBarrier gate = new CyclicBarrier(2);
            Phase1Ops.Op a = Phase1Ops.prepare(both, TRANSFERS, () -> {
                gate.await();
                return transferService.complete(westToEast);
            });
            Phase1Ops.Op b = Phase1Ops.prepare(both, TRANSFERS, () -> {
                gate.await();
                return transferService.complete(eastToWest);
            });
            a.start();
            b.start();
            assertFalse(a.failed(), "round " + round + ": " + a.message());
            assertFalse(b.failed(), "round " + round + ": " + b.message());
        }
        // each round: west -2 +3, east +2 -3
        assertEquals(0, new BigDecimal(1000 + rounds).compareTo(fx.qty(cola, west)));
        assertEquals(0, new BigDecimal(1000 - rounds).compareTo(fx.qty(cola, east)));
        assertEquals(0, new BigDecimal(2000).compareTo(fx.qty(cola, west).add(fx.qty(cola, east))), "stock is conserved");
        assertEquals(2 * rounds, fx.movements(west) );
    }

    @Test
    void manyTransfersOfTwoProductsInDifferentLineOrdersDoNotDeadlock() throws Exception {
        Product fanta = fx.product("Fanta", "1");
        fx.stock(cola, west, "500");
        fx.stock(cola, east, "500");
        fx.stock(fanta, west, "500");
        fx.stock(fanta, east, "500");
        for (int round = 0; round < 10; round++) {
            long one = draft(west, east, cola, 1, fanta, 1); // lines listed cola, fanta
            long two = draft(east, west, fanta, 1, cola, 1); // lines listed fanta, cola, opposite direction
            CyclicBarrier gate = new CyclicBarrier(2);
            Phase1Ops.Op a = Phase1Ops.prepare(both, TRANSFERS, () -> {
                gate.await();
                return transferService.complete(one);
            });
            Phase1Ops.Op b = Phase1Ops.prepare(both, TRANSFERS, () -> {
                gate.await();
                return transferService.complete(two);
            });
            a.start();
            b.start();
            assertFalse(a.failed(), "round " + round + ": " + a.message());
            assertFalse(b.failed(), "round " + round + ": " + b.message());
        }
        assertEquals(0, new BigDecimal(500).compareTo(fx.qty(cola, west)));
        assertEquals(0, new BigDecimal(500).compareTo(fx.qty(fanta, east)));
    }

    // ── a failing line rolls the whole transfer back ────────────────────

    @Test
    void aLaterLineThatFailsLeavesTheEarlierLinesUnapplied() throws Exception {
        Product fanta = fx.product("Fanta", "1");
        fx.stock(cola, west, "10");
        fx.stock(cola, east, "4");
        fx.stock(fanta, west, "1");
        long id = draft(west, east, cola, 2, fanta, 5); // the second line asks for more than exists

        Phase1Ops.Op op = complete(id);
        op.start();
        assertEquals("Insufficient stock for transfer", op.message());

        assertEquals("DRAFT", status(id));
        assertEquals(0, new BigDecimal("10").compareTo(fx.qty(cola, west)), "line 1 was not applied");
        assertEquals(0, new BigDecimal("4").compareTo(fx.qty(cola, east)));
        assertEquals(0, new BigDecimal("1").compareTo(fx.qty(fanta, west)));
        assertNull(fx.qty(fanta, east));
        assertEquals(0, fx.movements(west) + fx.movements(east));
    }
}
