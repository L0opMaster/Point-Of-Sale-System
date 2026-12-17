package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.inOrder;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.DeliveryNote;
import com.kaknnea.pos.domain.DeliveryNoteLine;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.SaleLine;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.StockMovement;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.dto.DeliveryNoteDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.DeliveryNoteRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StockMovementRepository;
import com.kaknnea.pos.repository.StoreRepository;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.mockito.InOrder;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.mockito.junit.jupiter.MockitoSettings;
import org.mockito.quality.Strictness;
import org.springframework.test.util.ReflectionTestUtils;

/**
 * Database-free: the DELIVERED transition of a delivery note (Phase 2B-3b.64B) against mocked repositories.
 *
 * <p>What this proves: the lock sequence (sale row, then note row), that a repeated DELIVERED moves nothing, that a sale
 * which is no longer eligible refuses delivery, that the store is resolved strictly (never "the first store"), and that
 * a refused delivery writes nothing. What it CANNOT prove: that two real transactions serialise on the row locks, or
 * that the database rolls back. Those need a disposable database and were not run.
 *
 * <p>Not covered, on purpose (Phase 64C): the delivery still deducts raw sale units without unit conversion.
 */
@ExtendWith(MockitoExtension.class)
@MockitoSettings(strictness = Strictness.LENIENT)
class DeliveryNoteServiceGuardTest {

    @Mock private DeliveryNoteRepository deliveryNoteRepository;
    @Mock private SaleRepository saleRepository;
    @Mock private StockItemRepository stockItemRepository;
    @Mock private StockMovementRepository stockMovementRepository;
    @Mock private StoreRepository storeRepository;

    private DeliveryNoteService service;

    @BeforeEach
    void setUp() {
        service = new DeliveryNoteService(deliveryNoteRepository, saleRepository, stockItemRepository,
                stockMovementRepository, storeRepository);
        lenient().when(stockItemRepository.save(any(StockItem.class))).thenAnswer(inv -> inv.getArgument(0));
        lenient().when(stockMovementRepository.save(any(StockMovement.class))).thenAnswer(inv -> inv.getArgument(0));
        lenient().when(deliveryNoteRepository.save(any(DeliveryNote.class))).thenAnswer(inv -> inv.getArgument(0));
    }

    // ── fixtures ────────────────────────────────────────────────────────

    private static <T> T withId(T entity, long id) {
        ReflectionTestUtils.setField(entity, "id", id);
        return entity;
    }

    private static Store store(long id) {
        Store s = withId(new Store(), id);
        s.setName("Store " + id);
        return s;
    }

    private static Shift shiftOf(Store store) {
        Shift shift = new Shift();
        shift.setStore(store);
        return shift;
    }

    private static Product product(long id, boolean tracked) {
        Product p = withId(new Product(), id);
        p.setNameEn("Flour " + id);
        p.setTrackInventory(tracked);
        return p;
    }

    private static SaleLine saleLine(long id, Product product, String quantity) {
        SaleLine l = withId(new SaleLine(), id);
        l.setProduct(product);
        l.setQuantity(new BigDecimal(quantity));
        l.setStockDeductedQuantity(BigDecimal.ZERO);
        l.setDeliveredQuantity(BigDecimal.ZERO);
        return l;
    }

    private static Sale sale(String status, Shift shift, SaleLine... lines) {
        Sale s = withId(new Sale(), 10L);
        s.setStatus(status);
        s.setShift(shift);
        s.setLines(new ArrayList<>(List.of(lines)));
        for (SaleLine l : lines) {
            l.setSale(s);
        }
        return s;
    }

    private static DeliveryNote note(Sale sale, String status, Object... lineAndQuantityPairs) {
        DeliveryNote n = withId(new DeliveryNote(), 50L);
        n.setNoteNumber("DN-00050");
        n.setSale(sale);
        n.setStatus(status);
        n.setDeliveryDate(LocalDate.of(2026, 3, 13));
        n.setLines(new ArrayList<>());
        for (int i = 0; i < lineAndQuantityPairs.length; i += 2) {
            DeliveryNoteLine nl = new DeliveryNoteLine();
            nl.setDeliveryNote(n);
            nl.setSaleLine((SaleLine) lineAndQuantityPairs[i]);
            nl.setQuantity(new BigDecimal((String) lineAndQuantityPairs[i + 1]));
            n.getLines().add(nl);
        }
        return n;
    }

    private StockItem stockRow(Product product, Store store, String quantity) {
        StockItem item = new StockItem();
        item.setProduct(product);
        item.setStore(store);
        item.setQuantity(new BigDecimal(quantity));
        lenient().when(stockItemRepository.findByProductIdAndStoreIdForUpdate(product.getId(), store.getId()))
                .thenReturn(Optional.of(item));
        return item;
    }

    /** The two repositories answer the way the real locking reads would: the stored sale and note. */
    private void stubLockedReads(Sale sale, DeliveryNote note) {
        when(deliveryNoteRepository.findById(note.getId())).thenReturn(Optional.of(note));
        when(deliveryNoteRepository.findByIdForUpdate(note.getId())).thenReturn(Optional.of(note));
        when(saleRepository.findByIdForUpdate(sale.getId())).thenReturn(Optional.of(sale));
    }

    private void assertNothingWritten(Sale sale, DeliveryNote note, StockItem row, String quantityBefore) {
        verify(stockItemRepository, never()).save(any());
        verify(stockMovementRepository, never()).save(any());
        verify(deliveryNoteRepository, never()).save(any());
        assertEquals(quantityBefore, row.getQuantity().toPlainString());
        assertEquals("DISPATCHED", note.getStatus());
        for (SaleLine l : sale.getLines()) {
            assertEquals(0, BigDecimal.ZERO.compareTo(l.getStockDeductedQuantity()));
            assertEquals(0, BigDecimal.ZERO.compareTo(l.getDeliveredQuantity()));
        }
    }

    // ── a normal delivery, and the lock sequence ────────────────────────

    @Test
    void delivering_locksTheSaleThenTheNote_andDeductsOnce() {
        Store main = store(1);
        Product flour = product(5L, true);
        SaleLine line = saleLine(1L, flour, "5");
        Sale sale = sale("HOLD", shiftOf(main), line);
        DeliveryNote note = note(sale, "DISPATCHED", line, "2");
        StockItem row = stockRow(flour, main, "10");
        stubLockedReads(sale, note);

        DeliveryNoteDtos.DeliveryNoteResponse response = service.updateStatus(50L, "DELIVERED");

        assertEquals("DELIVERED", response.getStatus());
        assertEquals("8", row.getQuantity().stripTrailingZeros().toPlainString());
        verify(stockMovementRepository, times(1)).save(any(StockMovement.class));
        assertEquals(0, new BigDecimal("2").compareTo(line.getDeliveredQuantity()));
        assertEquals(0, new BigDecimal("2").compareTo(line.getStockDeductedQuantity()));
        InOrder order = inOrder(saleRepository, deliveryNoteRepository);
        order.verify(saleRepository).findByIdForUpdate(10L);       // sale first
        order.verify(deliveryNoteRepository).findByIdForUpdate(50L); // then the note
    }

    @Test
    void aTransitionThatMovesNoStock_locksOnlyTheNote() {
        Store main = store(1);
        SaleLine line = saleLine(1L, product(5L, true), "5");
        Sale sale = sale("HOLD", shiftOf(main), line);
        DeliveryNote note = note(sale, "DISPATCHED", line, "2");
        stubLockedReads(sale, note);

        DeliveryNoteDtos.DeliveryNoteResponse response = service.updateStatus(50L, "CANCELLED");

        assertEquals("CANCELLED", response.getStatus());
        verify(deliveryNoteRepository).findByIdForUpdate(50L);
        verify(saleRepository, never()).findByIdForUpdate(any());
        verify(stockItemRepository, never()).save(any());
        verify(stockMovementRepository, never()).save(any());
    }

    // ── a repeated DELIVERED must not deduct again ──────────────────────

    @Test
    void aRepeatedDelivered_isASafeNoOp_andDeductsNothingTheSecondTime() {
        Store main = store(1);
        Product flour = product(5L, true);
        SaleLine line = saleLine(1L, flour, "5");
        Sale sale = sale("HOLD", shiftOf(main), line);
        DeliveryNote note = note(sale, "DISPATCHED", line, "2");
        StockItem row = stockRow(flour, main, "10");
        stubLockedReads(sale, note);

        service.updateStatus(50L, "DELIVERED");
        // The second request waits on the row locks and then reads what the first one wrote: the same objects here.
        DeliveryNoteDtos.DeliveryNoteResponse second = service.updateStatus(50L, "DELIVERED");

        assertEquals("DELIVERED", second.getStatus());
        assertEquals("8", row.getQuantity().stripTrailingZeros().toPlainString(), "stock must be deducted exactly once");
        verify(stockMovementRepository, times(1)).save(any(StockMovement.class));
        verify(stockItemRepository, times(1)).save(any(StockItem.class));
        assertEquals(0, new BigDecimal("2").compareTo(line.getDeliveredQuantity()), "delivered counter counted once");
        assertEquals(0, new BigDecimal("2").compareTo(line.getStockDeductedQuantity()));
        verify(deliveryNoteRepository, times(1)).save(any(DeliveryNote.class));
    }

    @Test
    void aNoteThatIsCancelled_cannotBeDelivered() {
        Store main = store(1);
        Product flour = product(5L, true);
        SaleLine line = saleLine(1L, flour, "5");
        Sale sale = sale("HOLD", shiftOf(main), line);
        DeliveryNote note = note(sale, "CANCELLED", line, "2");
        StockItem row = stockRow(flour, main, "10");
        stubLockedReads(sale, note);

        assertThrows(ApiException.class, () -> service.updateStatus(50L, "DELIVERED"));

        verify(stockItemRepository, never()).save(any());
        verify(stockMovementRepository, never()).save(any());
        assertEquals("10", row.getQuantity().toPlainString());
        assertEquals("CANCELLED", note.getStatus());
    }

    // ── the sale is re-checked under the lock ───────────────────────────

    @ParameterizedTest
    @ValueSource(strings = {"VOID", "REFUNDED", "PARTIALLY_REFUNDED"})
    void aSaleThatIsNoLongerEligible_refusesDelivery_withNothingWritten(String saleStatus) {
        Store main = store(1);
        Product flour = product(5L, true);
        SaleLine line = saleLine(1L, flour, "5");
        Sale sale = sale(saleStatus, shiftOf(main), line);
        DeliveryNote note = note(sale, "DISPATCHED", line, "2");
        StockItem row = stockRow(flour, main, "10");
        stubLockedReads(sale, note);

        ApiException e = assertThrows(ApiException.class, () -> service.updateStatus(50L, "DELIVERED"));

        assertTrue(e.getMessage().contains("no longer eligible"), e.getMessage());
        assertNothingWritten(sale, note, row, "10");
    }

    @ParameterizedTest
    @ValueSource(strings = {"DRAFT", "HOLD", "PAID", "CREDIT"})
    void theSalesThatWereAlwaysEligible_stillDeliver(String saleStatus) {
        Store main = store(1);
        Product flour = product(5L, true);
        SaleLine line = saleLine(1L, flour, "5");
        // a PAID or CREDIT sale has already deducted all its stock, so delivery only counts the delivered quantity
        boolean alreadyDeducted = "PAID".equals(saleStatus) || "CREDIT".equals(saleStatus);
        if (alreadyDeducted) {
            line.setStockDeductedQuantity(new BigDecimal("5"));
        }
        Sale sale = sale(saleStatus, shiftOf(main), line);
        DeliveryNote note = note(sale, "DISPATCHED", line, "2");
        StockItem row = stockRow(flour, main, "10");
        stubLockedReads(sale, note);

        assertEquals("DELIVERED", service.updateStatus(50L, "DELIVERED").getStatus());

        assertEquals(0, new BigDecimal("2").compareTo(line.getDeliveredQuantity()));
        assertEquals(alreadyDeducted ? "10" : "8", row.getQuantity().stripTrailingZeros().toPlainString());
    }

    // ── strict store resolution ─────────────────────────────────────────

    @Test
    void anAmbiguousStore_refusesTheDelivery_andNeverFallsBackToTheFirstStore() {
        Product flour = product(5L, true);
        SaleLine line = saleLine(1L, flour, "5");
        Sale sale = sale("HOLD", null, line); // no shift, so no store source
        DeliveryNote note = note(sale, "DISPATCHED", line, "2");
        Store first = store(1);
        Store second = store(2);
        StockItem row = stockRow(flour, first, "10"); // the stock row a "first store" fallback would have used
        when(storeRepository.findAll()).thenReturn(List.of(first, second));
        stubLockedReads(sale, note);

        ApiException e = assertThrows(ApiException.class, () -> service.updateStatus(50L, "DELIVERED"));

        assertTrue(e.getMessage().contains("Cannot determine which store"), e.getMessage());
        assertNothingWritten(sale, note, row, "10");
        verify(stockItemRepository, never()).findByProductIdAndStoreIdForUpdate(any(), any());
        verify(stockItemRepository, never()).findByProductIdAndStoreId(any(), any());
    }

    @Test
    void aSoleConfiguredStore_isAnUnambiguousAnswer() {
        Product flour = product(5L, true);
        SaleLine line = saleLine(1L, flour, "5");
        Sale sale = sale("HOLD", null, line);
        DeliveryNote note = note(sale, "DISPATCHED", line, "2");
        Store only = store(7);
        StockItem row = stockRow(flour, only, "10");
        when(storeRepository.findAll()).thenReturn(List.of(only));
        stubLockedReads(sale, note);

        assertEquals("DELIVERED", service.updateStatus(50L, "DELIVERED").getStatus());

        assertEquals("8", row.getQuantity().stripTrailingZeros().toPlainString());
    }

    @Test
    void noConfiguredStore_refusesTheDelivery() {
        Product flour = product(5L, true);
        SaleLine line = saleLine(1L, flour, "5");
        Sale sale = sale("HOLD", null, line);
        DeliveryNote note = note(sale, "DISPATCHED", line, "2");
        StockItem row = stockRow(flour, store(1), "10");
        when(storeRepository.findAll()).thenReturn(List.of());
        stubLockedReads(sale, note);

        ApiException e = assertThrows(ApiException.class, () -> service.updateStatus(50L, "DELIVERED"));

        assertEquals("No store configured", e.getMessage());
        assertNothingWritten(sale, note, row, "10");
    }

    @Test
    void theStoreIsOnlyNeeded_whenTrackedStockWouldMove() {
        // an untracked product moves no stock, so an ambiguous store does not matter and is not even asked
        Product service1 = product(5L, false);
        SaleLine line = saleLine(1L, service1, "5");
        Sale sale = sale("HOLD", null, line);
        DeliveryNote note = note(sale, "DISPATCHED", line, "2");
        stubLockedReads(sale, note);

        assertEquals("DELIVERED", service.updateStatus(50L, "DELIVERED").getStatus());

        verifyNoInteractions(storeRepository);
        verify(stockItemRepository, never()).save(any());
        assertEquals(0, new BigDecimal("2").compareTo(line.getDeliveredQuantity()));
    }

    // ── all-or-nothing: a bad line refuses the whole delivery before any write ──

    @Test
    void oneLineDeliveringMoreThanIsLeft_refusesTheWholeDelivery_beforeTheFirstLineIsApplied() {
        Store main = store(1);
        Product flour = product(5L, true);
        Product sugar = product(6L, true);
        SaleLine good = saleLine(1L, flour, "5");
        SaleLine bad = saleLine(2L, sugar, "3");
        Sale sale = sale("HOLD", shiftOf(main), good, bad);
        DeliveryNote note = note(sale, "DISPATCHED", good, "2", bad, "4"); // 4 of 3: over-delivery on the second line
        StockItem goodRow = stockRow(flour, main, "10");
        stockRow(sugar, main, "10");
        stubLockedReads(sale, note);

        ApiException e = assertThrows(ApiException.class, () -> service.updateStatus(50L, "DELIVERED"));

        assertTrue(e.getMessage().contains("exceeds remaining undelivered quantity"), e.getMessage());
        assertEquals("10", goodRow.getQuantity().toPlainString(), "the valid first line must not have been applied");
        assertEquals(0, BigDecimal.ZERO.compareTo(good.getDeliveredQuantity()));
        assertEquals(0, BigDecimal.ZERO.compareTo(good.getStockDeductedQuantity()));
        verify(stockItemRepository, never()).save(any());
        verify(stockMovementRepository, never()).save(any());
        assertEquals("DISPATCHED", note.getStatus());
    }

    @Test
    void anUnknownNote_isRejected_andNothingIsLocked() {
        when(deliveryNoteRepository.findById(99L)).thenReturn(Optional.empty());

        assertThrows(ApiException.class, () -> service.updateStatus(99L, "DELIVERED"));

        verify(saleRepository, never()).findByIdForUpdate(any());
        verify(deliveryNoteRepository, never()).findByIdForUpdate(any());
    }

    @Test
    void anUnsupportedStatus_isRejected_beforeAnyRead() {
        assertThrows(ApiException.class, () -> service.updateStatus(50L, "SHIPPED"));

        verifyNoInteractions(deliveryNoteRepository, saleRepository);
    }

    // ── the shared store rule, directly ─────────────────────────────────

    @Test
    void storeResolver_prefersTheShiftStore_thenTheRegisterStore_thenAnOnlyStore() {
        Store shiftStore = store(1);
        Store registerStore = store(2);

        assertSame(shiftStore, InventoryStoreResolver.resolve(sale("HOLD", shiftOf(shiftStore)), null, storeRepository));

        Shift viaRegister = new Shift();
        Register register = new Register();
        register.setStore(registerStore);
        viaRegister.setRegister(register);
        assertSame(registerStore, InventoryStoreResolver.resolve(sale("HOLD", viaRegister), null, storeRepository));

        Store only = store(3);
        when(storeRepository.findAll()).thenReturn(List.of(only));
        assertSame(only, InventoryStoreResolver.resolve(sale("HOLD", null), null, storeRepository));

        Shift pending = shiftOf(store(4));
        assertEquals(4L, InventoryStoreResolver.resolve(sale("HOLD", null), pending, storeRepository).getId());
    }

    @Test
    void storeResolver_neverPicksTheFirstOfSeveral() {
        when(storeRepository.findAll()).thenReturn(List.of(store(1), store(2), store(3)));

        assertThrows(ApiException.class, () -> InventoryStoreResolver.resolve(sale("HOLD", null), null, storeRepository));
    }
}
