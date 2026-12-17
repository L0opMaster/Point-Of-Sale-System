package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.SaleLine;
import com.kaknnea.pos.domain.StockBatch;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.exception.CodedApiException;
import com.kaknnea.pos.repository.StockBatchRepository;
import com.kaknnea.pos.util.TaxCalculator;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

/**
 * Release C regression tests covering:
 * - C-09: Minimart StockBatchService FEFO deduction & expired-item checkout blocking.
 * - M-08: TaxCalculator VAT-inclusive vs tax-exclusive calculations.
 */
class ReleaseCMultistoreFefoAndVatTest {

    @Test
    void deductFefo_usesEarliestUnexpiredBatchFirst_andSkipsExpired() {
        StockBatchRepository repo = mock(StockBatchRepository.class);
        StockBatchService service = new StockBatchService(repo);

        Store store = new Store();
        store.setId(1L);
        Product milk = new Product();
        milk.setId(10L);
        milk.setNameEn("Fresh Milk");

        LocalDate today = LocalDate.of(2026, 12, 8);

        StockBatch expired = new StockBatch();
        expired.setId(1L);
        expired.setExpiryDate(today.minusDays(1));
        expired.setQuantity(new BigDecimal("5.000000"));

        StockBatch soon = new StockBatch();
        soon.setId(2L);
        soon.setExpiryDate(today.plusDays(3));
        soon.setQuantity(new BigDecimal("2.000000"));

        StockBatch later = new StockBatch();
        later.setId(3L);
        later.setExpiryDate(today.plusDays(30));
        later.setQuantity(new BigDecimal("10.000000"));

        when(repo.findPositiveBatchesFefoForUpdate(1L, 10L)).thenReturn(List.of(expired, soon, later));

        service.deductFefo(store, milk, new BigDecimal("4"), today);

        assertEquals(0, expired.getQuantity().compareTo(new BigDecimal("5")), "Expired batch must never be touched");
        assertEquals(0, soon.getQuantity().compareTo(BigDecimal.ZERO), "Earliest unexpired batch should be drained first");
        assertEquals(0, later.getQuantity().compareTo(new BigDecimal("8")), "Remaining qty should come from next unexpired batch");
        verify(repo, times(2)).save(any(StockBatch.class));
    }

    @Test
    void deductFefo_blocksCheckoutWhenOnlyExpiredBatchesRemain() {
        StockBatchRepository repo = mock(StockBatchRepository.class);
        StockBatchService service = new StockBatchService(repo);

        Store store = new Store();
        store.setId(1L);
        Product yogurt = new Product();
        yogurt.setId(11L);
        yogurt.setNameEn("Yogurt");

        LocalDate today = LocalDate.of(2026, 12, 8);
        StockBatch expired = new StockBatch();
        expired.setId(1L);
        expired.setExpiryDate(today.minusDays(2));
        expired.setQuantity(new BigDecimal("10.000000"));

        when(repo.findPositiveBatchesFefoForUpdate(1L, 11L)).thenReturn(List.of(expired));

        CodedApiException ex = assertThrows(CodedApiException.class,
                () -> service.deductFefo(store, yogurt, BigDecimal.ONE, today));
        assertEquals(StockBatchService.EXPIRED_STOCK_BLOCKED, ex.getCode());
    }

    @Test
    void taxCalculator_supportsVatInclusiveMode_m08() {
        SaleLine line = new SaleLine();
        line.setLineTotal(new BigDecimal("11.00"));
        line.setTaxRate(0.10);

        List<TaxCalculator.LineTax> inclusive = TaxCalculator.computeLineTaxes(List.of(line), BigDecimal.ZERO, true);
        assertEquals(new BigDecimal("10.00"), inclusive.get(0).taxable());
        assertEquals(new BigDecimal("1.00"), inclusive.get(0).tax());

        List<TaxCalculator.LineTax> exclusive = TaxCalculator.computeLineTaxes(List.of(line), BigDecimal.ZERO, false);
        assertEquals(new BigDecimal("11.00"), exclusive.get(0).taxable());
        assertEquals(new BigDecimal("1.10"), exclusive.get(0).tax());
    }
}
