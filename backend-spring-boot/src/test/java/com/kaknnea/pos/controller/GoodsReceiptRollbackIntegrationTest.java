package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.PurchaseOrder;
import com.kaknnea.pos.domain.PurchaseOrderLine;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.PurchasingWorkflowDtos;
import com.kaknnea.pos.service.PurchasingWorkflowService;
import java.math.BigDecimal;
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
 * Phase 2A: a goods receipt is all-or-nothing. Committed mode - no test-wide transaction, the service call is its own
 * real transaction - and every assertion reads the database through a different connection, so nothing here can pass
 * because a surrounding test transaction rolled everything back.
 *
 * <p>Two faults, because Hibernate sends a receipt's SQL in two groups: the INSERTs run immediately (the receipt, its
 * lines, each movement, a new stock row), the UPDATEs (existing stock row, product cost, order-line received quantity,
 * order status) are only sent when the session flushes. The first test fails in the middle of the INSERTs; the second
 * fails after a flush has executed the UPDATEs, and proves from the recorded SQL that they were executed first.
 */
@SpringBootTest
@Import(FailOnNthMovementInsertConfig.class)
@TestPropertySource(locations = "classpath:application-test.properties")
class GoodsReceiptRollbackIntegrationTest {

    private static final String[] PURCHASING = {"ROLE_CASHIER", "PERM_PURCHASE_MANAGE"};

    @Autowired private ApplicationContext ctx;
    @Autowired private PurchasingWorkflowService purchasing;
    @Autowired private JdbcTemplate jdbc;

    private Phase1Fixtures fx;
    private GoodsReceiptFixtures gr;
    private Store store;
    private Product flour;
    private Product sugar;
    private User member;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        gr = new GoodsReceiptFixtures(ctx, fx);
        store = fx.store("RecvRollback");
        flour = fx.product("Flour", "2");
        sugar = fx.product("Sugar", "2");
        member = fx.member("rollbacker", store);
    }

    @AfterEach
    void tearDown() {
        FailOnNthMovementInsertConfig.disarm();
        SecurityContextHolder.clearContext();
        gr.cleanUp();
        fx.cleanUp();
    }

    @Test
    void aFailureOnTheSecondMovementInsert_rollsBackTheInsertsAlreadyExecuted_andTheNewStockRow() {
        fx.stock(flour, store, "5"); // sugar has no stock row at all
        PurchaseOrder po = gr.order(store, "APPROVED", flour, "10", "0", sugar, "10", "0");
        PurchaseOrderLine flourLine = gr.lineOf(po, flour);
        PurchaseOrderLine sugarLine = gr.lineOf(po, sugar);
        PurchasingWorkflowDtos.GoodsReceiptRequest request =
                gr.request(po, null, flourLine, "3", "8", sugarLine, "2", "9");

        FailOnNthMovementInsertConfig.arm(Thread.currentThread(), 2);
        Phase1Fixtures.signInAs(member, PURCHASING);
        RuntimeException failure;
        try {
            failure = assertThrows(RuntimeException.class, () -> purchasing.createGoodsReceipt(request));
        } finally {
            SecurityContextHolder.clearContext();
            FailOnNthMovementInsertConfig.disarm();
        }
        Throwable root = failure;
        while (root.getCause() != null) {
            root = root.getCause();
        }
        assertTrue(String.valueOf(failure.getMessage()).contains("forced failure")
                || String.valueOf(root.getMessage()).contains("forced failure"), "the injected fault, not some other error: " + failure);
        // the first line's movement insert WAS executed (it is the 1st) and the 2nd was the one that failed
        assertEquals(2, FailOnNthMovementInsertConfig.movementInsertsSeen());

        // none of it survived, as seen from another connection
        assertEquals(0, new BigDecimal("5").compareTo(fx.qty(flour, store)), "first product's stock");
        assertEquals("2.00", fx.productCost(flour), "first product's cost");
        assertEquals(0, gr.stockRows(sugar, store), "no stock row was created for the second product");
        assertEquals("2.00", fx.productCost(sugar));
        assertEquals(0, fx.movements(store), "no movement of any kind");
        assertEquals(0, gr.receipts(po), "no goods receipt document");
        assertEquals(0, gr.receiptLines(po), "no goods receipt lines");
        assertEquals(0, BigDecimal.ZERO.compareTo(gr.received(flourLine)), "first order line's received quantity");
        assertEquals(0, BigDecimal.ZERO.compareTo(gr.received(sugarLine)));
        assertEquals("APPROVED", gr.status(po));
        // (the activity log is written after the line loop, so this fault never reaches it - the second test covers it)

        // and the order is intact and usable: the same receipt goes through once the fault is gone
        Phase1Fixtures.signInAs(member, PURCHASING);
        try {
            assertEquals("POSTED", purchasing.createGoodsReceipt(request).getStatus());
        } finally {
            SecurityContextHolder.clearContext();
        }
        assertEquals(0, new BigDecimal("8").compareTo(fx.qty(flour, store)));
        assertEquals(0, new BigDecimal("2").compareTo(fx.qty(sugar, store)));
        assertEquals("PARTIALLY_RECEIVED", gr.status(po));
    }

    /**
     * The fault fires in Hibernate's postFlush callback, after a flush has executed the UPDATEs - so the stock row,
     * the product cost, the order-line received quantities and the order status really were written inside the
     * transaction, together with every INSERT and the two activity-log rows, before it was rolled back.
     */
    @Test
    void aFailureAfterTheUpdatesWereFlushed_rollsBackStockCostReceivedQuantitiesStatusAndLog() {
        fx.stock(flour, store, "5"); // sugar has no stock row at all
        PurchaseOrder po = gr.order(store, "APPROVED", flour, "10", "0", sugar, "10", "0");
        PurchaseOrderLine flourLine = gr.lineOf(po, flour);
        PurchaseOrderLine sugarLine = gr.lineOf(po, sugar);
        // costs chosen so that every committed value would differ from the original: flour (2x5 + 8x3)/8 = 4.25, sugar 9.00
        PurchasingWorkflowDtos.GoodsReceiptRequest request =
                gr.request(po, null, flourLine, "3", "8", sugarLine, "2", "9");
        java.util.List<String> mustHaveRun = java.util.List.of("update stock_items", "update products",
                "update purchase_order_lines", "update purchase_orders");

        FailOnNthMovementInsertConfig.armFailAfterFlush(Thread.currentThread(), mustHaveRun);
        Phase1Fixtures.signInAs(member, PURCHASING);
        RuntimeException failure;
        try {
            failure = assertThrows(RuntimeException.class, () -> purchasing.createGoodsReceipt(request));
        } finally {
            SecurityContextHolder.clearContext();
            FailOnNthMovementInsertConfig.disarm();
        }
        Throwable cause = failure;
        boolean injected = false;
        while (cause != null) {
            injected |= String.valueOf(cause.getMessage()).contains("forced failure after flush");
            cause = cause.getCause();
        }
        assertTrue(injected, "the injected post-flush fault, not some other error: " + failure);
        assertTrue(FailOnNthMovementInsertConfig.flushFaultFired());

        // ---- evidence: what the database had been asked to do before the fault ----
        java.util.List<String> ran = FailOnNthMovementInsertConfig.executedStatements();
        for (String prefix : mustHaveRun) {
            assertTrue(ran.stream().anyMatch(s -> s.startsWith(prefix)), prefix + " was executed before the fault; ran: " + ran);
        }
        assertEquals(2, ran.stream().filter(s -> s.startsWith("insert into stock_movements")).count(), "both movements");
        assertEquals(1, ran.stream().filter(s -> s.startsWith("insert into goods_receipts")).count());
        assertEquals(2, ran.stream().filter(s -> s.startsWith("insert into goods_receipt_lines")).count());
        assertEquals(1, ran.stream().filter(s -> s.startsWith("insert into stock_items")).count(), "the new sugar row");
        assertEquals(2, ran.stream().filter(s -> s.startsWith("insert into purchase_activities")).count(), "both log rows were attempted");

        // ---- as seen from another connection after the rollback: everything is as it was ----
        assertEquals(0, new BigDecimal("5").compareTo(fx.qty(flour, store)), "existing stock row's quantity");
        assertEquals("2.00", fx.productCost(flour), "first product's cost");
        assertEquals(0, gr.stockRows(sugar, store), "the new stock row does not exist");
        assertEquals("2.00", fx.productCost(sugar), "second product's cost");
        assertEquals(0, BigDecimal.ZERO.compareTo(gr.received(flourLine)), "first order line's received quantity");
        assertEquals(0, BigDecimal.ZERO.compareTo(gr.received(sugarLine)), "second order line's received quantity");
        assertEquals("APPROVED", gr.status(po), "order status");
        assertEquals(0, gr.receipts(po), "no goods receipt document");
        assertEquals(0, gr.receiptLines(po), "no goods receipt lines");
        assertEquals(0, fx.movements(store), "no movement of any kind");
        assertEquals(0, jdbc.queryForObject("select count(*) from purchase_activities where document_type = 'PO' and document_id = ?",
                Integer.class, po.getId()), "no PO activity row");
        assertEquals(0, jdbc.queryForObject("select count(*) from purchase_activities where summary like ?",
                Integer.class, "%PO #" + po.getId() + "%"), "no GRN activity row (its receipt id was rolled back, so match on the PO)");

        // ---- the same receipt now goes through, so nothing was left half-done ----
        Phase1Fixtures.signInAs(member, PURCHASING);
        try {
            assertEquals("POSTED", purchasing.createGoodsReceipt(request).getStatus());
        } finally {
            SecurityContextHolder.clearContext();
        }
        assertEquals(0, new BigDecimal("8").compareTo(fx.qty(flour, store)));
        assertEquals(0, new BigDecimal("2").compareTo(fx.qty(sugar, store)));
        assertEquals("4.25", fx.productCost(flour));
        assertEquals("9.00", fx.productCost(sugar));
        assertEquals(0, new BigDecimal("3").compareTo(gr.received(flourLine)));
        assertEquals(0, new BigDecimal("2").compareTo(gr.received(sugarLine)));
        assertEquals("PARTIALLY_RECEIVED", gr.status(po));
        assertEquals(1, gr.receipts(po));
        assertEquals(2, gr.receiptLines(po));
        assertEquals(2, fx.movements(store, "GRN"));
    }
}
