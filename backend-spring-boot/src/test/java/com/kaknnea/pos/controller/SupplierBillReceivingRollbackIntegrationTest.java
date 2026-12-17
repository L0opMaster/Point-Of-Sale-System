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
import java.util.List;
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
 * Phase 2B-2.1: a direct supplier bill is all-or-nothing. Committed mode, every assertion through another connection,
 * and - as in {@link GoodsReceiptRollbackIntegrationTest} - the fault is injected in Hibernate's postFlush callback,
 * AFTER the UPDATEs of the stock row, the product, the order line and the order were really executed (the test proves
 * that from the recorded SQL), so the rollback of those UPDATEs is observed and not assumed.
 *
 * <p>Written without database access in this phase: NOT YET EXECUTED.
 */
@SpringBootTest
@Import(FailOnNthMovementInsertConfig.class)
@TestPropertySource(locations = "classpath:application-test.properties")
class SupplierBillReceivingRollbackIntegrationTest {

    private static final String[] PURCHASING = {"ROLE_ACCOUNTANT", "PERM_PURCHASE_MANAGE"};

    @Autowired private ApplicationContext ctx;
    @Autowired private PurchasingWorkflowService purchasing;
    @Autowired private JdbcTemplate jdbc;

    private Phase1Fixtures fx;
    private GoodsReceiptFixtures docs;
    private SupplierBillFixtures bills;
    private Store store;
    private Product flour;
    private Product sugar;
    private User member;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        docs = new GoodsReceiptFixtures(ctx, fx);
        bills = new SupplierBillFixtures(ctx);
        store = fx.store("BillRollback");
        flour = fx.product("Flour", "2");
        sugar = fx.product("Sugar", "2");
        member = fx.member("billRoller", store);
    }

    @AfterEach
    void tearDown() {
        FailOnNthMovementInsertConfig.disarm();
        SecurityContextHolder.clearContext();
        bills.cleanUp();
        docs.cleanUp();
        fx.cleanUp();
    }

    @Test
    void aFailureAfterTheUpdatesWereFlushed_rollsBackTheWholeBill() {
        fx.stock(flour, store, "5"); // sugar has no stock row at all
        PurchaseOrder po = docs.order(store, "APPROVED", flour, "10", "0", sugar, "10", "0");
        PurchaseOrderLine flourLine = docs.lineOf(po, flour);
        PurchaseOrderLine sugarLine = docs.lineOf(po, sugar);
        Long supplierId = po.getSupplier().getId();
        // costs chosen so every committed value would differ from the original: flour (2x5 + 8x3)/8 = 4.25, sugar 9.00
        PurchasingWorkflowDtos.SupplierInvoiceRequest request = bills.bill(supplierId, po.getId(), null, null, "ROLLBACK-1",
                flour, "3", "8", null, sugar, "2", "9", null);
        int activitiesBefore = jdbc.queryForObject("select count(*) from purchase_activities", Integer.class);
        List<String> mustHaveRun = List.of("update stock_items", "update products", "update purchase_order_lines",
                "update purchase_orders");

        FailOnNthMovementInsertConfig.armFailAfterFlush(Thread.currentThread(), mustHaveRun);
        Phase1Fixtures.signInAs(member, PURCHASING);
        RuntimeException failure;
        try {
            failure = assertThrows(RuntimeException.class, () -> purchasing.createSupplierInvoice(request));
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
        List<String> ran = FailOnNthMovementInsertConfig.executedStatements();
        for (String prefix : mustHaveRun) {
            assertTrue(ran.stream().anyMatch(s -> s.startsWith(prefix)), prefix + " was executed before the fault; ran: " + ran);
        }
        assertEquals(1, ran.stream().filter(s -> s.startsWith("insert into supplier_invoices")).count());
        assertEquals(2, ran.stream().filter(s -> s.startsWith("insert into supplier_invoice_lines")).count());
        assertEquals(2, ran.stream().filter(s -> s.startsWith("insert into stock_movements")).count());
        assertEquals(1, ran.stream().filter(s -> s.startsWith("insert into stock_items")).count(), "the new sugar row");
        assertEquals(2, ran.stream().filter(s -> s.startsWith("insert into purchase_activities")).count(), "both log rows were attempted");

        // ---- as seen from another connection after the rollback: everything is as it was ----
        assertEquals(0, new BigDecimal("5").compareTo(fx.qty(flour, store)), "existing stock row's quantity");
        assertEquals("2.00", fx.productCost(flour), "first product's cost");
        assertEquals(0, docs.stockRows(sugar, store), "the new stock row does not exist");
        assertEquals("2.00", fx.productCost(sugar), "second product's cost");
        assertEquals(0, BigDecimal.ZERO.compareTo(docs.received(flourLine)), "first order line's received quantity");
        assertEquals(0, BigDecimal.ZERO.compareTo(docs.received(sugarLine)), "second order line's received quantity");
        assertEquals("APPROVED", docs.status(po), "order status");
        assertEquals(0, bills.bills(supplierId), "no supplier bill");
        assertEquals(0, bills.billLines(supplierId), "no supplier bill lines");
        assertEquals(0, fx.movements(store), "no movement of any kind");
        assertEquals(activitiesBefore, jdbc.queryForObject("select count(*) from purchase_activities", Integer.class),
                "no activity log row");

        // ---- the same bill now goes through, so nothing was left half-done ----
        Phase1Fixtures.signInAs(member, PURCHASING);
        try {
            assertEquals(true, purchasing.createSupplierInvoice(request).isStockApplied());
        } finally {
            SecurityContextHolder.clearContext();
        }
        assertEquals(0, new BigDecimal("8").compareTo(fx.qty(flour, store)));
        assertEquals(0, new BigDecimal("2").compareTo(fx.qty(sugar, store)));
        assertEquals("4.25", fx.productCost(flour));
        assertEquals("9.00", fx.productCost(sugar));
        assertEquals(0, new BigDecimal("3").compareTo(docs.received(flourLine)));
        assertEquals(0, new BigDecimal("2").compareTo(docs.received(sugarLine)));
        assertEquals("PARTIALLY_RECEIVED", docs.status(po));
        assertEquals(1, bills.bills(supplierId));
        assertEquals(2, fx.movements(store, "GRN"));
    }
}
