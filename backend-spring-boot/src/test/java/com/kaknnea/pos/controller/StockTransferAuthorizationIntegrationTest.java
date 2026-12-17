package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.StoreRepository;
import java.math.BigDecimal;
import java.util.List;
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
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.annotation.Transactional;

/**
 * Phase 1: a stock transfer has two sides. The SOURCE store (where the stock leaves) must be authorized for create,
 * complete and cancel; the DESTINATION only has to exist, so a warehouse can send to a branch it has no membership in.
 * Lists show a transfer to anyone authorized for either side. Nothing moves for an unauthorized caller.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class StockTransferAuthorizationIntegrationTest {

    private static final String[] TRANSFERS = {"ROLE_CASHIER", "PERM_INV_TRANSFERS_VIEW", "PERM_INV_TRANSFERS_CREATE", "PERM_INV_TRANSFERS_COMPLETE", "PERM_INV_TRANSFERS_CANCEL"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private StoreRepository storeRepository;
    @Autowired private DeviceRepository deviceRepository;
    @Autowired private RegisterRepository registerRepository;

    private Phase1Fixtures fx;
    private Store warehouse;
    private Store branch;
    private Store other;
    private Product cola;
    private User warehouseMember;
    private User branchMember;
    private User nobody;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        warehouse = fx.store("Warehouse");
        branch = fx.store("Branch");
        other = fx.store("Other");
        cola = fx.product("Cola", "1");
        fx.stock(cola, warehouse, "10");
        fx.stock(cola, branch, "4");
        warehouseMember = fx.member("warehouse", warehouse);
        branchMember = fx.member("branch", branch);
        nobody = fx.user("nobody");
    }

    private static MockHttpServletRequestBuilder json(MockHttpServletRequestBuilder b, String body) {
        return b.contentType(MediaType.APPLICATION_JSON).content(body);
    }

    private MvcResult call(MockHttpServletRequestBuilder b, User who, String terminal) throws Exception {
        if (terminal != null) {
            b = b.header(StoreTerminals.HEADER, terminal);
        }
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, TRANSFERS))).andReturn();
    }

    private int status(MockHttpServletRequestBuilder b, User who) throws Exception {
        return call(b, who, null).getResponse().getStatus();
    }

    private String createBody(Long from, Long to, int qty) {
        return "{%s%s\"lines\":[{\"productId\":%d,\"quantity\":%d}]}".formatted(
                from == null ? "" : "\"fromStoreId\":%d,".formatted(from),
                to == null ? "" : "\"toStoreId\":%d,".formatted(to), cola.getId(), qty);
    }

    private long createTransfer(Store from, Store to, int qty, User by) throws Exception {
        MvcResult r = call(json(post("/api/inventory/transfers"), createBody(from.getId(), to.getId(), qty)), by, null);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.id")).longValue();
    }

    private String transferStatus(long id) {
        return ctx.getBean(org.springframework.jdbc.core.JdbcTemplate.class)
                .queryForObject("select status from stock_transfers where id = ?", String.class, id);
    }

    private int transfers() {
        return fx.count("select count(*) from stock_transfers where from_store_id in (?, ?, ?) or to_store_id in (?, ?, ?)",
                warehouse.getId(), branch.getId(), other.getId(), warehouse.getId(), branch.getId(), other.getId());
    }

    private void assertStockUntouched() {
        assertEquals(0, new BigDecimal("10").compareTo(fx.qty(cola, warehouse)));
        assertEquals(0, new BigDecimal("4").compareTo(fx.qty(cola, branch)));
        assertEquals(0, fx.movements(warehouse));
        assertEquals(0, fx.movements(branch));
    }

    // ── warehouse -> branch: source membership is enough ────────────────

    @Test
    void aSourceMemberSendsToABranchTheyAreNotAMemberOf() throws Exception {
        long id = createTransfer(warehouse, branch, 3, warehouseMember);
        assertEquals("DRAFT", transferStatus(id));
        assertEquals(200, status(post("/api/inventory/transfers/{id}/complete", id), warehouseMember));

        assertEquals(0, new BigDecimal("7").compareTo(fx.qty(cola, warehouse)));
        assertEquals(0, new BigDecimal("7").compareTo(fx.qty(cola, branch)));
        assertEquals(1, fx.movements(warehouse, "TRANSFER_OUT"));
        assertEquals(1, fx.movements(branch, "TRANSFER_IN"));
        assertEquals("COMPLETED", transferStatus(id));
    }

    @Test
    void aTransferCreatesTheDestinationStockRowWhenThereIsNone() throws Exception {
        long id = createTransfer(warehouse, other, 2, warehouseMember);
        assertNull(fx.qty(cola, other));
        assertEquals(200, status(post("/api/inventory/transfers/{id}/complete", id), warehouseMember));
        assertEquals(0, new BigDecimal("2").compareTo(fx.qty(cola, other)));
    }

    // ── the destination side alone is not enough ────────────────────────

    @Test
    void aDestinationOnlyMemberCannotCreateCompleteOrCancel() throws Exception {
        long existing = createTransfer(warehouse, branch, 3, warehouseMember);
        int before = transfers();

        assertEquals(403, status(json(post("/api/inventory/transfers"), createBody(warehouse.getId(), branch.getId(), 1)), branchMember));
        assertEquals(403, status(post("/api/inventory/transfers/{id}/complete", existing), branchMember));
        assertEquals(403, status(post("/api/inventory/transfers/{id}/cancel", existing), branchMember));

        assertEquals(before, transfers());
        assertEquals("DRAFT", transferStatus(existing));
        assertStockUntouched();
    }

    @Test
    void aNonMemberIsRefusedAndNothingChanges() throws Exception {
        long existing = createTransfer(warehouse, branch, 3, warehouseMember);
        int before = transfers();

        assertEquals(403, status(json(post("/api/inventory/transfers"), createBody(warehouse.getId(), branch.getId(), 1)), nobody));
        assertEquals(403, status(post("/api/inventory/transfers/{id}/complete", existing), nobody));
        assertEquals(403, status(post("/api/inventory/transfers/{id}/cancel", existing), nobody));
        // a member of an unrelated store may not send from a store that is not theirs either
        User elsewhere = fx.member("elsewhere", other);
        assertEquals(403, status(json(post("/api/inventory/transfers"), createBody(warehouse.getId(), branch.getId(), 1)), elsewhere));

        assertEquals(before, transfers());
        assertEquals("DRAFT", transferStatus(existing));
        assertStockUntouched();
    }

    // ── validation that already existed keeps its answers ───────────────

    @Test
    void missingStoresAreA400_sameStoreIsA400_andAnUnknownDestinationIsA400() throws Exception {
        assertEquals(400, status(json(post("/api/inventory/transfers"), createBody(null, branch.getId(), 1)), nobody));
        assertEquals(400, status(json(post("/api/inventory/transfers"), createBody(warehouse.getId(), null, 1)), warehouseMember));
        MvcResult same = call(json(post("/api/inventory/transfers"), createBody(warehouse.getId(), warehouse.getId(), 1)), warehouseMember, null);
        assertEquals(400, same.getResponse().getStatus());
        assertEquals("Source and destination store must be different", JsonPath.read(same.getResponse().getContentAsString(), "$.message"));
        MvcResult unknown = call(json(post("/api/inventory/transfers"), createBody(warehouse.getId(), 999_999_999L, 1)), warehouseMember, null);
        assertEquals(400, unknown.getResponse().getStatus());
        assertEquals("To store not found", JsonPath.read(unknown.getResponse().getContentAsString(), "$.message"));
        assertEquals(0, transfers());
    }

    @Test
    void anUnknownTransferIsStillA400() throws Exception {
        for (String action : new String[] {"complete", "cancel"}) {
            MvcResult r = call(post("/api/inventory/transfers/{id}/" + action, 999_999_999L), warehouseMember, null);
            assertEquals(400, r.getResponse().getStatus(), action);
            assertEquals("Transfer not found", JsonPath.read(r.getResponse().getContentAsString(), "$.message"));
        }
    }

    // ── list scoping ────────────────────────────────────────────────────

    @Test
    void listShowsTransfersTouchingAPermittedStore_asSenderOrReceiver() throws Exception {
        long toBranch = createTransfer(warehouse, branch, 1, warehouseMember);
        User otherMember = fx.member("otherMember", other);
        fx.stock(cola, other, "5");
        long unrelated = createTransfer(other, warehouse, 1, otherMember);

        List<Integer> sender = JsonPath.read(call(get("/api/inventory/transfers"), warehouseMember, null).getResponse().getContentAsString(), "$[*].id");
        assertTrue(sender.stream().anyMatch(i -> i.longValue() == toBranch));
        assertTrue(sender.stream().anyMatch(i -> i.longValue() == unrelated), "the warehouse is the destination of the unrelated one");

        List<Integer> receiver = JsonPath.read(call(get("/api/inventory/transfers"), branchMember, null).getResponse().getContentAsString(), "$[*].id");
        assertTrue(receiver.stream().anyMatch(i -> i.longValue() == toBranch), "the receiving side sees it");
        assertTrue(receiver.stream().noneMatch(i -> i.longValue() == unrelated), "a transfer between other stores is not listed");

        MvcResult none = call(get("/api/inventory/transfers"), nobody, null);
        assertEquals(200, none.getResponse().getStatus());
        assertEquals("[]", none.getResponse().getContentAsString());
    }

    // ── bound POS device ────────────────────────────────────────────────

    @Test
    void aBoundDeviceSendsOnlyFromItsOwnStore_evenForAMemberOfBoth() throws Exception {
        StoreTerminals terminals = new StoreTerminals(deviceRepository, registerRepository, storeRepository);
        String warehouseTerminal = terminals.forStore(warehouse.getId());
        User both = fx.member("both", warehouse, branch);

        MvcResult ok = call(json(post("/api/inventory/transfers"), createBody(warehouse.getId(), branch.getId(), 1)), both, warehouseTerminal);
        assertEquals(200, ok.getResponse().getStatus());
        long id = ((Number) JsonPath.read(ok.getResponse().getContentAsString(), "$.id")).longValue();
        // the same user, on the same device, may not send FROM the branch even though they are a member of it
        assertEquals(403, call(json(post("/api/inventory/transfers"), createBody(branch.getId(), warehouse.getId(), 1)), both, warehouseTerminal)
                .getResponse().getStatus());
        // ... and a device bound to the DESTINATION may not complete the warehouse's transfer
        String branchTerminal = terminals.forStore(branch.getId());
        assertEquals(403, call(post("/api/inventory/transfers/{id}/complete", id), both, branchTerminal).getResponse().getStatus());
        assertEquals("DRAFT", transferStatus(id));
        assertEquals(200, call(post("/api/inventory/transfers/{id}/complete", id), both, warehouseTerminal).getResponse().getStatus());
    }

    // ── existing business rules ─────────────────────────────────────────

    @Test
    void statusAndStockRulesKeepTheirMessages() throws Exception {
        long id = createTransfer(warehouse, branch, 3, warehouseMember);
        assertEquals(200, status(post("/api/inventory/transfers/{id}/complete", id), warehouseMember));
        assertEquals("Transfer already completed", JsonPath.read(call(post("/api/inventory/transfers/{id}/complete", id), warehouseMember, null)
                .getResponse().getContentAsString(), "$.message"));
        assertEquals("Only draft transfers can be cancelled", JsonPath.read(call(post("/api/inventory/transfers/{id}/cancel", id), warehouseMember, null)
                .getResponse().getContentAsString(), "$.message"));
        assertEquals(0, new BigDecimal("7").compareTo(fx.qty(cola, warehouse)), "the refused second complete moved nothing");

        // a transfer for more than the source holds is refused with today's message and moves nothing
        long tooMuch = createTransfer(warehouse, branch, 50, warehouseMember);
        MvcResult failed = call(post("/api/inventory/transfers/{id}/complete", tooMuch), warehouseMember, null);
        assertEquals(400, failed.getResponse().getStatus());
        assertEquals("Insufficient stock for transfer", JsonPath.read(failed.getResponse().getContentAsString(), "$.message"));
        assertEquals(0, new BigDecimal("7").compareTo(fx.qty(cola, warehouse)));
    }
}
