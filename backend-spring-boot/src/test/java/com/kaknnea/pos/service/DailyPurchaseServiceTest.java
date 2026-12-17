package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.DailyPurchase;
import com.kaknnea.pos.dto.DailyPurchaseDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.DailyPurchaseRepository;
import com.kaknnea.pos.repository.UserRepository;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.test.util.ReflectionTestUtils;

/** Day-to-day purchases (no supplier): the total, the date, soft delete, the summary. */
@ExtendWith(MockitoExtension.class)
class DailyPurchaseServiceTest {

    @Mock DailyPurchaseRepository repository;
    @Mock UserRepository userRepository;
    @Mock AuditService auditService;

    DailyPurchaseService service;

    @BeforeEach
    void setUp() {
        service = new DailyPurchaseService(repository, userRepository, auditService);
        org.mockito.Mockito.lenient().when(repository.save(any(DailyPurchase.class)))
                .thenAnswer(i -> {
                    DailyPurchase p = i.getArgument(0);
                    if (p.getId() == null) {
                        ReflectionTestUtils.setField(p, "id", 1L);
                    }
                    return p;
                });
    }

    private static DailyPurchaseDtos.DailyPurchaseRequest request(String name, String qty, String unit,
            String price, String total) {
        DailyPurchaseDtos.DailyPurchaseRequest r = new DailyPurchaseDtos.DailyPurchaseRequest();
        r.setItemName(name);
        r.setQuantity(new BigDecimal(qty));
        r.setUnit(unit);
        r.setUnitPrice(new BigDecimal(price));
        r.setTotalPrice(total == null ? null : new BigDecimal(total));
        return r;
    }

    @Test
    void totalIsQuantityTimesPriceWhenNoneIsTyped() {
        var created = service.create(request("Pork", "2.5", "kg", "18000", null));

        assertEquals("Pork", created.getItemName());
        assertEquals("kg", created.getUnit());
        assertEquals(0, new BigDecimal("45000.00").compareTo(created.getTotalPrice()));
        assertEquals(LocalDate.now().toString(), created.getPurchaseDate()); // today by default
    }

    @Test
    void aTypedTotalIsKeptBecauseThatIsWhatWasPaid() {
        // 3 bags at 4,000 would be 12,000 — but the seller gave a discount.
        var created = service.create(request("Rice bag", "3", "bag", "4000", "11500"));

        assertEquals(0, new BigDecimal("11500.00").compareTo(created.getTotalPrice()));
        assertEquals(0, new BigDecimal("4000.00").compareTo(created.getUnitPrice()));
    }

    @Test
    void fractionalQuantitiesRoundTheTotalToTwoDecimals() {
        var created = service.create(request("Sugar", "0.333", "kg", "100", null));

        assertEquals(0, new BigDecimal("33.30").compareTo(created.getTotalPrice()));
    }

    @Test
    void blankUnitAndNoteAreStoredAsNothing() {
        var r = request("Ice", "1", "  ", "500", null);
        r.setNote("   ");
        var created = service.create(r);

        assertEquals(null, created.getUnit());
        assertEquals(null, created.getNote());
    }

    @Test
    void aBadDateIsRefused() {
        var r = request("Ice", "1", "bag", "500", null);
        r.setPurchaseDate("06/10/2026");

        assertThrows(ApiException.class, () -> service.create(r));
        verify(repository, never()).save(any());
    }

    @Test
    void deleteTakesItOffTheListsButKeepsTheRow() {
        DailyPurchase p = new DailyPurchase();
        ReflectionTestUtils.setField(p, "id", 5L);
        p.setActive(true);
        when(repository.findById(5L)).thenReturn(Optional.of(p));

        service.delete(5L);

        assertFalse(p.isActive());
        verify(repository).save(p);
        verify(repository, never()).delete(any(DailyPurchase.class));
    }

    @Test
    void editingOrDeletingADeletedOneIsRefused() {
        DailyPurchase gone = new DailyPurchase();
        gone.setActive(false);
        when(repository.findById(9L)).thenReturn(Optional.of(gone));

        assertThrows(ApiException.class, () -> service.delete(9L));
        assertThrows(ApiException.class,
                () -> service.update(9L, request("Ice", "1", "bag", "500", null)));
    }

    @Test
    void updateReplacesTheFieldsAndRecomputesTheTotal() {
        DailyPurchase p = new DailyPurchase();
        ReflectionTestUtils.setField(p, "id", 7L);
        p.setActive(true);
        p.setItemName("Old");
        when(repository.findById(7L)).thenReturn(Optional.of(p));

        var updated = service.update(7L, request("Eggs", "30", "pcs", "400", null));

        assertEquals("Eggs", updated.getItemName());
        assertEquals(0, new BigDecimal("12000.00").compareTo(updated.getTotalPrice()));
    }

    @Test
    void summaryCountsAndAddsUpTheRange() {
        DailyPurchase a = new DailyPurchase();
        a.setTotalPrice(new BigDecimal("45000.00"));
        DailyPurchase b = new DailyPurchase();
        b.setTotalPrice(new BigDecimal("11500.50"));
        when(repository.findByActiveTrueAndPurchaseDateBetweenOrderByPurchaseDateDescIdDesc(
                LocalDate.parse("2026-10-01"), LocalDate.parse("2026-10-31")))
                .thenReturn(List.of(a, b));

        var summary = service.summary("2026-10-01", "2026-10-31");

        assertEquals(2, summary.getCount());
        assertEquals(0, new BigDecimal("56500.50").compareTo(summary.getTotalAmount()));
    }

    @Test
    void aRangeThatEndsBeforeItStartsIsRefused() {
        assertThrows(ApiException.class, () -> service.list("2026-10-31", "2026-10-01"));
    }
}
