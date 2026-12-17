package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.GoodsReceipt;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.PurchaseOrder;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.Supplier;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.PurchasingWorkflowDtos;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.GoodsReceiptRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.StoreRepository;
import jakarta.persistence.EntityManager;
import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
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
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.annotation.Transactional;

/**
 * Phase 2B-1: every supplier-bill and supplier-payment MUTATION is authorized against the bill's store in the service,
 * and a bill's store, purchase order and goods receipt must agree. Access means membership of the store (or the store
 * of a bound device) - the ACCOUNTANT role used here grants nothing by itself. Top Management (the OWNER role holds
 * SYSTEM_GLOBAL_ACCESS) is the one exception: on a device that fixes no store it bills and pays for ANY store without a
 * membership (see the Top Management section at the end).
 *
 * <p>Single-threaded and rolled back: these establish OUTCOMES (who is let in, what is refused, that a refusal changes
 * nothing). They say nothing about races, over-receiving or reversal - those are later phases.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class SupplierBillStoreAuthorizationIntegrationTest {

    /** Roles that the controllers accept - and that must not, by themselves, open any store. */
    private static final String[] BILLING = {"ROLE_ACCOUNTANT", "PERM_PURCHASE_MANAGE"};

    /** Top Management: the OWNER role, which holds SYSTEM_GLOBAL_ACCESS - every store, no membership needed. */
    private static final String[] TOP_MANAGEMENT = {"ROLE_OWNER", "PERM_PURCHASE_MANAGE"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ObjectMapper json;
    @Autowired private ApplicationContext ctx;
    @Autowired private StoreRepository storeRepository;
    @Autowired private DeviceRepository deviceRepository;
    @Autowired private RegisterRepository registerRepository;
    @Autowired private GoodsReceiptRepository goodsReceiptRepository;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private EntityManager em;

    private Phase1Fixtures fx;
    private GoodsReceiptFixtures docs;
    private Store storeA;
    private Store storeB;
    private Product flour;
    private Supplier supplier;
    private User memberA;
    private User memberB;
    private User memberAB;
    private User nobody;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        docs = new GoodsReceiptFixtures(ctx, fx);
        storeA = fx.store("Bill A");
        storeB = fx.store("Bill B");
        flour = fx.product("Flour", "2");
        fx.stock(flour, storeA, "10");
        fx.stock(flour, storeB, "10");
        memberA = fx.member("billA", storeA);
        memberB = fx.member("billB", storeB);
        memberAB = fx.member("billAB", storeA, storeB);
        nobody = fx.user("billNobody");
        supplier = fx.supplier();
    }

    // ── helpers ─────────────────────────────────────────────────────────

    private MvcResult send(MockHttpServletRequestBuilder b, User who, Object body, String terminal) throws Exception {
        return send(b, who, BILLING, body, terminal);
    }

    private MvcResult send(MockHttpServletRequestBuilder b, User who, String[] authorities, Object body, String terminal) throws Exception {
        if (body != null) {
            b = b.contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsString(body));
        }
        if (terminal != null) {
            b = b.header(StoreTerminals.HEADER, terminal);
        }
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, authorities))).andReturn();
    }

    private MvcResult createBill(User who, PurchasingWorkflowDtos.SupplierInvoiceRequest request) throws Exception {
        return send(post("/api/supplier-invoices"), who, request, null);
    }

    private PurchasingWorkflowDtos.SupplierInvoiceRequest billRequest(Long storeId, PurchaseOrder po, GoodsReceipt gr, String number) {
        PurchasingWorkflowDtos.SupplierInvoiceRequest r = new PurchasingWorkflowDtos.SupplierInvoiceRequest();
        r.setSupplierId(po != null ? po.getSupplier().getId() : gr != null ? gr.getSupplier().getId() : supplier.getId());
        r.setPurchaseOrderId(po == null ? null : po.getId());
        r.setGoodsReceiptId(gr == null ? null : gr.getId());
        r.setStoreId(storeId);
        r.setInvoiceNumber(number);
        r.setInvoiceDate(LocalDate.now());
        r.setNotes("original");
        PurchasingWorkflowDtos.PurchaseDocumentLineRequest line = new PurchasingWorkflowDtos.PurchaseDocumentLineRequest();
        line.setProductId(flour.getId());
        line.setQuantity(new BigDecimal("2"));
        line.setUnitCost(new BigDecimal("5"));
        r.setLines(List.of(line));
        return r;
    }

    private PurchaseOrder order(Store store) {
        PurchaseOrder po = docs.order(store, "APPROVED", flour, "10", "0");
        return po;
    }

    private GoodsReceipt receipt(PurchaseOrder po) {
        GoodsReceipt gr = new GoodsReceipt();
        gr.setPurchaseOrder(po);
        gr.setSupplier(po.getSupplier());
        gr.setStore(po.getStore());
        gr.setStatus("POSTED");
        gr.setTotalAmount(BigDecimal.ZERO);
        gr.setReceivedAt(Instant.now());
        gr.setLines(new ArrayList<>());
        return goodsReceiptRepository.saveAndFlush(gr);
    }

    private static long id(MvcResult r) throws Exception {
        return ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.id")).longValue();
    }

    private int bills() {
        return fx.count("select count(*) from supplier_invoices");
    }

    private int payments() {
        return fx.count("select count(*) from supplier_payments");
    }

    private String billString(long id, String column) {
        em.flush();
        return jdbc.queryForObject("select " + column + " from supplier_invoices where id = ?", String.class, id);
    }

    private BigDecimal stock(Store s) {
        return fx.qty(flour, s);
    }

    /** A direct bill (no documents) created by a member of {@code store}; it receives 2 units into the store. */
    private long directBill(User member, Store store, String number) throws Exception {
        MvcResult r = createBill(member, billRequest(store.getId(), null, null, number));
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return id(r);
    }

    private PurchasingWorkflowDtos.SupplierPaymentRequest paymentRequest(long billId, String amount) {
        PurchasingWorkflowDtos.SupplierPaymentRequest p = new PurchasingWorkflowDtos.SupplierPaymentRequest();
        p.setSupplierInvoiceId(billId);
        p.setAmount(new BigDecimal(amount));
        return p;
    }

    // ── 1. creation: an authorized member ───────────────────────────────

    @Test
    void aMemberCreatesADirectBillInTheirStore_andItReceivesStockThere() throws Exception {
        MvcResult r = createBill(memberA, billRequest(storeA.getId(), null, null, "INV-1"));

        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(storeA.getId().intValue(), (Integer) JsonPath.read(r.getResponse().getContentAsString(), "$.storeId"));
        assertEquals(true, JsonPath.read(r.getResponse().getContentAsString(), "$.stockApplied"));
        assertEquals(0, new BigDecimal("12").compareTo(stock(storeA)));
        assertEquals(0, new BigDecimal("10").compareTo(stock(storeB)), "the other store is untouched");
    }

    // ── 2. creation: no membership means no bill, whatever the role ─────

    @Test
    void aUserWithoutMembership_cannotCreateABillForThatStore_evenWithTheAccountantRole() throws Exception {
        int before = bills();
        assertEquals(403, createBill(memberB, billRequest(storeA.getId(), null, null, "INV-X")).getResponse().getStatus());
        assertEquals(403, createBill(nobody, billRequest(storeA.getId(), null, null, "INV-X")).getResponse().getStatus());
        assertEquals(before, bills(), "no bill row");
        assertEquals(0, new BigDecimal("10").compareTo(stock(storeA)), "no stock");
        assertEquals(0, fx.movements(storeA));
    }

    @Test
    void aDirectBillStillNeedsAStore_andNeverFallsBackToAnotherOne() throws Exception {
        int before = bills();
        MvcResult r = createBill(memberAB, billRequest(null, null, null, "INV-NOSTORE"));
        assertEquals(400, r.getResponse().getStatus());
        assertEquals("Store is required for direct supplier bills", JsonPath.read(r.getResponse().getContentAsString(), "$.message"));
        assertEquals(before, bills());
        assertEquals(0, fx.movements(storeA) + fx.movements(storeB));
    }

    // ── 3 / 4. creation: documents of another store ─────────────────────

    @Test
    void aBillForAPurchaseOrderOfAnotherStore_isRefused_andChangesNothing() throws Exception {
        PurchaseOrder poInB = order(storeB);
        int before = bills();

        // memberA names their own store but the order is in B, where they are not a member: refused outright
        assertEquals(403, createBill(memberA, billRequest(storeA.getId(), poInB, null, "INV-PO1")).getResponse().getStatus());
        // a member of BOTH, naming A for an order in B: a controlled 400, the documents disagree
        MvcResult mismatch = createBill(memberAB, billRequest(storeA.getId(), poInB, null, "INV-PO2"));
        assertEquals(400, mismatch.getResponse().getStatus());
        assertEquals("Purchase order store does not match the supplier bill store",
                JsonPath.read(mismatch.getResponse().getContentAsString(), "$.message"));

        assertEquals(before, bills());
        assertEquals(0, new BigDecimal("10").compareTo(stock(storeA)));
        assertEquals(0, new BigDecimal("10").compareTo(stock(storeB)));
        assertEquals(0, BigDecimal.ZERO.compareTo(docs.received(poInB.getLines().get(0))), "the order was not touched");
        assertEquals("APPROVED", docs.status(poInB));
    }

    @Test
    void aBillForAGoodsReceiptOfAnotherStore_isRefused_andChangesNothing() throws Exception {
        GoodsReceipt grInB = receipt(order(storeB));
        int before = bills();

        assertEquals(403, createBill(memberA, billRequest(storeA.getId(), null, grInB, "INV-GR1")).getResponse().getStatus());
        MvcResult mismatch = createBill(memberAB, billRequest(storeA.getId(), null, grInB, "INV-GR2"));
        assertEquals(400, mismatch.getResponse().getStatus());
        assertEquals("Goods receipt store does not match the supplier bill store",
                JsonPath.read(mismatch.getResponse().getContentAsString(), "$.message"));

        assertEquals(before, bills());
        assertEquals(0, fx.movements(storeA) + fx.movements(storeB));
    }

    @Test
    void aPurchaseOrderAndAGoodsReceiptOfDifferentStores_cannotBeBilledTogether() throws Exception {
        PurchaseOrder poInA = order(storeA);
        GoodsReceipt grInB = receipt(order(storeB));
        // same supplier on both so the supplier rule is not what refuses it
        jdbc.update("update goods_receipts set supplier_id = ? where id = ?", poInA.getSupplier().getId(), grInB.getId());
        em.clear();
        GoodsReceipt reloaded = goodsReceiptRepository.findById(grInB.getId()).orElseThrow();
        PurchasingWorkflowDtos.SupplierInvoiceRequest request = billRequest(null, poInA, reloaded, "INV-MIX");
        int before = bills();

        MvcResult r = createBill(memberAB, request);

        assertEquals(400, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals("Goods receipt and purchase order must belong to the same store",
                JsonPath.read(r.getResponse().getContentAsString(), "$.message"));
        assertEquals(before, bills());
    }

    @Test
    void theClientSuppliedStoreCannotOverrideTheDocumentsStore() throws Exception {
        PurchaseOrder poInA = order(storeA);
        int before = bills();
        // memberB owns store B only: naming B for an order of A must not let them receive into A (or anywhere)
        assertEquals(403, createBill(memberB, billRequest(storeB.getId(), poInA, null, "INV-OVR")).getResponse().getStatus());
        assertEquals(before, bills());
        assertEquals(0, new BigDecimal("10").compareTo(stock(storeA)));
        assertEquals(0, new BigDecimal("10").compareTo(stock(storeB)));
        assertEquals("APPROVED", docs.status(poInA));
    }

    @Test
    void aBillForADocumentOfTheCallersStore_isAccepted_andTakesThatStore() throws Exception {
        PurchaseOrder poInA = order(storeA);
        MvcResult r = createBill(memberA, billRequest(null, poInA, null, "INV-OK"));
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(storeA.getId().intValue(), (Integer) JsonPath.read(r.getResponse().getContentAsString(), "$.storeId"));
    }

    // ── 5. editing ──────────────────────────────────────────────────────

    @Test
    void anAuthorizedUserEditsAConsistentBill_butCannotMoveItToAnotherStore() throws Exception {
        GoodsReceipt grInA = receipt(order(storeA));
        MvcResult created = createBill(memberA, billRequest(null, null, grInA, "INV-EDIT"));
        assertEquals(200, created.getResponse().getStatus(), created.getResponse().getContentAsString());
        long billId = id(created);

        PurchasingWorkflowDtos.SupplierInvoiceRequest edit = billRequest(storeA.getId(), null, grInA, "INV-EDIT");
        edit.setNotes("edited");
        MvcResult ok = send(put("/api/supplier-invoices/" + billId), memberA, edit, null);
        assertEquals(200, ok.getResponse().getStatus(), ok.getResponse().getContentAsString());
        assertEquals("edited", billString(billId, "notes"));

        // re-pointing the bill at a goods receipt of store B (the caller may use both stores) is refused
        GoodsReceipt grInB = receipt(order(storeB));
        PurchasingWorkflowDtos.SupplierInvoiceRequest move = billRequest(null, null, grInB, "INV-EDIT");
        move.setNotes("moved");
        MvcResult moved = send(put("/api/supplier-invoices/" + billId), memberAB, move, null);
        assertEquals(400, moved.getResponse().getStatus());
        assertEquals("A supplier bill cannot be moved to another store", JsonPath.read(moved.getResponse().getContentAsString(), "$.message"));
        assertEquals("edited", billString(billId, "notes"), "unchanged");
        assertEquals(grInA.getId().toString(), billString(billId, "goods_receipt_id"));
        assertEquals(storeA.getId().toString(), billString(billId, "store_id"));

        // naming another store while keeping the document is a plain disagreement
        PurchasingWorkflowDtos.SupplierInvoiceRequest clash = billRequest(storeB.getId(), null, grInA, "INV-EDIT");
        assertEquals(400, send(put("/api/supplier-invoices/" + billId), memberAB, clash, null).getResponse().getStatus());
        assertEquals(storeA.getId().toString(), billString(billId, "store_id"));
    }

    // ── 6. editing, voiding, deleting: not for another store's user ─────

    @Test
    void aUserOfAnotherStore_cannotEditVoidOrDeleteTheBill() throws Exception {
        long billId = directBill(memberA, storeA, "INV-PROT");
        int bills = bills();
        GoodsReceipt grInA = receipt(order(storeA));
        long linked = id(createBill(memberA, billRequest(null, null, grInA, "INV-PROT2")));
        PurchasingWorkflowDtos.SupplierInvoiceRequest edit = billRequest(storeA.getId(), null, grInA, "INV-PROT2");
        edit.setNotes("hijacked");

        assertEquals(403, send(put("/api/supplier-invoices/" + linked), memberB, edit, null).getResponse().getStatus());
        assertEquals(403, send(post("/api/supplier-invoices/" + billId + "/void"), memberB, null, null).getResponse().getStatus());
        assertEquals(403, send(delete("/api/supplier-invoices/" + billId), memberB, null, null).getResponse().getStatus());
        assertEquals(403, send(post("/api/supplier-invoices/" + billId + "/void"), nobody, null, null).getResponse().getStatus());

        assertEquals(bills + 1, bills(), "both bills still exist");
        assertEquals("original", billString(linked, "notes"));
        assertEquals("OPEN", billString(billId, "status"));
        assertEquals("1", billString(billId, "stock_applied"));
        assertEquals(0, new BigDecimal("12").compareTo(stock(storeA)), "the bill's stock was not reversed");
    }

    @Test
    void aMemberVoidsAndDeletesTheirOwnBills_asBefore() throws Exception {
        long toVoid = directBill(memberA, storeA, "INV-V1");
        long toDelete = directBill(memberA, storeA, "INV-V2");
        assertEquals(0, new BigDecimal("14").compareTo(stock(storeA)));

        assertEquals(200, send(post("/api/supplier-invoices/" + toVoid + "/void"), memberA, null, null).getResponse().getStatus());
        assertEquals("VOID", billString(toVoid, "status"));
        assertEquals(204, send(delete("/api/supplier-invoices/" + toDelete), memberA, null, null).getResponse().getStatus());
        assertEquals(0, new BigDecimal("10").compareTo(stock(storeA)), "both reversed, exactly as before this phase");
    }

    // ── 7 / 8. payments ─────────────────────────────────────────────────

    @Test
    void aMemberPaysTheirBill_butAUserOfAnotherStoreCannotCreateUpdateOrDeleteThePayment() throws Exception {
        long billId = directBill(memberA, storeA, "INV-PAY"); // total 10
        MvcResult paid = send(post("/api/supplier-payments"), memberA, paymentRequest(billId, "4"), null);
        assertEquals(200, paid.getResponse().getStatus(), paid.getResponse().getContentAsString());
        long paymentId = id(paid);
        assertEquals("4.00", billString(billId, "paid_amount"));

        // another store's user: create / update / delete are all refused and nothing moves
        int payments = payments();
        assertEquals(403, send(post("/api/supplier-payments"), memberB, paymentRequest(billId, "1"), null).getResponse().getStatus());
        assertEquals(403, send(put("/api/supplier-payments/" + paymentId), memberB, paymentRequest(billId, "2"), null).getResponse().getStatus());
        assertEquals(403, send(delete("/api/supplier-payments/" + paymentId), memberB, null, null).getResponse().getStatus());
        assertEquals(403, send(post("/api/supplier-payments"), nobody, paymentRequest(billId, "1"), null).getResponse().getStatus());
        assertEquals(payments, payments());
        assertEquals("4.00", billString(billId, "paid_amount"));
        assertEquals("PARTIAL", billString(billId, "status"));

        // the member may still change and delete it
        assertEquals(200, send(put("/api/supplier-payments/" + paymentId), memberA, paymentRequest(billId, "5"), null).getResponse().getStatus());
        assertEquals("5.00", billString(billId, "paid_amount"));
        assertEquals(204, send(delete("/api/supplier-payments/" + paymentId), memberA, null, null).getResponse().getStatus());
        assertEquals("0.00", billString(billId, "paid_amount"));
    }

    @Test
    void aPaymentCannotBeMovedToABillOfAnotherStore() throws Exception {
        long billInA = directBill(memberA, storeA, "INV-PA");
        long billInB = directBill(memberB, storeB, "INV-PB");
        long paymentId = id(send(post("/api/supplier-payments"), memberA, paymentRequest(billInA, "3"), null));

        // a caller who may use both stores: a plain refusal, the payment stays where it was
        MvcResult both = send(put("/api/supplier-payments/" + paymentId), memberAB, paymentRequest(billInB, "3"), null);
        assertEquals(400, both.getResponse().getStatus());
        assertEquals("A supplier payment cannot be moved to a bill of another store", JsonPath.read(both.getResponse().getContentAsString(), "$.message"));
        // a caller who may use only A: the target bill's store is not theirs
        assertEquals(403, send(put("/api/supplier-payments/" + paymentId), memberA, paymentRequest(billInB, "3"), null).getResponse().getStatus());

        assertEquals("3.00", billString(billInA, "paid_amount"));
        assertEquals("0.00", billString(billInB, "paid_amount"));
        assertEquals(billInA, jdbc.queryForObject("select supplier_invoice_id from supplier_payments where id = ?", Long.class, paymentId));
    }

    @Test
    void theStoreOfAPaymentIsTheBillsStore_notWhatTheRequestSays() throws Exception {
        long billInA = directBill(memberA, storeA, "INV-OVR2");
        // the payment request has no store field; one sent anyway is ignored, and does not open store A to B's user
        java.util.Map<String, Object> sneaky = new java.util.HashMap<>();
        sneaky.put("supplierInvoiceId", billInA);
        sneaky.put("amount", 1);
        sneaky.put("storeId", storeB.getId());
        int payments = payments();
        assertEquals(403, send(post("/api/supplier-payments"), memberB, sneaky, null).getResponse().getStatus());
        assertEquals(payments, payments());
        assertEquals("0.00", billString(billInA, "paid_amount"));
    }

    // ── bound devices ───────────────────────────────────────────────────

    @Test
    void aBoundDeviceActsOnlyForItsOwnStore() throws Exception {
        StoreTerminals terminals = new StoreTerminals(deviceRepository, registerRepository, storeRepository);
        String terminalA = terminals.forStore(storeA.getId());
        String terminalB = terminals.forStore(storeB.getId());
        int before = bills();

        assertEquals(403, send(post("/api/supplier-invoices"), nobody, billRequest(storeA.getId(), null, null, "INV-D1"), terminalB)
                .getResponse().getStatus());
        assertEquals(before, bills());
        MvcResult ok = send(post("/api/supplier-invoices"), nobody, billRequest(storeA.getId(), null, null, "INV-D2"), terminalA);
        assertEquals(200, ok.getResponse().getStatus(), ok.getResponse().getContentAsString());
        long billId = id(ok);
        assertEquals(403, send(post("/api/supplier-payments"), nobody, paymentRequest(billId, "1"), terminalB).getResponse().getStatus());
        assertEquals(200, send(post("/api/supplier-payments"), nobody, paymentRequest(billId, "1"), terminalA).getResponse().getStatus());
    }

    // ── legacy bills with no store ──────────────────────────────────────

    @Test
    void aLegacyBillWithoutAStoreIsAuthorizedThroughItsDocument_orRefusedWhenThereIsNone() throws Exception {
        GoodsReceipt grInA = receipt(order(storeA));
        long linked = id(createBill(memberA, billRequest(null, null, grInA, "INV-L1")));
        long direct = directBill(memberA, storeA, "INV-L2");
        em.flush();
        jdbc.update("update supplier_invoices set store_id = null where id in (?, ?)", linked, direct);
        em.clear();

        // linked: the goods receipt's store decides
        assertEquals(403, send(post("/api/supplier-invoices/" + linked + "/void"), memberB, null, null).getResponse().getStatus());
        assertEquals(200, send(post("/api/supplier-invoices/" + linked + "/void"), memberA, null, null).getResponse().getStatus());
        // direct: nothing to authorize against, so nobody may change it
        MvcResult r = send(post("/api/supplier-invoices/" + direct + "/void"), memberAB, null, null);
        assertEquals(400, r.getResponse().getStatus());
        assertEquals("Supplier bill has no store, so it cannot be changed. Set its store first.",
                JsonPath.read(r.getResponse().getContentAsString(), "$.message"));
    }

    // ── Top Management: every store, no membership ─────────────────────

    @Test
    void topManagementWithoutMembership_createsABillForAnyStore() throws Exception {
        int before = bills();
        MvcResult r = send(post("/api/supplier-invoices"), nobody, TOP_MANAGEMENT, billRequest(storeA.getId(), null, null, "INV-TM"), null);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(storeA.getId().intValue(), (Integer) JsonPath.read(r.getResponse().getContentAsString(), "$.storeId"));
        assertEquals(before + 1, bills());
        assertEquals(0, new BigDecimal("12").compareTo(stock(storeA)), "received into the named store");
        assertEquals(0, new BigDecimal("10").compareTo(stock(storeB)));
    }

    @Test
    void topManagementWithoutMembership_editsPaysAndVoidsABranchsBill() throws Exception {
        GoodsReceipt grInA = receipt(order(storeA));
        long linked = id(createBill(memberA, billRequest(null, null, grInA, "INV-TM2")));
        PurchasingWorkflowDtos.SupplierInvoiceRequest edit = billRequest(storeA.getId(), null, grInA, "INV-TM2");
        edit.setNotes("checked by head office");
        assertEquals(200, send(put("/api/supplier-invoices/" + linked), nobody, TOP_MANAGEMENT, edit, null).getResponse().getStatus());
        assertEquals("checked by head office", billString(linked, "notes"));

        long direct = directBill(memberA, storeA, "INV-TM3");
        assertEquals(200, send(post("/api/supplier-payments"), nobody, TOP_MANAGEMENT, paymentRequest(direct, "4"), null).getResponse().getStatus());
        assertEquals("4.00", billString(direct, "paid_amount"));

        assertEquals(200, send(post("/api/supplier-invoices/" + linked + "/void"), nobody, TOP_MANAGEMENT, null, null).getResponse().getStatus());
        assertEquals("VOID", billString(linked, "status"));
    }

    @Test
    void topManagementStillCannotMakeTheDocumentsDisagree() throws Exception {
        // all-stores access opens every store; it does not let a bill name one store for another store's order
        MvcResult r = send(post("/api/supplier-invoices"), nobody, TOP_MANAGEMENT, billRequest(storeA.getId(), order(storeB), null, "INV-TM4"), null);
        assertEquals(400, r.getResponse().getStatus());
        assertEquals("Purchase order store does not match the supplier bill store", JsonPath.read(r.getResponse().getContentAsString(), "$.message"));
    }
}
