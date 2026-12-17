package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.PurchaseOrder;
import com.kaknnea.pos.domain.PurchaseOrderLine;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.PurchasingWorkflowDtos;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.StoreRepository;
import java.math.BigDecimal;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.http.MediaType;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.transaction.annotation.Transactional;

/**
 * Phase 2A: what a goods receipt may and may not do, through the real controller and security. Single-threaded and
 * rolled back, so these tests establish the OUTCOMES (validation, authorization, partial / final receipts, cost); the
 * race and rollback behaviour is in {@link GoodsReceiptConcurrencyIntegrationTest}. Every refusal below is checked to
 * leave stock, cost, movements, receipts, the order's received quantities and its status exactly as they were.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class GoodsReceiptSafetyIntegrationTest {

    private static final String[] PURCHASING = {"ROLE_CASHIER", "PERM_PURCHASE_MANAGE"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ObjectMapper json;
    @Autowired private ApplicationContext ctx;
    @Autowired private StoreRepository storeRepository;
    @Autowired private DeviceRepository deviceRepository;
    @Autowired private RegisterRepository registerRepository;

    private Phase1Fixtures fx;
    private GoodsReceiptFixtures gr;
    private Store storeA;
    private Store storeB;
    private Product flour;
    private Product sugar;
    private User memberA;
    private User memberB;
    private User nobody;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        gr = new GoodsReceiptFixtures(ctx, fx);
        storeA = fx.store("Recv A");
        storeB = fx.store("Recv B");
        flour = fx.product("Flour", "2");
        sugar = fx.product("Sugar", "4");
        fx.stock(flour, storeA, "10");
        memberA = fx.member("recvA", storeA);
        memberB = fx.member("recvB", storeB);
        nobody = fx.user("recvNobody");
    }

    private MvcResult receive(User who, PurchasingWorkflowDtos.GoodsReceiptRequest request, String terminal) throws Exception {
        var b = post("/api/goods-receipts").contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsString(request));
        if (terminal != null) {
            b = b.header(StoreTerminals.HEADER, terminal);
        }
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, PURCHASING))).andReturn();
    }

    private static String message(MvcResult r) throws Exception {
        return JsonPath.read(r.getResponse().getContentAsString(), "$.message");
    }

    /** Everything a refused receipt must leave alone. */
    private record Snapshot(BigDecimal flourStock, String flourCost, int movements, int receipts, int receiptLines,
            BigDecimal received, String status) {}

    private Snapshot snapshot(PurchaseOrder po) {
        return new Snapshot(fx.qty(flour, storeA), fx.productCost(flour), fx.movements(storeA), gr.receipts(po),
                gr.receiptLines(po), gr.received(po.getLines().get(0)), gr.status(po));
    }

    private void assertRefusedUntouched(PurchaseOrder po, MvcResult result, int status, String message) throws Exception {
        Snapshot before = snapshotBefore;
        assertEquals(status, result.getResponse().getStatus(), result.getResponse().getContentAsString());
        if (message != null) {
            assertEquals(message, message(result));
        }
        Snapshot after = snapshot(po);
        assertEquals(before.flourStock().compareTo(after.flourStock()), 0, "stock");
        assertEquals(before.flourCost(), after.flourCost(), "cost");
        assertEquals(before.movements(), after.movements(), "movements");
        assertEquals(before.receipts(), after.receipts(), "receipt documents");
        assertEquals(before.receiptLines(), after.receiptLines(), "receipt lines");
        assertEquals(before.received().compareTo(after.received()), 0, "received quantity");
        assertEquals(before.status(), after.status(), "order status");
    }

    private Snapshot snapshotBefore;

    private PurchaseOrder approvedOrder(String ordered, String received) {
        PurchaseOrder po = gr.order(storeA, received.equals("0") ? "APPROVED" : "PARTIALLY_RECEIVED", flour, ordered, received);
        snapshotBefore = snapshot(po);
        return po;
    }

    // ── 1. duplicate lines in one request ───────────────────────────────

    @Test
    void twoLinesForTheSameOrderLine_areRefused_evenWhenEachFitsTheOutstandingQuantity() throws Exception {
        PurchaseOrder po = approvedOrder("10", "4"); // 6 still open
        PurchaseOrderLine line = gr.lineOf(po, flour);

        MvcResult r = receive(memberA, gr.request(po, null, line, "4", "5", line, "4", "5"), null);

        assertRefusedUntouched(po, r, 400, "A purchase order line can appear only once in a goods receipt");
        assertEquals(0, new BigDecimal("4").compareTo(gr.received(line)), "never more than ordered: 4 received + 8 requested > 10");
    }

    @Test
    void oneLineForEachOrderLineOfTheSameProduct_isStillAccepted_andTheProductIsLockedOnce() throws Exception {
        PurchaseOrder po = gr.order(storeA, "APPROVED", flour, "5", "0", flour, "5", "0");
        PurchaseOrderLine first = po.getLines().get(0);
        PurchaseOrderLine second = po.getLines().get(1);

        MvcResult r = receive(memberA, gr.request(po, null, first, "5", "5", second, "5", "5"), null);

        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(0, new BigDecimal("20").compareTo(fx.qty(flour, storeA)), "10 + 5 + 5");
        assertEquals(2, gr.grnMovements(storeA));
        assertEquals("RECEIVED", gr.status(po));
    }

    // ── 2. partial, then final ──────────────────────────────────────────

    @Test
    void aPartialReceiptThenTheRemainder_movesTheOrderThroughPartiallyReceivedToReceived() throws Exception {
        PurchaseOrder po = approvedOrder("10", "0");
        PurchaseOrderLine line = gr.lineOf(po, flour);

        MvcResult first = receive(memberA, gr.request(po, storeA.getId(), line, "6", "5"), null);
        assertEquals(200, first.getResponse().getStatus(), first.getResponse().getContentAsString());
        assertEquals("POSTED", JsonPath.read(first.getResponse().getContentAsString(), "$.status"));
        assertEquals("PARTIALLY_RECEIVED", gr.status(po));
        assertEquals(0, new BigDecimal("6").compareTo(gr.received(line)));
        assertEquals(0, new BigDecimal("16").compareTo(fx.qty(flour, storeA)));
        assertEquals(1, gr.grnMovements(storeA));
        assertEquals("3.13", fx.productCost(flour), "(2.00 x 10 + 5 x 6) / 16 = 3.125, rounded half-up to 2 decimals");

        MvcResult last = receive(memberA, gr.request(po, null, line, "4", "5"), null);
        assertEquals(200, last.getResponse().getStatus(), last.getResponse().getContentAsString());
        assertEquals("RECEIVED", gr.status(po));
        assertEquals(0, new BigDecimal("10").compareTo(gr.received(line)));
        assertEquals(0, new BigDecimal("20").compareTo(fx.qty(flour, storeA)));
        assertEquals(2, gr.grnMovements(storeA));
        assertEquals("3.50", fx.productCost(flour), "(3.13 x 16 + 5 x 4) / 20 = 3.504");
        assertEquals(2, gr.receipts(po));

        // nothing left to receive: the next receipt is refused, and the status check comes first
        MvcResult more = receive(memberA, gr.request(po, null, line, "1", "5"), null);
        assertEquals(400, more.getResponse().getStatus());
        assertEquals("Only approved purchase orders can be received", message(more));
    }

    @Test
    void theFirstEverReceiptCreatesTheStockRowInThePurchaseOrdersStore() throws Exception {
        PurchaseOrder po = gr.order(storeA, "APPROVED", sugar, "3", "0");
        assertEquals(0, gr.stockRows(sugar, storeA));

        MvcResult r = receive(memberA, gr.request(po, null, gr.lineOf(po, sugar), "3", "6"), null);

        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(1, gr.stockRows(sugar, storeA));
        assertEquals(0, new BigDecimal("3").compareTo(fx.qty(sugar, storeA)));
        assertEquals(0, gr.stockRows(sugar, storeB), "no other store was touched");
        assertEquals("6.00", fx.productCost(sugar), "(4 x 0 + 6 x 3) / 3 = 6");
    }

    // ── 3. quantity and reference validation ────────────────────────────

    @Test
    void zeroNegativeAndTooLargeQuantities_areRefused_withoutChangingAnything() throws Exception {
        PurchaseOrder po = approvedOrder("10", "4");
        PurchaseOrderLine line = gr.lineOf(po, flour);
        assertRefusedUntouched(po, receive(memberA, gr.request(po, null, line, "0", "5"), null), 400,
                "Received quantity must be greater than zero");
        assertRefusedUntouched(po, receive(memberA, gr.request(po, null, line, "-1", "5"), null), 400,
                "Received quantity must be greater than zero");
        assertRefusedUntouched(po, receive(memberA, gr.request(po, null, line, "6.01", "5"), null), 400,
                "Received quantity exceeds open quantity");
        assertRefusedUntouched(po, receive(memberA, gr.request(po, null, line, "1", "-5"), null), 400, "Unit cost cannot be negative");
    }

    @Test
    void anOrderLineOfAnotherOrderOrAnUnknownOne_isRefused() throws Exception {
        PurchaseOrder po = approvedOrder("10", "0");
        PurchaseOrder other = gr.order(storeA, "APPROVED", flour, "10", "0");
        PurchaseOrderLine foreign = gr.lineOf(other, flour);

        assertRefusedUntouched(po, receive(memberA, gr.request(po, null, foreign, "1", "5"), null), 400, "Purchase order line not found");
        assertEquals(0, BigDecimal.ZERO.compareTo(gr.received(foreign)), "the other order's line was not touched either");

        PurchasingWorkflowDtos.GoodsReceiptRequest unknown = gr.request(po, null, foreign, "1", "5");
        unknown.getLines().get(0).setPurchaseOrderLineId(999_999_999L);
        assertRefusedUntouched(po, receive(memberA, unknown, null), 400, "Purchase order line not found");
        unknown.getLines().get(0).setPurchaseOrderLineId(null);
        assertRefusedUntouched(po, receive(memberA, unknown, null), 400, "Purchase order line not found");
    }

    @Test
    void aReceiptStoreOtherThanTheOrdersStore_isRefused_evenForAMemberOfBoth() throws Exception {
        User both = fx.member("recvBoth", storeA, storeB);
        PurchaseOrder po = approvedOrder("10", "0");
        PurchaseOrderLine line = gr.lineOf(po, flour);

        MvcResult r = receive(both, gr.request(po, storeB.getId(), line, "1", "5"), null);

        assertRefusedUntouched(po, r, 400, "Goods receipt store must be the purchase order's store");
        assertEquals(0, gr.stockRows(flour, storeB), "nothing landed in the requested store");
        assertEquals(0, gr.grnMovements(storeB));
        // an unknown store id is the same refusal - there is no store-1 / first-store fallback
        assertRefusedUntouched(po, receive(both, gr.request(po, 999_999_999L, line, "1", "5"), null), 400,
                "Goods receipt store must be the purchase order's store");
    }

    @Test
    void aMemberOfAnotherStoreAndAUserWithNoStoreAreRefused_with403_andNothingChanges() throws Exception {
        PurchaseOrder po = approvedOrder("10", "0");
        PurchaseOrderLine line = gr.lineOf(po, flour);

        assertRefusedUntouched(po, receive(memberB, gr.request(po, null, line, "1", "5"), null), 403, null);
        assertRefusedUntouched(po, receive(memberB, gr.request(po, storeA.getId(), line, "1", "5"), null), 403, null);
        assertRefusedUntouched(po, receive(nobody, gr.request(po, null, line, "1", "5"), null), 403, null);
        assertEquals(0, gr.stockRows(flour, storeB));
    }

    @Test
    void aBoundDeviceReceivesOnlyForItsOwnStore() throws Exception {
        StoreTerminals terminals = new StoreTerminals(deviceRepository, registerRepository, storeRepository);
        String terminalA = terminals.forStore(storeA.getId());
        String terminalB = terminals.forStore(storeB.getId());
        PurchaseOrder po = approvedOrder("10", "0");
        PurchaseOrderLine line = gr.lineOf(po, flour);

        assertRefusedUntouched(po, receive(nobody, gr.request(po, null, line, "1", "5"), terminalB), 403, null);
        MvcResult ok = receive(nobody, gr.request(po, null, line, "1", "5"), terminalA);
        assertEquals(200, ok.getResponse().getStatus(), ok.getResponse().getContentAsString());
        assertEquals(0, new BigDecimal("11").compareTo(fx.qty(flour, storeA)));
    }

    @Test
    void anUnknownOrderAndAnOrderThatIsNotApproved_areRefusedWithTheExistingMessages() throws Exception {
        PurchaseOrder draft = gr.order(storeA, "SUBMITTED", flour, "10", "0");
        snapshotBefore = snapshot(draft);
        MvcResult notApproved = receive(memberA, gr.request(draft, null, gr.lineOf(draft, flour), "1", "5"), null);
        assertRefusedUntouched(draft, notApproved, 400, "Only approved purchase orders can be received");

        PurchaseOrder none = new PurchaseOrder();
        none.setId(999_999_999L);
        MvcResult missing = receive(memberA, gr.request(none, null), null);
        assertEquals(400, missing.getResponse().getStatus());
        assertEquals("Purchase order not found", message(missing));
        // and an approved order with no lines in the request
        PurchaseOrder po = approvedOrder("10", "0");
        MvcResult empty = receive(memberA, gr.request(po, null), null);
        assertRefusedUntouched(po, empty, 400, "Add at least one goods receipt line");
    }
}
