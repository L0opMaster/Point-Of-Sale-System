package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.GoodsReceipt;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.PurchaseOrder;
import com.kaknnea.pos.domain.PurchaseOrderLine;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.PurchasingWorkflowDtos;
import com.kaknnea.pos.repository.GoodsReceiptRepository;
import com.kaknnea.pos.repository.ProductRepository;
import jakarta.persistence.EntityManager;
import java.math.BigDecimal;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.transaction.annotation.Transactional;

/**
 * Phase 2B-2.1: what a DIRECT supplier bill (no goods receipt) may receive against a purchase order. Through the real
 * controller and security, single-threaded and rolled back, so these establish OUTCOMES: eligibility of the order, the
 * outstanding-quantity cap, which order line a bill line fulfils, product eligibility, and that every refusal leaves
 * stock, cost, movements, bills, the order's lines, its status and the activity log exactly as they were. Races and
 * the post-flush rollback are in the Concurrency / Rollback classes.
 *
 * <p>Written without database access in this phase: NOT YET EXECUTED.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class SupplierBillReceivingIntegrationTest {

    private static final String[] BILLING = {"ROLE_ACCOUNTANT", "PERM_PURCHASE_MANAGE"};
    private static final String NOT_OPEN = "Only approved purchase orders can be received";
    private static final String OVER = "Received quantity exceeds open quantity";

    @Autowired private MockMvc mockMvc;
    @Autowired private ObjectMapper json;
    @Autowired private ApplicationContext ctx;
    @Autowired private ProductRepository productRepository;
    @Autowired private GoodsReceiptRepository goodsReceiptRepository;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private EntityManager em;

    private Phase1Fixtures fx;
    private GoodsReceiptFixtures docs;
    private SupplierBillFixtures bills;
    private Store storeA;
    private Product flour;
    private Product sugar;
    private User member;
    private User outsider;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        docs = new GoodsReceiptFixtures(ctx, fx);
        bills = new SupplierBillFixtures(ctx);
        storeA = fx.store("Recv A");
        flour = fx.product("Flour", "2");
        sugar = fx.product("Sugar", "4");
        fx.stock(flour, storeA, "10");
        fx.stock(sugar, storeA, "10");
        member = fx.member("billMember", storeA);
        outsider = fx.user("billOutsider");
    }

    // ── helpers ─────────────────────────────────────────────────────────

    private MvcResult submit(String path, User who, Object body) throws Exception {
        return mockMvc.perform(post(path).contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsString(body))
                .with(Phase1Fixtures.as(who, BILLING))).andReturn();
    }

    private MvcResult bill(User who, PurchaseOrder po, String number, Object... lines) throws Exception {
        return submit("/api/supplier-invoices", who,
                bills.bill(po.getSupplier().getId(), po.getId(), null, null, number, lines));
    }

    private static String message(MvcResult r) throws Exception {
        return JsonPath.read(r.getResponse().getContentAsString(), "$.message");
    }

    private PurchaseOrder order(String status, String ordered, String received) {
        return docs.order(storeA, status, flour, ordered, received);
    }

    /** Everything a refused bill must leave alone. */
    private record State(BigDecimal flourStock, String flourCost, BigDecimal sugarStock, int bills, int movements,
            int activities) {}

    private State state() {
        return new State(fx.qty(flour, storeA), fx.productCost(flour), fx.qty(sugar, storeA),
                fx.count("select count(*) from supplier_invoices"), fx.movements(storeA),
                fx.count("select count(*) from purchase_activities"));
    }

    private void assertRefusedUntouched(State before, MvcResult r, String expectedMessage, PurchaseOrder... orders)
            throws Exception {
        assertEquals(400, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        if (expectedMessage != null) {
            assertEquals(expectedMessage, message(r));
        }
        assertUntouched(before, orders);
    }

    private void assertUntouched(State before, PurchaseOrder... orders) {
        State after = state();
        assertEquals(0, before.flourStock().compareTo(after.flourStock()), "flour stock");
        assertEquals(before.flourCost(), after.flourCost(), "flour cost");
        assertEquals(0, before.sugarStock().compareTo(after.sugarStock()), "sugar stock");
        assertEquals(before.bills(), after.bills(), "bill rows");
        assertEquals(before.movements(), after.movements(), "movements");
        assertEquals(before.activities(), after.activities(), "activity log rows");
        for (PurchaseOrder po : orders) {
            assertEquals(initialStatus.get(po.getId()), docs.status(po), "order status");
            for (PurchaseOrderLine line : po.getLines()) {
                assertEquals(0, initialReceived.get(line.getId()).compareTo(docs.received(line)), "order line received quantity");
            }
        }
    }

    private final java.util.Map<Long, String> initialStatus = new java.util.HashMap<>();
    private final java.util.Map<Long, BigDecimal> initialReceived = new java.util.HashMap<>();

    /** Remembers an order's status and received quantities so a refusal can be checked against them. */
    private PurchaseOrder remember(PurchaseOrder po) {
        initialStatus.put(po.getId(), docs.status(po));
        for (PurchaseOrderLine line : po.getLines()) {
            initialReceived.put(line.getId(), docs.received(line));
        }
        return po;
    }

    // ── 1 / 4 / 17: an eligible order, exact remainder, status ──────────

    @Test
    void aBillForAnApprovedOrder_receivesStock_andTheOrderBecomesPartiallyReceived() throws Exception {
        PurchaseOrder po = remember(order("APPROVED", "10", "0"));

        MvcResult r = bill(member, po, "B-1", flour, "4", "5", null);

        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(true, JsonPath.read(r.getResponse().getContentAsString(), "$.stockApplied"));
        assertEquals(storeA.getId().intValue(), (Integer) JsonPath.read(r.getResponse().getContentAsString(), "$.storeId"));
        assertEquals(0, new BigDecimal("14").compareTo(fx.qty(flour, storeA)));
        assertEquals(0, new BigDecimal("4").compareTo(docs.received(po.getLines().get(0))));
        assertEquals("PARTIALLY_RECEIVED", docs.status(po));
        assertEquals(1, fx.movements(storeA, "GRN"));
        assertEquals("2.86", fx.productCost(flour), "(2 x 10 + 5 x 4) / 14, rounded half-up to 2 decimals");
    }

    @Test
    void receivingExactlyTheRemainingQuantity_succeeds_andCompletesTheOrder() throws Exception {
        PurchaseOrder po = order("PARTIALLY_RECEIVED", "10", "4");

        MvcResult r = bill(member, po, "B-EXACT", flour, "6", "5", null);

        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(0, new BigDecimal("10").compareTo(docs.received(po.getLines().get(0))));
        assertEquals("RECEIVED", docs.status(po));
        assertEquals(0, new BigDecimal("16").compareTo(fx.qty(flour, storeA)));
    }

    // ── 2 / 3: ineligible orders ────────────────────────────────────────

    @Test
    void cancelledClosedDraftSubmittedAndReceivedOrders_areRefused_andNothingChanges() throws Exception {
        for (String status : new String[] {"CANCELLED", "CLOSED", "DRAFT", "SUBMITTED", "RECEIVED"}) {
            PurchaseOrder po = remember(order(status, "10", "0"));
            State before = state();

            MvcResult r = bill(member, po, "B-" + status, flour, "1", "5", null);

            assertRefusedUntouched(before, r, NOT_OPEN, po);
            assertEquals(status, docs.status(po), "an ineligible order is never moved to another status");
        }
    }

    // ── 5 / 6: the outstanding quantity ─────────────────────────────────

    @Test
    void moreThanTheRemainingQuantity_isRefused() throws Exception {
        PurchaseOrder po = remember(order("APPROVED", "10", "0"));
        State before = state();

        assertRefusedUntouched(before, bill(member, po, "B-11", flour, "11", "5", null), OVER, po);
        assertRefusedUntouched(before, bill(member, po, "B-1001", flour, "10.01", "5", null), OVER, po);
    }

    @Test
    void aPreviousGoodsReceipt_reducesWhatALaterBillMayReceive() throws Exception {
        PurchaseOrder po = order("APPROVED", "10", "0");
        PurchaseOrderLine line = docs.lineOf(po, flour);
        MvcResult grn = submit("/api/goods-receipts", member, docs.request(po, null, line, "6", "5"));
        assertEquals(200, grn.getResponse().getStatus(), grn.getResponse().getContentAsString());
        remember(po);
        State before = state();

        assertRefusedUntouched(before, bill(member, po, "B-5", flour, "5", "5", null), OVER, po);

        MvcResult fits = bill(member, po, "B-4", flour, "4", "5", null);
        assertEquals(200, fits.getResponse().getStatus(), fits.getResponse().getContentAsString());
        assertEquals(0, new BigDecimal("10").compareTo(docs.received(line)), "6 by the receipt + 4 by the bill, never more");
        assertEquals("RECEIVED", docs.status(po));
    }

    // ── 7: several lines, one order line ────────────────────────────────

    @Test
    void severalBillLinesForOneOrderLine_areAddedTogetherAgainstTheCap() throws Exception {
        PurchaseOrder po = remember(order("APPROVED", "10", "0"));
        State before = state();

        // 6 + 6 = 12 > 10, though each line fits on its own
        assertRefusedUntouched(before, bill(member, po, "B-6-6", flour, "6", "5", null, flour, "6", "5", null), OVER, po);

        MvcResult fits = bill(member, po, "B-5-5", flour, "5", "5", null, flour, "5", "5", null);
        assertEquals(200, fits.getResponse().getStatus(), fits.getResponse().getContentAsString());
        assertEquals(0, new BigDecimal("10").compareTo(docs.received(po.getLines().get(0))));
        assertEquals(0, new BigDecimal("20").compareTo(fx.qty(flour, storeA)));
        assertEquals("RECEIVED", docs.status(po));
    }

    @Test
    void theSameOrderLineNamedTwice_isRefused() throws Exception {
        PurchaseOrder po = remember(order("APPROVED", "10", "0"));
        PurchaseOrderLine line = docs.lineOf(po, flour);
        State before = state();

        MvcResult r = bill(member, po, "B-DUP", flour, "2", "5", line, flour, "2", "5", line);

        assertRefusedUntouched(before, r, "A purchase order line can appear only once in a supplier bill", po);
    }

    // ── 8 / 9: explicit order lines ─────────────────────────────────────

    @Test
    void anExplicitLineOfAnotherOrder_isRefused() throws Exception {
        PurchaseOrder po = remember(order("APPROVED", "10", "0"));
        PurchaseOrder other = remember(order("APPROVED", "10", "0"));
        State before = state();

        MvcResult r = bill(member, po, "B-FOREIGN", flour, "1", "5", docs.lineOf(other, flour));

        assertRefusedUntouched(before, r, "Purchase order line not found", po, other);
    }

    @Test
    void anExplicitLineForAnotherProduct_isRefused() throws Exception {
        PurchaseOrder po = remember(docs.order(storeA, "APPROVED", flour, "10", "0", sugar, "10", "0"));
        State before = state();

        // the bill line is sugar, the named order line is the flour one
        MvcResult r = bill(member, po, "B-MISMATCH", sugar, "1", "5", docs.lineOf(po, flour));

        assertRefusedUntouched(before, r, "Supplier bill line product does not match the purchase order line", po);
    }

    // ── 10 / 11: no line named ──────────────────────────────────────────

    @Test
    void withoutANamedLine_aSingleMatchingLineIsUsed_andOnlyThatLineMoves() throws Exception {
        PurchaseOrder po = docs.order(storeA, "APPROVED", flour, "10", "0", sugar, "10", "0");

        MvcResult r = bill(member, po, "B-ONE", sugar, "3", "6", null);

        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(0, new BigDecimal("3").compareTo(docs.received(docs.lineOf(po, sugar))));
        assertEquals(0, BigDecimal.ZERO.compareTo(docs.received(docs.lineOf(po, flour))), "the other line is untouched");
        assertEquals("PARTIALLY_RECEIVED", docs.status(po));
    }

    @Test
    void withoutANamedLine_severalMatchingLinesAreRefused_butANamedLineIsHonoured() throws Exception {
        PurchaseOrder po = remember(docs.order(storeA, "APPROVED", flour, "5", "0", flour, "5", "0"));
        PurchaseOrderLine first = po.getLines().get(0);
        PurchaseOrderLine second = po.getLines().get(1);
        State before = state();

        assertRefusedUntouched(before, bill(member, po, "B-AMBIG", flour, "2", "5", null),
                "The purchase order has several lines for this product; name the purchase order line", po);

        MvcResult named = bill(member, po, "B-SECOND", flour, "2", "5", second);
        assertEquals(200, named.getResponse().getStatus(), named.getResponse().getContentAsString());
        assertEquals(0, BigDecimal.ZERO.compareTo(docs.received(first)), "never 'the first matching line'");
        assertEquals(0, new BigDecimal("2").compareTo(docs.received(second)));
    }

    // ── 12 / 13: products ───────────────────────────────────────────────

    @Test
    void aProductThatIsNotOnTheOrder_isRefused() throws Exception {
        PurchaseOrder po = remember(order("APPROVED", "10", "0"));
        State before = state();

        MvcResult r = bill(member, po, "B-ABSENT", sugar, "1", "5", null);

        assertRefusedUntouched(before, r, "A supplier bill line is for a product that is not on the purchase order", po);
    }

    @Test
    void aNonPurchasableOrNonTrackedProduct_isRefusedOnAnOrder_butStillAcceptedOnABillWithNoOrder() throws Exception {
        sugar.setPurchasable(false);
        productRepository.saveAndFlush(sugar);
        Product service = fx.product("Delivery", "1");
        service.setTrackInventory(false);
        productRepository.saveAndFlush(service);
        PurchaseOrder po = remember(docs.order(storeA, "APPROVED", flour, "10", "0", sugar, "10", "0", service, "10", "0"));
        State before = state();

        MvcResult notPurchasable = bill(member, po, "B-NP", sugar, "1", "5", null);
        assertEquals(400, notPurchasable.getResponse().getStatus());
        assertEquals(true, message(notPurchasable).endsWith("is not allowed for purchasing"), message(notPurchasable));
        MvcResult notTracked = bill(member, po, "B-NT", service, "1", "5", null);
        assertEquals(400, notTracked.getResponse().getStatus());
        assertEquals(true, message(notTracked).endsWith("is not allowed for purchasing"), message(notTracked));
        assertUntouched(before, po);

        // no order: the rule is not applied - existing behaviour is kept
        MvcResult direct = submit("/api/supplier-invoices", member,
                bills.bill(fx.supplier().getId(), null, null, storeA.getId(), "B-DIRECT-NP", sugar, "2", "6", null));
        assertEquals(200, direct.getResponse().getStatus(), direct.getResponse().getContentAsString());
        assertEquals(0, new BigDecimal("12").compareTo(fx.qty(sugar, storeA)));
    }

    // ── 14: bills with no order ─────────────────────────────────────────

    @Test
    void aDirectBillWithNoOrder_behavesAsBefore() throws Exception {
        MvcResult r = submit("/api/supplier-invoices", member,
                bills.bill(fx.supplier().getId(), null, null, storeA.getId(), "B-PLAIN", flour, "2", "5", null, flour, "3", "5", null));

        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(true, JsonPath.read(r.getResponse().getContentAsString(), "$.stockApplied"));
        assertEquals(0, new BigDecimal("15").compareTo(fx.qty(flour, storeA)), "both lines of the same product are received");
        assertEquals(2, fx.movements(storeA, "GRN"));
    }

    // ── 15 / 16: bills with a goods receipt ─────────────────────────────

    @Test
    void aBillLinkedToAGoodsReceipt_doesNotReceiveTheStockAgain() throws Exception {
        PurchaseOrder po = order("APPROVED", "10", "0");
        PurchaseOrderLine line = docs.lineOf(po, flour);
        MvcResult grn = submit("/api/goods-receipts", member, docs.request(po, null, line, "6", "5"));
        assertEquals(200, grn.getResponse().getStatus(), grn.getResponse().getContentAsString());
        long grnId = ((Number) JsonPath.read(grn.getResponse().getContentAsString(), "$.id")).longValue();
        State before = state();

        MvcResult r = submit("/api/supplier-invoices", member,
                bills.bill(po.getSupplier().getId(), po.getId(), grnId, null, "B-GRN", flour, "6", "5", null));

        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(false, JsonPath.read(r.getResponse().getContentAsString(), "$.stockApplied"));
        assertEquals(0, before.flourStock().compareTo(fx.qty(flour, storeA)), "the receipt's 6 are not received a second time");
        assertEquals(0, new BigDecimal("6").compareTo(docs.received(line)));
        assertEquals(before.movements(), fx.movements(storeA));
    }

    @Test
    void aGoodsReceiptOfAnotherOrder_isRefused() throws Exception {
        PurchaseOrder po = remember(order("APPROVED", "10", "0"));
        PurchaseOrder otherOrder = order("APPROVED", "10", "0");
        GoodsReceipt receiptOfOther = new GoodsReceipt();
        receiptOfOther.setPurchaseOrder(otherOrder);
        receiptOfOther.setSupplier(otherOrder.getSupplier());
        receiptOfOther.setStore(storeA);
        receiptOfOther.setStatus("POSTED");
        receiptOfOther.setTotalAmount(BigDecimal.ZERO);
        receiptOfOther.setReceivedAt(Instant.now());
        receiptOfOther.setLines(new ArrayList<>());
        receiptOfOther = goodsReceiptRepository.saveAndFlush(receiptOfOther);
        // same supplier as the bill's order, so it is the order link - not the supplier rule - that refuses it
        jdbc.update("update goods_receipts set supplier_id = ? where id = ?", po.getSupplier().getId(), receiptOfOther.getId());
        em.clear();
        State before = state();

        MvcResult r = submit("/api/supplier-invoices", member,
                bills.bill(po.getSupplier().getId(), po.getId(), receiptOfOther.getId(), null, "B-WRONG-GRN", flour, "1", "5", null));

        assertRefusedUntouched(before, r, "Goods receipt does not belong to the purchase order of this supplier bill", po);
    }

    // ── 18: a failure on a later line leaves nothing ────────────────────

    @Test
    void aBadLaterLine_refusesTheWholeBill_andLeavesNothingBehind() throws Exception {
        PurchaseOrder po = remember(docs.order(storeA, "APPROVED", flour, "10", "0", sugar, "10", "0"));
        State before = state();

        // line 1 is fine; line 2 asks for more sugar than is outstanding
        assertRefusedUntouched(before, bill(member, po, "B-LATE", flour, "3", "8", null, sugar, "11", "9", null), OVER, po);
        // a zero quantity on the second line
        assertRefusedUntouched(before, bill(member, po, "B-ZERO", flour, "3", "8", null, sugar, "0", "9", null),
                "Invoice quantity must be greater than zero", po);
        // a negative unit cost on the second line
        assertRefusedUntouched(before, bill(member, po, "B-NEG", flour, "3", "8", null, sugar, "1", "-9", null),
                "Unit cost cannot be negative", po);
    }

    // ── 19: store authorization is unchanged ────────────────────────────

    @Test
    void aUserWithoutMembership_isStillRefused_beforeAnythingIsLocked() throws Exception {
        PurchaseOrder po = remember(order("APPROVED", "10", "0"));
        State before = state();

        MvcResult r = bill(outsider, po, "B-OUT", flour, "1", "5", null);

        assertEquals(403, r.getResponse().getStatus());
        assertUntouched(before, po);
    }
}
