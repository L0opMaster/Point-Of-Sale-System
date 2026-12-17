package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.GoodsReceipt;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.PurchaseOrder;
import com.kaknnea.pos.domain.PurchaseOrderLine;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.Supplier;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.PurchasingWorkflowDtos;
import com.kaknnea.pos.repository.GoodsReceiptRepository;
import com.kaknnea.pos.service.PurchasingWorkflowService;
import java.math.BigDecimal;
import java.time.Instant;
import java.util.ArrayList;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.context.annotation.Import;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.ContextConfiguration;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;

/**
 * Phase 2B-3b, committed mode, real threads, the real unique index of V158.
 *
 * <p><b>The race.</b> Two requests create a bill with the same supplier and the same normalized number but different
 * payloads (4 units at 5 / 3 units at 6), against a purchase order that has room for both (7 of 10). The first is
 * PARKED (PauseOnStockLockConfig) while it holds the order, its lines and the product, before it has inserted
 * anything. The second is started and is then waited for until the DATABASE reports it as a lock wait
 * ({@code performance_schema.data_locks}: a WAITING lock on the purchase-order row) - an observed blocked
 * transaction, not a sleep. Its first reads were made
 * before it blocked, so under REPEATABLE READ its view of the table is older than the first request's commit: when the
 * first one is released and commits, the second one's application-level duplicate check STILL passes, and only the
 * unique index stops it. Test {@link #theLoserOfTheRace_isStoppedByTheIndex_notByTheApplicationCheck} proves that by
 * looking at the raw exception.
 *
 * <p>Needs the disposable database, and the test user must be allowed to read {@code performance_schema} (on the
 * throw-away container: {@code GRANT SELECT ON performance_schema.* TO 'kaknnea'@'%'}). Without it the race tests FAIL
 * with a clear message rather than fall back to a sleep.
 *
 * <p>Why the edit-wins test edits a bill of ANOTHER product: an edit re-inserts the bill's lines, and a line's foreign
 * key takes a shared lock on its product row - which a parked creating request holds exclusively - so an edit of a bill
 * of the same product would (correctly) wait for it.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Import(PauseOnStockLockConfig.class)
@TestPropertySource(locations = "classpath:application-test.properties")
@ContextConfiguration(initializers = DisposableTestEndpoint.Guard.class)
class SupplierInvoiceNumberConstraintIntegrationTest {

    /**
     * First thing that runs, before Spring creates the test instance (which is when the context, Flyway and the datasource are
     * created): TEST_DB_HOST / TEST_DB_PORT / TEST_DB_USER / TEST_DB_PASSWORD must be set explicitly to a disposable server
     * (loopback, never 3306 or 3310). The same rules are checked again on the URL Spring resolved, by the context initializer.
     */
    @BeforeAll
    static void onlyAnExplicitlyConfiguredDisposableServer() {
        DisposableTestEndpoint.verifyEnvironment();
    }

    private static final String[] BILLING = {"ROLE_ACCOUNTANT", "PERM_PURCHASE_MANAGE"};
    private static final String TAKEN = PurchasingWorkflowService.INVOICE_NUMBER_TAKEN;

    @Autowired private ApplicationContext ctx;
    @Autowired private MockMvc mockMvc;
    @Autowired private ObjectMapper json;
    @Autowired private PurchasingWorkflowService purchasing;
    @Autowired private GoodsReceiptRepository goodsReceiptRepository;
    @Autowired private JdbcTemplate jdbc;

    private Phase1Fixtures fx;
    private GoodsReceiptFixtures docs;
    private SupplierBillFixtures bills;
    private Store store;
    private Product flour;
    private Product sugar;
    private User member;
    /** Every thread a test started: the clean-up must wait for them, whatever way the test ended. */
    private final java.util.List<Phase1Ops.Op> started = new java.util.ArrayList<>();

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        docs = new GoodsReceiptFixtures(ctx, fx);
        bills = new SupplierBillFixtures(ctx);
        store = fx.store("NumConc");
        flour = fx.product("Flour", "2");
        fx.stock(flour, store, "10");
        sugar = fx.product("Sugar", "2"); // for the bill the edit test edits: it must not share the creator's locked product
        member = fx.member("numberRacer", store);
    }

    @AfterEach
    void tearDown() {
        PauseOnStockLockConfig.reset(); // releases a parked request, so every started thread can finish ...
        for (Phase1Ops.Op op : started) {
            try {
                op.outcome(); // ... and is waited for BEFORE anything is deleted (a request still committing would leave rows behind)
            } catch (Exception ignored) {
                // it did not finish in time; the clean-up below still runs
            }
        }
        SecurityContextHolder.clearContext();
        bills.cleanUp();
        docs.cleanUp();
        fx.cleanUp();
    }

    // ── helpers ─────────────────────────────────────────────────────────

    private PurchasingWorkflowDtos.SupplierInvoiceRequest firstBill(PurchaseOrder po, String number) {
        PurchasingWorkflowDtos.SupplierInvoiceRequest r =
                bills.bill(po.getSupplier().getId(), po.getId(), null, null, number, flour, "4", "5", null);
        r.setNotes("first");
        return r;
    }

    private PurchasingWorkflowDtos.SupplierInvoiceRequest secondBill(PurchaseOrder po, String number) {
        PurchasingWorkflowDtos.SupplierInvoiceRequest r =
                bills.bill(po.getSupplier().getId(), po.getId(), null, null, number, flour, "3", "6", null);
        r.setNotes("second");
        return r;
    }

    private Phase1Ops.Op viaService(PurchasingWorkflowDtos.SupplierInvoiceRequest request) {
        return Phase1Ops.prepare(member, BILLING, () -> purchasing.createSupplierInvoice(request));
    }

    private Phase1Ops.Op viaController(PurchasingWorkflowDtos.SupplierInvoiceRequest request) {
        return Phase1Ops.prepare(member, BILLING, () -> mockMvc.perform(post("/api/supplier-invoices")
                .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsString(request))
                .with(Phase1Fixtures.as(member, BILLING))).andReturn());
    }

    /**
     * Waits until the DATABASE reports a transaction waiting for a lock on the purchase-order row - read from
     * {@code performance_schema.data_locks} (a lock whose status is WAITING). Not a sleep: the loop only polls, and what
     * it waits for is the server's own report of the second request blocked on the first one's order lock. (The usual
     * {@code information_schema.innodb_trx} does not list a transaction that has not yet been granted any lock, so it
     * cannot be used for this.)
     */
    private void awaitDatabaseLockWaitOnThePurchaseOrder() throws Exception {
        long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(20);
        while (System.nanoTime() < deadline) {
            Integer waiting = jdbc.queryForObject("select count(*) from performance_schema.data_locks "
                    + "where lock_status = 'WAITING' and object_name = 'purchase_orders'", Integer.class);
            if (waiting != null && waiting > 0) {
                return;
            }
            Thread.sleep(25); // the poll interval only
        }
        throw new AssertionError("the second request never appeared as a WAITING lock on purchase_orders in performance_schema.data_locks");
    }

    /** First parked holding the locks; second started and seen blocked by the database; then first released. */
    private void raceFirstParkedSecondBlocked(Phase1Ops.Op first, Phase1Ops.Op second) throws Exception {
        CountDownLatch reached = PauseOnStockLockConfig.pause(first.thread);
        first.start();
        started.add(first); // only a started thread can be waited for
        assertTrue(reached.await(20, TimeUnit.SECONDS), "the first request never reached its stock lock");
        second.start();
        started.add(second);
        awaitDatabaseLockWaitOnThePurchaseOrder();
        assertFalse(second.isDone(), "the second request finished although the database shows it blocked");
        PauseOnStockLockConfig.release();
        first.outcome();
        second.outcome();
    }

    private static long id(MvcResult r) throws Exception {
        return ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.id")).longValue();
    }

    /** Committed state once the race is over: only the first bill's effects exist. */
    private void assertOnlyTheFirstBillRemains(PurchaseOrder po, String normalizedNumber) {
        Long supplierId = po.getSupplier().getId();
        assertEquals(1, bills.bills(supplierId), "exactly one bill for the supplier");
        assertEquals(1, jdbc.queryForObject("select count(*) from supplier_invoices where supplier_id = ? and invoice_number = ?",
                Integer.class, supplierId, normalizedNumber), "exactly one bill with the normalized number");
        assertEquals(1, bills.billLines(supplierId));
        Long billId = jdbc.queryForObject("select id from supplier_invoices where supplier_id = ?", Long.class, supplierId);
        assertEquals("first", jdbc.queryForObject("select notes from supplier_invoices where id = ?", String.class, billId));
        assertEquals(0, new BigDecimal("14").compareTo(fx.qty(flour, store)), "10 + the first bill's 4, nothing of the second's 3");
        assertEquals(1, fx.count("select count(*) from stock_items where product_id = ? and store_id = ?", flour.getId(), store.getId()));
        assertEquals(1, fx.movements(store, "GRN"), "one receipt movement");
        assertEquals("2.86", fx.productCost(flour), "(2 x 10 + 5 x 4) / 14 - only the first bill's cost");
        assertEquals(0, new BigDecimal("4").compareTo(docs.received(po.getLines().get(0))), "PO received quantity: the first bill's 4");
        assertEquals("PARTIALLY_RECEIVED", docs.status(po));
        assertEquals(1, fx.count("select count(*) from purchase_activities where document_type = 'BILL' and document_id = ?", billId),
                "one BILL activity row, the winner's");
        assertEquals(1, fx.count("select count(*) from purchase_activities where document_type = 'PO' and document_id = ? and action = 'BILL'",
                po.getId()), "one 'bill linked' activity row on the order");
    }

    // ── the race ────────────────────────────────────────────────────────

    @Test
    void theLoserOfTheRace_isStoppedByTheIndex_notByTheApplicationCheck() throws Exception {
        PurchaseOrder po = docs.order(store, "APPROVED", flour, "10", "0");
        Phase1Ops.Op first = viaService(firstBill(po, "CONC-DUP"));
        Phase1Ops.Op second = viaService(secondBill(po, "  conc-dup "));

        raceFirstParkedSecondBlocked(first, second);

        assertFalse(first.failed(), String.valueOf(first.message()));
        assertTrue(second.failed());
        // an ApiException would mean the APPLICATION check caught it; this is the raw refusal of the unique index
        assertInstanceOf(DataIntegrityViolationException.class, second.outcome(),
                "the second request passed the application check (it saw an older view) and was stopped by the index: " + second.outcome());
        assertTrue(PurchasingWorkflowService.isInvoiceNumberConflict((Throwable) second.outcome()));
        assertOnlyTheFirstBillRemains(po, "CONC-DUP");
    }

    @Test
    void throughTheController_theLoserGetsTheControlledDuplicateAnswer_withNoDatabaseDetails() throws Exception {
        PurchaseOrder po = docs.order(store, "APPROVED", flour, "10", "0");
        Phase1Ops.Op first = viaController(firstBill(po, "CONC-DUP2"));
        Phase1Ops.Op second = viaController(secondBill(po, "CONC-DUP2"));

        raceFirstParkedSecondBlocked(first, second);

        MvcResult winner = (MvcResult) first.outcome();
        MvcResult loser = (MvcResult) second.outcome();
        assertEquals(200, winner.getResponse().getStatus(), winner.getResponse().getContentAsString());
        assertEquals(400, loser.getResponse().getStatus(), loser.getResponse().getContentAsString());
        assertEquals(TAKEN, JsonPath.read(loser.getResponse().getContentAsString(), "$.message"));
        String body = loser.getResponse().getContentAsString().toLowerCase();
        for (String internal : new String[] {"duplicate entry", "supplier_invoices", "uk_supplier", "sql", "constraint", "exception"}) {
            assertFalse(body.contains(internal), "the answer must not expose '" + internal + "': " + body);
        }
        assertOnlyTheFirstBillRemains(po, "CONC-DUP2");
    }

    @Test
    void anEditThatCommitsFirst_makesTheCreatingRequestLose_withTheControlledAnswer_andNoStockEffects() throws Exception {
        PurchaseOrder po = docs.order(store, "APPROVED", flour, "10", "0");
        Supplier supplier = po.getSupplier();
        // an editable bill (it has a goods receipt, so it receives nothing and may be edited) of the same supplier
        GoodsReceipt receipt = new GoodsReceipt();
        receipt.setPurchaseOrder(po);
        receipt.setSupplier(supplier);
        receipt.setStore(store);
        receipt.setStatus("POSTED");
        receipt.setTotalAmount(BigDecimal.ZERO);
        receipt.setReceivedAt(Instant.now());
        receipt.setLines(new ArrayList<>());
        receipt = goodsReceiptRepository.saveAndFlush(receipt);
        PurchasingWorkflowDtos.SupplierInvoiceRequest editable =
                bills.bill(supplier.getId(), null, receipt.getId(), null, "EDIT-ME", sugar, "1", "5", null);
        MvcResult created = mockMvc.perform(post("/api/supplier-invoices").contentType(MediaType.APPLICATION_JSON)
                .content(json.writeValueAsString(editable)).with(Phase1Fixtures.as(member, BILLING))).andReturn();
        assertEquals(200, created.getResponse().getStatus(), created.getResponse().getContentAsString());
        long editableId = id(created);

        // the creating request is parked holding the order's locks, before its insert; the edit then runs to completion
        Phase1Ops.Op creating = viaController(firstBill(po, "RACE-N"));
        PurchasingWorkflowDtos.SupplierInvoiceRequest renamed =
                bills.bill(supplier.getId(), null, receipt.getId(), null, "RACE-N", sugar, "1", "5", null);
        Phase1Ops.Op editing = Phase1Ops.prepare(member, BILLING, () -> mockMvc.perform(put("/api/supplier-invoices/" + editableId)
                .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsString(renamed))
                .with(Phase1Fixtures.as(member, BILLING))).andReturn());
        CountDownLatch reached = PauseOnStockLockConfig.pause(creating.thread);
        creating.start();
        started.add(creating);
        assertTrue(reached.await(20, TimeUnit.SECONDS));
        editing.start();
        started.add(editing);
        MvcResult edited = (MvcResult) editing.outcome(); // the edit takes no locks the parked request holds: it finishes
        assertEquals(200, edited.getResponse().getStatus(), edited.getResponse().getContentAsString());
        PauseOnStockLockConfig.release();
        MvcResult loser = (MvcResult) creating.outcome();

        assertEquals(400, loser.getResponse().getStatus(), loser.getResponse().getContentAsString());
        assertEquals(TAKEN, JsonPath.read(loser.getResponse().getContentAsString(), "$.message"));
        assertEquals("RACE-N", jdbc.queryForObject("select invoice_number from supplier_invoices where id = ?", String.class, editableId));
        assertEquals(1, bills.bills(supplier.getId()), "only the edited bill; the creating request left no row");
        assertEquals(1, bills.billLines(supplier.getId()));
        assertEquals(0, new BigDecimal("10").compareTo(fx.qty(flour, store)), "nothing was received");
        assertEquals(0, fx.movements(store));
        assertEquals("2.00", fx.productCost(flour));
        assertEquals(0, BigDecimal.ZERO.compareTo(docs.received(po.getLines().get(0))));
        assertEquals("APPROVED", docs.status(po));
        assertEquals(0, fx.count("select count(*) from purchase_activities where document_type = 'PO' and document_id = ? and action = 'BILL'",
                po.getId()), "no 'bill linked' row from the loser");
    }

    // ── what the index itself enforces (committed, no race) ─────────────

    @Test
    void aVoidedBillKeepsItsNumber_inTheDatabaseToo_andOtherSuppliersAreUnaffected() throws Exception {
        PurchaseOrder po = docs.order(store, "APPROVED", flour, "10", "0");
        Supplier supplier = po.getSupplier();
        Supplier other = fx.supplier();
        MvcResult created = mockMvc.perform(post("/api/supplier-invoices").contentType(MediaType.APPLICATION_JSON)
                .content(json.writeValueAsString(bills.bill(supplier.getId(), null, null, store.getId(), "RESERVED", flour, "1", "5", null)))
                .with(Phase1Fixtures.as(member, BILLING))).andReturn();
        assertEquals(200, created.getResponse().getStatus(), created.getResponse().getContentAsString());
        long billId = id(created);
        assertEquals(200, mockMvc.perform(post("/api/supplier-invoices/" + billId + "/void")
                .with(Phase1Fixtures.as(member, BILLING))).andReturn().getResponse().getStatus());
        assertEquals("VOID", jdbc.queryForObject("select status from supplier_invoices where id = ?", String.class, billId));

        // the application answer ...
        MvcResult again = mockMvc.perform(post("/api/supplier-invoices").contentType(MediaType.APPLICATION_JSON)
                .content(json.writeValueAsString(bills.bill(supplier.getId(), null, null, store.getId(), "reserved", flour, "1", "5", null)))
                .with(Phase1Fixtures.as(member, BILLING))).andReturn();
        assertEquals(400, again.getResponse().getStatus());
        assertEquals(TAKEN, JsonPath.read(again.getResponse().getContentAsString(), "$.message"));
        // ... and the database's, independent of the status
        assertThrows(DuplicateKeyException.class, () -> rawInvoice(supplier.getId(), "RESERVED", "VOID"));
        assertThrows(DuplicateKeyException.class, () -> rawInvoice(supplier.getId(), "RESERVED", "OPEN"));
        assertThrows(DuplicateKeyException.class, () -> rawInvoice(supplier.getId(), "reserved", "OPEN"), "case-insensitive");
        // another supplier may use it
        bills.bill(other.getId(), null, null, store.getId(), "RESERVED"); // registers the supplier for clean-up
        rawInvoice(other.getId(), "RESERVED", "OPEN");
        assertEquals(2, fx.count("select count(*) from supplier_invoices where invoice_number = 'RESERVED'"));
    }

    @Test
    void aDeletedBillReleasesItsNumber() throws Exception {
        PurchaseOrder po = docs.order(store, "APPROVED", flour, "10", "0");
        Supplier supplier = po.getSupplier();
        PurchasingWorkflowDtos.SupplierInvoiceRequest request = bills.bill(supplier.getId(), null, null, store.getId(), "RELEASED", flour, "1", "5", null);
        MvcResult created = mockMvc.perform(post("/api/supplier-invoices").contentType(MediaType.APPLICATION_JSON)
                .content(json.writeValueAsString(request)).with(Phase1Fixtures.as(member, BILLING))).andReturn();
        assertEquals(200, created.getResponse().getStatus(), created.getResponse().getContentAsString());
        assertEquals(204, mockMvc.perform(delete("/api/supplier-invoices/" + id(created)).with(Phase1Fixtures.as(member, BILLING)))
                .andReturn().getResponse().getStatus());

        MvcResult again = mockMvc.perform(post("/api/supplier-invoices").contentType(MediaType.APPLICATION_JSON)
                .content(json.writeValueAsString(request)).with(Phase1Fixtures.as(member, BILLING))).andReturn();

        assertEquals(200, again.getResponse().getStatus(), again.getResponse().getContentAsString());
    }

    /** A bare invoice row, to probe the index without the application in the way. */
    private void rawInvoice(Long supplierId, String number, String status) {
        jdbc.update("insert into supplier_invoices (supplier_id, status, invoice_number, invoice_date, subtotal, tax_amount, "
                + "total_amount, paid_amount, outstanding_amount, created_at) values (?, ?, ?, current_date, 1, 0, 1, 0, 1, current_timestamp)",
                supplierId, status, number);
    }
}
