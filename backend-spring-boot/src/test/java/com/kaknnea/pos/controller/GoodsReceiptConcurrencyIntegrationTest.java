package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.LockSequence;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.PurchaseOrder;
import com.kaknnea.pos.domain.PurchaseOrderLine;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.PurchasingWorkflowDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.service.PurchasingWorkflowService;
import java.math.BigDecimal;
import java.util.List;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.Mockito;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.mock.mockito.SpyBean;
import org.springframework.context.ApplicationContext;
import org.springframework.context.annotation.Import;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.TestPropertySource;

/**
 * Phase 2A, committed mode (no test-wide transaction): every receipt is a real transaction on its own thread and the
 * assertions read the database through another connection.
 *
 * <p>A race is made deterministic by PARKING the first receipt (PauseOnStockLockConfig) right before its first
 * locking read of a stock row - while it already holds the purchase-order row, the order's lines and the first
 * product row - and only then starting the second. The second must wait; once the first is released the second sees
 * the first one's COMMITTED quantities. The 1.5 s the helper waits only gives the second thread time to reach its
 * blocking lock - what proves the interleaving is that the outcome is impossible unless the second waited.
 */
@SpringBootTest
@Import(PauseOnStockLockConfig.class)
@TestPropertySource(locations = "classpath:application-test.properties")
class GoodsReceiptConcurrencyIntegrationTest {

    private static final String[] PURCHASING = {"ROLE_CASHIER", "PERM_PURCHASE_MANAGE"};

    @Autowired private ApplicationContext ctx;
    @Autowired private PurchasingWorkflowService purchasing;
    @SpyBean private ProductRepository productRepository;
    @SpyBean private StockItemRepository stockItemRepository;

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
        store = fx.store("RecvConc");
        flour = fx.product("Flour", "2"); // created in this order: flour.id < sugar.id
        sugar = fx.product("Sugar", "2");
        assertTrue(flour.getId() < sugar.getId());
        member = fx.member("receiver", store);
    }

    @AfterEach
    void tearDown() {
        PauseOnStockLockConfig.reset();
        SecurityContextHolder.clearContext();
        gr.cleanUp();
        fx.cleanUp();
    }

    private Phase1Ops.Op receipt(PurchasingWorkflowDtos.GoodsReceiptRequest request) {
        return Phase1Ops.prepare(member, PURCHASING, () -> purchasing.createGoodsReceipt(request));
    }

    // ── 5. two receipts of the same order ───────────────────────────────

    @Test
    void twoReceiptsThatTogetherExceedTheOutstandingQuantity_theSecondIsRefusedWithABusinessError() throws Exception {
        fx.stock(flour, store, "10");
        PurchaseOrder po = gr.order(store, "APPROVED", flour, "10", "0");
        PurchaseOrderLine line = gr.lineOf(po, flour);
        Phase1Ops.Op first = receipt(gr.request(po, null, line, "6", "5"));
        Phase1Ops.Op second = receipt(gr.request(po, null, line, "6", "5"));

        Phase1Ops.raceBehindAPausedOp(first, second);

        assertFalse(first.failed(), String.valueOf(first.message()));
        assertTrue(second.failed());
        assertInstanceOf(ApiException.class, second.outcome(), "a controlled 400, not an optimistic-lock / SQL error");
        assertEquals("Received quantity exceeds open quantity", second.message());
        assertEquals(0, new BigDecimal("6").compareTo(gr.received(line)), "never more than ordered");
        assertEquals("PARTIALLY_RECEIVED", gr.status(po));
        assertEquals(0, new BigDecimal("16").compareTo(fx.qty(flour, store)), "10 + 6, once");
        assertEquals(1, gr.receipts(po));
        assertEquals(1, gr.receiptLines(po));
        assertEquals(1, gr.grnMovements(store));
        assertEquals("3.13", fx.productCost(flour), "(2 x 10 + 5 x 6) / 16 - one receipt's worth");
    }

    @Test
    void twoReceiptsThatBothFit_bothApply_andTheCostIsTheSequentialResult() throws Exception {
        fx.stock(flour, store, "10");
        PurchaseOrder po = gr.order(store, "APPROVED", flour, "10", "0");
        PurchaseOrderLine line = gr.lineOf(po, flour);
        Phase1Ops.Op first = receipt(gr.request(po, null, line, "4", "5"));
        Phase1Ops.Op second = receipt(gr.request(po, null, line, "4", "5"));

        Phase1Ops.raceBehindAPausedOp(first, second);

        assertFalse(first.failed(), String.valueOf(first.message()));
        assertFalse(second.failed(), String.valueOf(second.message()));
        assertEquals(0, new BigDecimal("8").compareTo(gr.received(line)));
        assertEquals(0, new BigDecimal("18").compareTo(fx.qty(flour, store)));
        assertEquals(2, gr.receipts(po));
        assertEquals(2, gr.grnMovements(store));
        // 2.86 after the first ((2 x 10 + 5 x 4) / 14); the second folds in ITS view of the first: (2.86 x 14 + 5 x 4) / 18
        assertEquals("3.34", fx.productCost(flour), "no lost update of the product cost");
        assertEquals("PARTIALLY_RECEIVED", gr.status(po));
    }

    @Test
    void theReceiptThatFillsTheOrderMakesARacingOneRefuseWithTheStatusMessage() throws Exception {
        fx.stock(flour, store, "10");
        PurchaseOrder po = gr.order(store, "APPROVED", flour, "10", "0");
        PurchaseOrderLine line = gr.lineOf(po, flour);
        Phase1Ops.Op fill = receipt(gr.request(po, null, line, "10", "5"));
        Phase1Ops.Op late = receipt(gr.request(po, null, line, "1", "5"));

        Phase1Ops.raceBehindAPausedOp(fill, late);

        assertFalse(fill.failed(), String.valueOf(fill.message()));
        assertEquals("Only approved purchase orders can be received", late.message(),
                "the waiting receipt re-reads the status under the lock and finds the order RECEIVED");
        assertEquals("RECEIVED", gr.status(po));
        assertEquals(0, new BigDecimal("20").compareTo(fx.qty(flour, store)));
        assertEquals(1, gr.grnMovements(store));
    }

    // ── 6. first-ever receipt: no stock row to lock ─────────────────────

    @Test
    void twoFirstEverReceiptsOfTheSameProduct_createOneStockRow_andBothQuantitiesLand() throws Exception {
        assertEquals(0, gr.stockRows(sugar, store));
        PurchaseOrder poA = gr.order(store, "APPROVED", sugar, "3", "0");
        PurchaseOrder poB = gr.order(store, "APPROVED", sugar, "4", "0");
        Phase1Ops.Op first = receipt(gr.request(poA, null, gr.lineOf(poA, sugar), "3", "6"));
        Phase1Ops.Op second = receipt(gr.request(poB, null, gr.lineOf(poB, sugar), "4", "6"));

        // different orders, so the order lock does not separate them: only the PRODUCT row lock does - the stock row
        // does not exist yet, and a lock on a missing row would not stop both inserting it
        Phase1Ops.raceBehindAPausedOp(first, second);

        assertFalse(first.failed(), String.valueOf(first.message()));
        assertFalse(second.failed(), String.valueOf(second.message()));
        assertEquals(1, gr.stockRows(sugar, store), "one stock row, no unique-key violation");
        assertEquals(0, new BigDecimal("7").compareTo(fx.qty(sugar, store)));
        assertEquals(2, gr.grnMovements(store));
        assertEquals("6.00", fx.productCost(sugar));
        assertEquals("RECEIVED", gr.status(poA));
        assertEquals("RECEIVED", gr.status(poB));
    }

    // ── 7. opposite product order ───────────────────────────────────────

    @Test
    void twoReceiptsOfTheSameProductsInOppositeRequestOrder_doNotDeadlock() throws Exception {
        fx.stock(flour, store, "10");
        fx.stock(sugar, store, "10");
        PurchaseOrder poA = gr.order(store, "APPROVED", flour, "5", "0", sugar, "5", "0");
        PurchaseOrder poB = gr.order(store, "APPROVED", sugar, "5", "0", flour, "5", "0");
        // A names flour then sugar; B names sugar then flour
        Phase1Ops.Op first = receipt(gr.request(poA, null, gr.lineOf(poA, flour), "2", "5", gr.lineOf(poA, sugar), "2", "5"));
        Phase1Ops.Op second = receipt(gr.request(poB, null, gr.lineOf(poB, sugar), "3", "5", gr.lineOf(poB, flour), "3", "5"));

        // A is parked holding flour's product row (the lowest id). If B took its products in request order it would
        // now take sugar and wait for flour; A, released, would then wait for sugar: a lock cycle.
        Phase1Ops.raceBehindAPausedOp(first, second);

        assertFalse(first.failed(), "A: " + first.message());
        assertFalse(second.failed(), "B: " + second.message());
        assertEquals(0, new BigDecimal("15").compareTo(fx.qty(flour, store)), "10 + 2 + 3");
        assertEquals(0, new BigDecimal("15").compareTo(fx.qty(sugar, store)));
        assertEquals(4, gr.grnMovements(store));
    }

    @Test
    void aReceiptLocksTheOrderThenItsLinesThenProductsAscending_whateverTheRequestOrder() {
        fx.stock(flour, store, "10");
        fx.stock(sugar, store, "10");
        PurchaseOrder po = gr.order(store, "APPROVED", flour, "5", "0", sugar, "5", "0");
        PurchasingWorkflowDtos.GoodsReceiptRequest request =
                gr.request(po, null, gr.lineOf(po, sugar), "1", "5", gr.lineOf(po, flour), "1", "5"); // sugar first
        Mockito.clearInvocations(productRepository, stockItemRepository);

        Phase1Fixtures.signInAs(member, PURCHASING);
        try {
            purchasing.createGoodsReceipt(request);
        } finally {
            SecurityContextHolder.clearContext();
        }

        assertEquals(List.of("P" + flour.getId(), "S" + flour.getId() + "@" + store.getId(),
                "P" + sugar.getId(), "S" + sugar.getId() + "@" + store.getId()),
                LockSequence.firstAcquisitions(productRepository, stockItemRepository));
        assertEquals(2, gr.grnMovements(store));
    }
}
