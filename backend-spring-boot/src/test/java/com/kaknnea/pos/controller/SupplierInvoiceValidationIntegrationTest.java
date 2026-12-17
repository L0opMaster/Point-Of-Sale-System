package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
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
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.GoodsReceiptRepository;
import com.kaknnea.pos.service.PurchasingWorkflowService;
import jakarta.persistence.EntityManager;
import java.math.BigDecimal;
import java.time.Instant;
import java.util.ArrayList;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.annotation.Transactional;

/**
 * Phase 2B-3a: supplier invoice numbers are unique PER SUPPLIER (trimmed, case-insensitive, VOID bills included), on
 * creation and on edit, and the number and notes have length limits that answer 400 instead of a database error.
 *
 * <p>These are single-threaded outcome tests. They say nothing about two SIMULTANEOUS requests: an application-level
 * check cannot stop those - that needs a database unique constraint on (supplier_id, invoice_number), a separate,
 * unapproved step.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class SupplierInvoiceValidationIntegrationTest {

    private static final String[] BILLING = {"ROLE_ACCOUNTANT", "PERM_PURCHASE_MANAGE"};
    private static final String TAKEN = "This supplier already has a bill with this invoice number";

    @Autowired private MockMvc mockMvc;
    @Autowired private ObjectMapper json;
    @Autowired private ApplicationContext ctx;
    @Autowired private GoodsReceiptRepository goodsReceiptRepository;
    @Autowired private PurchasingWorkflowService purchasing;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private EntityManager em;

    private Phase1Fixtures fx;
    private GoodsReceiptFixtures docs;
    private SupplierBillFixtures bills;
    private Store storeA;
    private Store storeB;
    private Product flour;
    private Supplier supplierX;
    private Supplier supplierY;
    private User memberA;
    private User memberB;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        docs = new GoodsReceiptFixtures(ctx, fx);
        bills = new SupplierBillFixtures(ctx);
        storeA = fx.store("Num A");
        storeB = fx.store("Num B");
        flour = fx.product("Flour", "2");
        fx.stock(flour, storeA, "10");
        fx.stock(flour, storeB, "10");
        supplierX = fx.supplier();
        supplierY = fx.supplier();
        memberA = fx.member("numA", storeA);
        memberB = fx.member("numB", storeB);
    }

    // ── helpers ─────────────────────────────────────────────────────────

    private MvcResult send(MockHttpServletRequestBuilder b, User who, Object body) throws Exception {
        if (body != null) {
            b = b.contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsString(body));
        }
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, BILLING))).andReturn();
    }

    /** A direct bill (no documents) in {@code store}: it receives 1 unit of flour there. */
    private PurchasingWorkflowDtos.SupplierInvoiceRequest direct(Supplier supplier, Store store, String number) {
        return bills.bill(supplier.getId(), null, null, store.getId(), number, flour, "1", "5", null);
    }

    private MvcResult createDirect(User who, Supplier supplier, Store store, String number) throws Exception {
        return send(post("/api/supplier-invoices"), who, direct(supplier, store, number));
    }

    /** A goods receipt in store A owned by {@code supplier}, so a bill linked to it (which can still be edited) can be made. */
    private GoodsReceipt receiptOf(Supplier supplier) {
        PurchaseOrder po = docs.order(storeA, "APPROVED", flour, "10", "0");
        GoodsReceipt gr = new GoodsReceipt();
        gr.setPurchaseOrder(po);
        gr.setSupplier(supplier);
        gr.setStore(storeA);
        gr.setStatus("POSTED");
        gr.setTotalAmount(BigDecimal.ZERO);
        gr.setReceivedAt(Instant.now());
        gr.setLines(new ArrayList<>());
        return goodsReceiptRepository.saveAndFlush(gr);
    }

    private PurchasingWorkflowDtos.SupplierInvoiceRequest linked(Supplier supplier, GoodsReceipt gr, String number) {
        return bills.bill(supplier.getId(), null, gr.getId(), null, number, flour, "1", "5", null);
    }

    private long createLinked(Supplier supplier, String number) throws Exception {
        MvcResult r = send(post("/api/supplier-invoices"), memberA, linked(supplier, receiptOf(supplier), number));
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return id(r);
    }

    private static long id(MvcResult r) throws Exception {
        return ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.id")).longValue();
    }

    private static String message(MvcResult r) throws Exception {
        return JsonPath.read(r.getResponse().getContentAsString(), "$.message");
    }

    private String stored(long billId, String column) {
        em.flush();
        return jdbc.queryForObject("select " + column + " from supplier_invoices where id = ?", String.class, billId);
    }

    private int billRows() {
        return fx.count("select count(*) from supplier_invoices");
    }

    /** What a refused request must leave alone. */
    private record State(int bills, BigDecimal stockA, BigDecimal stockB, int movements, String cost, int activities) {}

    private State state() {
        return new State(billRows(), fx.qty(flour, storeA), fx.qty(flour, storeB), fx.movements(storeA) + fx.movements(storeB),
                fx.productCost(flour), fx.count("select count(*) from purchase_activities"));
    }

    private void assertUnchanged(State before) {
        State after = state();
        assertEquals(before.bills(), after.bills(), "bill rows");
        assertEquals(0, before.stockA().compareTo(after.stockA()), "stock in A");
        assertEquals(0, before.stockB().compareTo(after.stockB()), "stock in B");
        assertEquals(before.movements(), after.movements(), "movements");
        assertEquals(before.cost(), after.cost(), "product cost");
        assertEquals(before.activities(), after.activities(), "activity log");
    }

    // ── uniqueness per supplier ─────────────────────────────────────────

    @Test
    void theSameNumberForTheSameSupplier_isRefused_andReceivesNothing() throws Exception {
        assertEquals(200, createDirect(memberA, supplierX, storeA, "INV-1").getResponse().getStatus());
        State before = state();

        MvcResult again = createDirect(memberA, supplierX, storeA, "INV-1");

        assertEquals(400, again.getResponse().getStatus());
        assertEquals(TAKEN, message(again));
        assertUnchanged(before);
        assertEquals(0, new BigDecimal("11").compareTo(fx.qty(flour, storeA)), "the first bill's unit, once");
    }

    @Test
    void theSameNumberForAnotherSupplier_isAllowed() throws Exception {
        assertEquals(200, createDirect(memberA, supplierX, storeA, "INV-SHARED").getResponse().getStatus());

        MvcResult other = createDirect(memberA, supplierY, storeA, "INV-SHARED");

        assertEquals(200, other.getResponse().getStatus(), other.getResponse().getContentAsString());
        assertEquals(2, fx.count("select count(*) from supplier_invoices where invoice_number = 'INV-SHARED'"));
    }

    @Test
    void theNumberIsPerSupplier_notPerStore() throws Exception {
        assertEquals(200, createDirect(memberA, supplierX, storeA, "INV-ST").getResponse().getStatus());
        State before = state();

        // the same supplier, another store the caller is a member of: still one number per supplier
        MvcResult inB = createDirect(memberB, supplierX, storeB, "INV-ST");

        assertEquals(400, inB.getResponse().getStatus());
        assertEquals(TAKEN, message(inB));
        assertUnchanged(before);
    }

    @Test
    void aVoidedBillsNumberStaysReserved() throws Exception {
        long billId = id(createDirect(memberA, supplierX, storeA, "INV-VOID"));
        assertEquals(200, send(post("/api/supplier-invoices/" + billId + "/void"), memberA, null).getResponse().getStatus());
        assertEquals("VOID", stored(billId, "status"));
        State before = state();

        MvcResult reuse = createDirect(memberA, supplierX, storeA, "INV-VOID");

        assertEquals(400, reuse.getResponse().getStatus());
        assertEquals(TAKEN, message(reuse));
        assertUnchanged(before);
    }

    // ── normalization ───────────────────────────────────────────────────

    @Test
    void whitespaceAroundTheNumberIsTrimmed_forStorageAndForTheComparison() throws Exception {
        MvcResult first = createDirect(memberA, supplierX, storeA, "  INV-W  ");
        assertEquals(200, first.getResponse().getStatus(), first.getResponse().getContentAsString());
        assertEquals("INV-W", JsonPath.read(first.getResponse().getContentAsString(), "$.invoiceNumber"));
        assertEquals("INV-W", stored(id(first), "invoice_number"), "stored trimmed");
        State before = state();

        assertEquals(TAKEN, message(createDirect(memberA, supplierX, storeA, "INV-W")));
        assertEquals(TAKEN, message(createDirect(memberA, supplierX, storeA, "   INV-W")));
        assertEquals(TAKEN, message(createDirect(memberA, supplierX, storeA, "INV-W\t")));
        assertUnchanged(before);
    }

    @Test
    void caseVariants_areTheSameNumber_matchingTheColumnsCaseInsensitiveCollation() throws Exception {
        MvcResult first = createDirect(memberA, supplierX, storeA, "Inv-Case");
        assertEquals(200, first.getResponse().getStatus());
        assertEquals("Inv-Case", stored(id(first), "invoice_number"), "the number is stored as typed, not folded");
        State before = state();

        MvcResult upper = createDirect(memberA, supplierX, storeA, "INV-CASE");

        assertEquals(400, upper.getResponse().getStatus());
        assertEquals(TAKEN, message(upper));
        assertUnchanged(before);
    }

    // ── editing ─────────────────────────────────────────────────────────

    @Test
    void editingABillWithoutChangingItsOwnNumber_isAllowed() throws Exception {
        long billId = createLinked(supplierX, "INV-E");
        GoodsReceipt gr = goodsReceiptRepository.findById(Long.parseLong(stored(billId, "goods_receipt_id"))).orElseThrow();
        PurchasingWorkflowDtos.SupplierInvoiceRequest edit = linked(supplierX, gr, "INV-E");
        edit.setNotes("edited");

        MvcResult r = send(put("/api/supplier-invoices/" + billId), memberA, edit);

        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals("edited", stored(billId, "notes"));
        // ... and the number may differ only in case or padding from itself
        edit.setInvoiceNumber("  inv-e ");
        assertEquals(200, send(put("/api/supplier-invoices/" + billId), memberA, edit).getResponse().getStatus());
        assertEquals("inv-e", stored(billId, "invoice_number"));
    }

    @Test
    void editingABillToAnotherBillsNumber_isRefused_andChangesNothing() throws Exception {
        long first = createLinked(supplierX, "INV-E1");
        long second = createLinked(supplierX, "INV-E2");
        GoodsReceipt gr = goodsReceiptRepository.findById(Long.parseLong(stored(second, "goods_receipt_id"))).orElseThrow();
        PurchasingWorkflowDtos.SupplierInvoiceRequest edit = linked(supplierX, gr, " inv-e1 ");
        edit.setNotes("should not be saved");
        State before = state();

        MvcResult r = send(put("/api/supplier-invoices/" + second), memberA, edit);

        assertEquals(400, r.getResponse().getStatus());
        assertEquals(TAKEN, message(r));
        assertEquals("INV-E2", stored(second, "invoice_number"));
        assertEquals("INV-E1", stored(first, "invoice_number"));
        assertUnchanged(before);
    }

    @Test
    void editingToANumberOfAVoidedBill_isRefused() throws Exception {
        long voided = id(createDirect(memberA, supplierX, storeA, "INV-OLD"));
        assertEquals(200, send(post("/api/supplier-invoices/" + voided + "/void"), memberA, null).getResponse().getStatus());
        long editable = createLinked(supplierX, "INV-NEW");
        GoodsReceipt gr = goodsReceiptRepository.findById(Long.parseLong(stored(editable, "goods_receipt_id"))).orElseThrow();

        MvcResult r = send(put("/api/supplier-invoices/" + editable), memberA, linked(supplierX, gr, "INV-OLD"));

        assertEquals(400, r.getResponse().getStatus());
        assertEquals(TAKEN, message(r));
        assertEquals("INV-NEW", stored(editable, "invoice_number"));
    }

    // ── a duplicate must not receive stock against a purchase order ─────

    @Test
    void aRefusedDuplicateOnAPurchaseOrder_receivesNothingAndLeavesTheOrderAlone() throws Exception {
        PurchaseOrder po = docs.order(storeA, "APPROVED", flour, "10", "0");
        PurchasingWorkflowDtos.SupplierInvoiceRequest first =
                bills.bill(po.getSupplier().getId(), po.getId(), null, null, "INV-PO", flour, "4", "5", null);
        assertEquals(200, send(post("/api/supplier-invoices"), memberA, first).getResponse().getStatus());
        State before = state();

        MvcResult dup = send(post("/api/supplier-invoices"), memberA,
                bills.bill(po.getSupplier().getId(), po.getId(), null, null, "inv-po", flour, "3", "5", null));

        assertEquals(400, dup.getResponse().getStatus());
        assertEquals(TAKEN, message(dup));
        assertUnchanged(before);
        assertEquals(0, new BigDecimal("4").compareTo(docs.received(po.getLines().get(0))), "only the first bill's 4");
        assertEquals("PARTIALLY_RECEIVED", docs.status(po));
    }

    // ── no leak across stores ───────────────────────────────────────────

    @Test
    void aCallerWithoutAccessToTheStore_getsAForbidden_notADuplicateAnswer() throws Exception {
        assertEquals(200, createDirect(memberA, supplierX, storeA, "INV-HIDDEN").getResponse().getStatus());
        State before = state();

        // B's member asks for store A with a number that IS taken: the answer must not reveal that
        MvcResult probe = createDirect(memberB, supplierX, storeA, "INV-HIDDEN");

        assertEquals(403, probe.getResponse().getStatus());
        assertUnchanged(before);

        long billId = createLinked(supplierX, "INV-HIDDEN2");
        GoodsReceipt gr = goodsReceiptRepository.findById(Long.parseLong(stored(billId, "goods_receipt_id"))).orElseThrow();
        assertEquals(403, send(put("/api/supplier-invoices/" + billId), memberB, linked(supplierX, gr, "INV-HIDDEN")).getResponse().getStatus());
    }

    // ── length limits ───────────────────────────────────────────────────

    @Test
    void anInvoiceNumberOf120CharactersIsAccepted_121IsA400WithAFieldError() throws Exception {
        String max = "N".repeat(120);
        MvcResult ok = createDirect(memberA, supplierX, storeA, max);
        assertEquals(200, ok.getResponse().getStatus(), ok.getResponse().getContentAsString());
        assertEquals(max, stored(id(ok), "invoice_number"));
        State before = state();

        MvcResult tooLong = createDirect(memberA, supplierY, storeA, "N".repeat(121));

        assertEquals(400, tooLong.getResponse().getStatus());
        assertEquals("Validation failed", message(tooLong));
        assertEquals("Invoice number cannot be longer than 120 characters",
                JsonPath.read(tooLong.getResponse().getContentAsString(), "$.errors.invoiceNumber"));
        assertUnchanged(before);
    }

    @Test
    void notesOf255CharactersAreAccepted_256IsA400WithAFieldError_andNothingIsTruncated() throws Exception {
        PurchasingWorkflowDtos.SupplierInvoiceRequest ok = direct(supplierX, storeA, "INV-N1");
        ok.setNotes("n".repeat(255));
        MvcResult accepted = send(post("/api/supplier-invoices"), memberA, ok);
        assertEquals(200, accepted.getResponse().getStatus(), accepted.getResponse().getContentAsString());
        assertEquals("n".repeat(255), stored(id(accepted), "notes"));
        State before = state();

        PurchasingWorkflowDtos.SupplierInvoiceRequest tooLong = direct(supplierX, storeA, "INV-N2");
        tooLong.setNotes("n".repeat(256));
        MvcResult refused = send(post("/api/supplier-invoices"), memberA, tooLong);

        assertEquals(400, refused.getResponse().getStatus());
        assertEquals("Notes cannot be longer than 255 characters",
                JsonPath.read(refused.getResponse().getContentAsString(), "$.errors.notes"));
        assertUnchanged(before);
    }

    @Test
    void theServiceItselfAlsoRefusesOverlongTextAndAnEmptyNumber_forCallersThatBypassTheController() {
        Phase1Fixtures.signInAs(memberA, BILLING);
        try {
            PurchasingWorkflowDtos.SupplierInvoiceRequest number = direct(supplierX, storeA, "x");
            number.setInvoiceNumber("N".repeat(121));
            assertEquals("Invoice number cannot be longer than 120 characters",
                    assertThrows(ApiException.class, () -> purchasing.createSupplierInvoice(number)).getMessage());

            PurchasingWorkflowDtos.SupplierInvoiceRequest notes = direct(supplierX, storeA, "INV-S1");
            notes.setNotes("n".repeat(256));
            assertEquals("Notes cannot be longer than 255 characters",
                    assertThrows(ApiException.class, () -> purchasing.createSupplierInvoice(notes)).getMessage());

            PurchasingWorkflowDtos.SupplierInvoiceRequest blank = direct(supplierX, storeA, "x");
            blank.setInvoiceNumber("   ");
            assertEquals("Invoice number is required",
                    assertThrows(ApiException.class, () -> purchasing.createSupplierInvoice(blank)).getMessage());
        } finally {
            SecurityContextHolder.clearContext();
        }
    }
}
