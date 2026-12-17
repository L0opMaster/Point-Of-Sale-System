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
 * Phase 2B-2.1, committed mode (no test-wide transaction): direct supplier bills against the same purchase order, the
 * same products and a concurrent goods receipt. Same technique as {@link GoodsReceiptConcurrencyIntegrationTest}: the
 * first operation is PARKED (PauseOnStockLockConfig) right before its first locking read of a stock row - while it
 * already holds the purchase-order row, the order's lines and its first product row - and only then is the second
 * started; it must wait, and once the first is released it must see the first one's COMMITTED quantities. The 1.5 s the
 * helper waits only gives the second thread time to reach its blocking lock; the outcomes asserted here are impossible
 * unless it did wait.
 *
 * <p>Written without database access in this phase: NOT YET EXECUTED.
 */
@SpringBootTest
@Import(PauseOnStockLockConfig.class)
@TestPropertySource(locations = "classpath:application-test.properties")
class SupplierBillReceivingConcurrencyIntegrationTest {

    private static final String[] PURCHASING = {"ROLE_ACCOUNTANT", "PERM_PURCHASE_MANAGE"};

    @Autowired private ApplicationContext ctx;
    @Autowired private PurchasingWorkflowService purchasing;
    @SpyBean private ProductRepository productRepository;
    @SpyBean private StockItemRepository stockItemRepository;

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
        store = fx.store("BillConc");
        flour = fx.product("Flour", "2"); // created in this order: flour.id < sugar.id
        sugar = fx.product("Sugar", "2");
        assertTrue(flour.getId() < sugar.getId());
        member = fx.member("billReceiver", store);
    }

    @AfterEach
    void tearDown() {
        PauseOnStockLockConfig.reset();
        SecurityContextHolder.clearContext();
        bills.cleanUp();
        docs.cleanUp();
        fx.cleanUp();
    }

    private Phase1Ops.Op bill(PurchasingWorkflowDtos.SupplierInvoiceRequest request) {
        return Phase1Ops.prepare(member, PURCHASING, () -> purchasing.createSupplierInvoice(request));
    }

    private Phase1Ops.Op receipt(PurchasingWorkflowDtos.GoodsReceiptRequest request) {
        return Phase1Ops.prepare(member, PURCHASING, () -> purchasing.createGoodsReceipt(request));
    }

    // ── two bills, one outstanding quantity ─────────────────────────────

    @Test
    void twoBillsThatTogetherExceedTheOutstandingQuantity_theSecondIsRefusedWithABusinessError() throws Exception {
        fx.stock(flour, store, "10");
        PurchaseOrder po = docs.order(store, "APPROVED", flour, "10", "0");
        Long supplierId = po.getSupplier().getId();
        Phase1Ops.Op first = bill(bills.bill(supplierId, po.getId(), null, null, "CONC-A", flour, "6", "5", null));
        Phase1Ops.Op second = bill(bills.bill(supplierId, po.getId(), null, null, "CONC-B", flour, "6", "5", null));

        Phase1Ops.raceBehindAPausedOp(first, second);

        assertFalse(first.failed(), String.valueOf(first.message()));
        assertTrue(second.failed());
        assertInstanceOf(ApiException.class, second.outcome(), "a controlled 400, not an optimistic-lock / SQL error");
        assertEquals("Received quantity exceeds open quantity", second.message());
        PurchaseOrderLine line = docs.lineOf(po, flour);
        assertEquals(0, new BigDecimal("6").compareTo(docs.received(line)), "never more than ordered");
        assertEquals("PARTIALLY_RECEIVED", docs.status(po));
        assertEquals(0, new BigDecimal("16").compareTo(fx.qty(flour, store)), "10 + 6, once");
        assertEquals(1, bills.bills(supplierId), "the refused bill left no row");
        assertEquals(1, bills.billLines(supplierId));
        assertEquals(1, fx.movements(store, "GRN"));
        assertEquals("3.13", fx.productCost(flour), "(2 x 10 + 5 x 6) / 16 - one bill's worth");
    }

    @Test
    void twoBillsThatBothFit_bothApply_andTheCostIsTheSequentialResult() throws Exception {
        fx.stock(flour, store, "10");
        PurchaseOrder po = docs.order(store, "APPROVED", flour, "10", "0");
        Long supplierId = po.getSupplier().getId();
        Phase1Ops.Op first = bill(bills.bill(supplierId, po.getId(), null, null, "CONC-C", flour, "4", "5", null));
        Phase1Ops.Op second = bill(bills.bill(supplierId, po.getId(), null, null, "CONC-D", flour, "4", "5", null));

        Phase1Ops.raceBehindAPausedOp(first, second);

        assertFalse(first.failed(), String.valueOf(first.message()));
        assertFalse(second.failed(), String.valueOf(second.message()));
        assertEquals(0, new BigDecimal("8").compareTo(docs.received(docs.lineOf(po, flour))));
        assertEquals(0, new BigDecimal("18").compareTo(fx.qty(flour, store)));
        assertEquals(2, bills.bills(supplierId));
        // 2.86 after the first ((2 x 10 + 5 x 4) / 14); the second folds in the first's COMMITTED cost
        assertEquals("3.34", fx.productCost(flour), "no lost update of the product cost");
    }

    // ── a bill against a goods receipt, in both directions ──────────────

    @Test
    void aBillRacingAGoodsReceipt_cannotReceiveTheQuantityTheReceiptTook() throws Exception {
        fx.stock(flour, store, "10");
        PurchaseOrder po = docs.order(store, "APPROVED", flour, "10", "0");
        PurchaseOrderLine line = docs.lineOf(po, flour);
        Phase1Ops.Op goodsReceipt = receipt(docs.request(po, null, line, "6", "5"));
        Phase1Ops.Op bill = bill(bills.bill(po.getSupplier().getId(), po.getId(), null, null, "CONC-E", flour, "6", "5", null));

        Phase1Ops.raceBehindAPausedOp(goodsReceipt, bill); // the receipt holds the order; the bill must wait

        assertFalse(goodsReceipt.failed(), String.valueOf(goodsReceipt.message()));
        assertInstanceOf(ApiException.class, bill.outcome());
        assertEquals("Received quantity exceeds open quantity", bill.message());
        assertEquals(0, new BigDecimal("6").compareTo(docs.received(line)));
        assertEquals(0, new BigDecimal("16").compareTo(fx.qty(flour, store)));
        assertEquals(0, bills.bills(po.getSupplier().getId()));
    }

    @Test
    void aGoodsReceiptRacingABill_cannotReceiveTheQuantityTheBillTook() throws Exception {
        fx.stock(flour, store, "10");
        PurchaseOrder po = docs.order(store, "APPROVED", flour, "10", "0");
        PurchaseOrderLine line = docs.lineOf(po, flour);
        Phase1Ops.Op bill = bill(bills.bill(po.getSupplier().getId(), po.getId(), null, null, "CONC-F", flour, "6", "5", null));
        Phase1Ops.Op goodsReceipt = receipt(docs.request(po, null, line, "6", "5"));

        Phase1Ops.raceBehindAPausedOp(bill, goodsReceipt); // the bill holds the order; the receipt must wait

        assertFalse(bill.failed(), String.valueOf(bill.message()));
        assertInstanceOf(ApiException.class, goodsReceipt.outcome());
        assertEquals("Received quantity exceeds open quantity", goodsReceipt.message());
        assertEquals(0, new BigDecimal("6").compareTo(docs.received(line)));
        assertEquals(0, new BigDecimal("16").compareTo(fx.qty(flour, store)));
        assertEquals(0, docs.receipts(po));
    }

    // ── first-ever stock row ────────────────────────────────────────────

    @Test
    void aBillAndAGoodsReceiptOfTheSameNewProduct_createOneStockRow_andBothQuantitiesLand() throws Exception {
        assertEquals(0, docs.stockRows(sugar, store));
        PurchaseOrder poReceipt = docs.order(store, "APPROVED", sugar, "3", "0");
        PurchaseOrder poBill = docs.order(store, "APPROVED", sugar, "4", "0");
        Phase1Ops.Op goodsReceipt = receipt(docs.request(poReceipt, null, docs.lineOf(poReceipt, sugar), "3", "6"));
        Phase1Ops.Op bill = bill(bills.bill(poBill.getSupplier().getId(), poBill.getId(), null, null, "CONC-G", sugar, "4", "6", null));

        // different orders, so only the PRODUCT row lock separates them
        Phase1Ops.raceBehindAPausedOp(goodsReceipt, bill);

        assertFalse(goodsReceipt.failed(), String.valueOf(goodsReceipt.message()));
        assertFalse(bill.failed(), String.valueOf(bill.message()));
        assertEquals(1, docs.stockRows(sugar, store), "one stock row, no unique-key violation");
        assertEquals(0, new BigDecimal("7").compareTo(fx.qty(sugar, store)));
        assertEquals("6.00", fx.productCost(sugar));
        assertEquals("RECEIVED", docs.status(poReceipt));
        assertEquals("RECEIVED", docs.status(poBill));
    }

    // ── opposite product order ──────────────────────────────────────────

    @Test
    void aBillAndAGoodsReceiptOfTheSameProductsInOppositeOrder_doNotDeadlock() throws Exception {
        fx.stock(flour, store, "10");
        fx.stock(sugar, store, "10");
        PurchaseOrder poReceipt = docs.order(store, "APPROVED", flour, "5", "0", sugar, "5", "0");
        PurchaseOrder poBill = docs.order(store, "APPROVED", flour, "5", "0", sugar, "5", "0");
        // the receipt names flour then sugar; the bill names sugar then flour
        Phase1Ops.Op goodsReceipt = receipt(docs.request(poReceipt, null,
                docs.lineOf(poReceipt, flour), "2", "5", docs.lineOf(poReceipt, sugar), "2", "5"));
        Phase1Ops.Op bill = bill(bills.bill(poBill.getSupplier().getId(), poBill.getId(), null, null, "CONC-H",
                sugar, "3", "5", null, flour, "3", "5", null));

        // The receipt is parked holding flour's product row (the lowest id). A bill that took its products in request
        // order would now take sugar and wait for flour; the receipt, released, would then wait for sugar: a cycle.
        Phase1Ops.raceBehindAPausedOp(goodsReceipt, bill);

        assertFalse(goodsReceipt.failed(), "receipt: " + goodsReceipt.message());
        assertFalse(bill.failed(), "bill: " + bill.message());
        assertEquals(0, new BigDecimal("15").compareTo(fx.qty(flour, store)), "10 + 2 + 3");
        assertEquals(0, new BigDecimal("15").compareTo(fx.qty(sugar, store)));
        assertEquals(4, fx.movements(store, "GRN"));
    }

    @Test
    void aBillLocksItsProductsAscending_whateverTheLineOrder_onTheRealDatabase() {
        fx.stock(flour, store, "10");
        fx.stock(sugar, store, "10");
        PurchaseOrder po = docs.order(store, "APPROVED", flour, "5", "0", sugar, "5", "0");
        PurchasingWorkflowDtos.SupplierInvoiceRequest request = bills.bill(po.getSupplier().getId(), po.getId(), null, null,
                "CONC-SEQ", sugar, "1", "5", null, flour, "1", "5", null); // sugar first
        Mockito.clearInvocations(productRepository, stockItemRepository);

        Phase1Fixtures.signInAs(member, PURCHASING);
        try {
            purchasing.createSupplierInvoice(request);
        } finally {
            SecurityContextHolder.clearContext();
        }

        assertEquals(List.of("P" + flour.getId(), "S" + flour.getId() + "@" + store.getId(),
                "P" + sugar.getId(), "S" + sugar.getId() + "@" + store.getId()),
                LockSequence.firstAcquisitions(productRepository, stockItemRepository));
        assertEquals(2, fx.movements(store, "GRN"));
    }
}
