package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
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
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.ContextConfiguration;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;

/**
 * Phase 2B-3b: the EDIT is the loser. The edit renames a bill to "EDIT-C" and is PARKED right before its
 * {@code UPDATE supplier_invoices} (PauseOnInvoiceUpdateConfig) - everything it read (including the "is the number
 * free?" check, which found it free) has been read, and its view of the table is fixed. While it is parked another
 * request creates and COMMITS a bill numbered "EDIT-C". When the edit is released its UPDATE meets the unique index,
 * the failure happens at the commit-time flush (after the service method returned), the transaction rolls back and the
 * controller turns exactly that refusal into the controlled duplicate answer.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Import(PauseOnInvoiceUpdateConfig.class)
@TestPropertySource(locations = "classpath:application-test.properties")
@ContextConfiguration(initializers = DisposableTestEndpoint.Guard.class)
class SupplierInvoiceNumberEditRaceIntegrationTest {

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

    @Autowired private ApplicationContext ctx;
    @Autowired private MockMvc mockMvc;
    @Autowired private ObjectMapper json;
    @Autowired private GoodsReceiptRepository goodsReceiptRepository;
    @Autowired private JdbcTemplate jdbc;

    private Phase1Fixtures fx;
    private GoodsReceiptFixtures docs;
    private SupplierBillFixtures bills;
    private Store store;
    private Product flour;
    private Supplier supplier;
    private User member;
    private final java.util.List<Phase1Ops.Op> started = new java.util.ArrayList<>();

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        docs = new GoodsReceiptFixtures(ctx, fx);
        bills = new SupplierBillFixtures(ctx);
        store = fx.store("NumEdit");
        flour = fx.product("Flour", "2");
        fx.stock(flour, store, "10");
        member = fx.member("numberEditor", store);
        supplier = fx.supplier();
    }

    @AfterEach
    void tearDown() {
        PauseOnInvoiceUpdateConfig.reset(); // releases a parked edit ...
        for (Phase1Ops.Op op : started) {
            try {
                op.outcome(); // ... and it is waited for before anything is deleted
            } catch (Exception ignored) {
                // it did not finish in time; the clean-up below still runs
            }
        }
        SecurityContextHolder.clearContext();
        bills.cleanUp();
        docs.cleanUp();
        fx.cleanUp();
    }

    private GoodsReceipt receipt() {
        PurchaseOrder po = docs.order(store, "APPROVED", flour, "10", "0");
        GoodsReceipt gr = new GoodsReceipt();
        gr.setPurchaseOrder(po);
        gr.setSupplier(supplier);
        gr.setStore(store);
        gr.setStatus("POSTED");
        gr.setTotalAmount(BigDecimal.ZERO);
        gr.setReceivedAt(Instant.now());
        gr.setLines(new ArrayList<>());
        return goodsReceiptRepository.saveAndFlush(gr);
    }

    private PurchasingWorkflowDtos.SupplierInvoiceRequest linked(GoodsReceipt gr, String number, String notes) {
        PurchasingWorkflowDtos.SupplierInvoiceRequest r =
                bills.bill(supplier.getId(), null, gr.getId(), null, number, flour, "1", "5", null);
        r.setNotes(notes);
        return r;
    }

    private MvcResult create(PurchasingWorkflowDtos.SupplierInvoiceRequest request) throws Exception {
        return mockMvc.perform(post("/api/supplier-invoices").contentType(MediaType.APPLICATION_JSON)
                .content(json.writeValueAsString(request)).with(Phase1Fixtures.as(member, BILLING))).andReturn();
    }

    @Test
    void theEditThatLosesTheRace_isRolledBack_andAnswersWithTheControlledDuplicateMessage() throws Exception {
        GoodsReceipt receipt = receipt();
        MvcResult other = create(linked(receipt(), "EDIT-A", "other"));
        MvcResult editable = create(linked(receipt, "EDIT-B", "before"));
        assertEquals(200, other.getResponse().getStatus(), other.getResponse().getContentAsString());
        assertEquals(200, editable.getResponse().getStatus(), editable.getResponse().getContentAsString());
        long editableId = ((Number) JsonPath.read(editable.getResponse().getContentAsString(), "$.id")).longValue();
        PurchasingWorkflowDtos.SupplierInvoiceRequest rename = linked(receipt, "EDIT-C", "after");
        Phase1Ops.Op editing = Phase1Ops.prepare(member, BILLING, () -> mockMvc.perform(put("/api/supplier-invoices/" + editableId)
                .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsString(rename))
                .with(Phase1Fixtures.as(member, BILLING))).andReturn());

        CountDownLatch reached = PauseOnInvoiceUpdateConfig.pause(editing.thread);
        editing.start();
        started.add(editing);
        assertTrue(reached.await(20, TimeUnit.SECONDS), "the edit never reached its UPDATE");
        assertFalse(editing.isDone());
        // while the edit is parked, with "EDIT-C" still free as far as it knows, another request takes the number
        MvcResult taker = create(linked(receipt(), "EDIT-C", "taker"));
        assertEquals(200, taker.getResponse().getStatus(), taker.getResponse().getContentAsString());
        PauseOnInvoiceUpdateConfig.release();
        MvcResult loser = (MvcResult) editing.outcome();

        assertEquals(400, loser.getResponse().getStatus(), loser.getResponse().getContentAsString());
        assertEquals(PurchasingWorkflowService.INVOICE_NUMBER_TAKEN, JsonPath.read(loser.getResponse().getContentAsString(), "$.message"));
        String body = loser.getResponse().getContentAsString().toLowerCase();
        for (String internal : new String[] {"duplicate entry", "supplier_invoices", "uk_supplier", "sql", "constraint"}) {
            assertFalse(body.contains(internal), "the answer must not expose '" + internal + "': " + body);
        }
        // the edit changed nothing: not the number, not the notes, not the lines
        assertEquals("EDIT-B", jdbc.queryForObject("select invoice_number from supplier_invoices where id = ?", String.class, editableId));
        assertEquals("before", jdbc.queryForObject("select notes from supplier_invoices where id = ?", String.class, editableId));
        assertEquals(1, jdbc.queryForObject("select count(*) from supplier_invoice_lines where supplier_invoice_id = ?", Integer.class, editableId));
        assertEquals(1, jdbc.queryForObject("select count(*) from supplier_invoices where supplier_id = ? and invoice_number = 'EDIT-C'",
                Integer.class, supplier.getId()), "the taker holds the number, once");
        assertEquals(0, jdbc.queryForObject("select count(*) from purchase_activities where document_type = 'BILL' and document_id = ? "
                + "and action = 'UPDATE'", Integer.class, editableId), "the loser's 'updated' log row was rolled back too");
    }
}
