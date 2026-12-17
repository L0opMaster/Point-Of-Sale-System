package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.StockBatch;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.exception.CodedApiException;
import com.kaknnea.pos.repository.StockBatchRepository;
import com.kaknnea.pos.util.BusinessTime;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * FEFO (First-Expired, First-Out) batch/lot/expiry inventory service for Minimart operations (C-09, V220).
 *
 * <p>When a SKU has no active {@link StockBatch} rows in a store (non-batch-tracked SKU or Restaurant/Cafe),
 * {@link #deductFefo} is a clean no-op so aggregate {@code StockItem} behavior stays 100% backward-compatible.
 * When batches exist, expired batches ({@code expiryDate < today}) are strictly skipped and checkout is blocked
 * with {@code EXPIRED_STOCK_BLOCKED} if non-expired stock cannot fulfill the sale quantity.
 */
@Service
public class StockBatchService {

    public static final String EXPIRED_STOCK_BLOCKED = "EXPIRED_STOCK_BLOCKED";

    private final StockBatchRepository stockBatchRepository;

    public StockBatchService(StockBatchRepository stockBatchRepository) {
        this.stockBatchRepository = stockBatchRepository;
    }

    @Transactional
    public void deductFefo(Store store, Product product, BigDecimal quantity, LocalDate today) {
        deductFefoInternal(store, product, quantity, today, false, null);
    }

    /**
     * Offline sync variant: deducts unexpired batches first and records a shortage warning instead of
     * aborting a transaction that already completed offline.
     */
    @Transactional
    public void deductFefoAllowNegative(Store store, Product product, BigDecimal quantity, LocalDate today,
            List<String> warnings) {
        deductFefoInternal(store, product, quantity, today, true, warnings);
    }

    private void deductFefoInternal(Store store, Product product, BigDecimal quantity, LocalDate today,
            boolean allowShortage, List<String> warnings) {
        if (store == null || product == null || quantity == null || quantity.compareTo(BigDecimal.ZERO) <= 0) {
            return;
        }
        List<StockBatch> batches = stockBatchRepository.findPositiveBatchesFefoForUpdate(store.getId(), product.getId());
        if (batches.isEmpty()) {
            return; // Not batch-tracked in this store; aggregate StockItem handles deduction.
        }
        LocalDate effectiveToday = today != null ? today : BusinessTime.today();
        BigDecimal remaining = quantity;
        boolean sawExpired = false;
        for (StockBatch batch : batches) {
            if (batch.getExpiryDate() != null && batch.getExpiryDate().isBefore(effectiveToday)) {
                sawExpired = true;
                continue;
            }
            if (remaining.compareTo(BigDecimal.ZERO) <= 0) {
                break;
            }
            BigDecimal take = batch.getQuantity().min(remaining);
            batch.setQuantity(batch.getQuantity().subtract(take));
            stockBatchRepository.save(batch);
            remaining = remaining.subtract(take);
        }
        if (remaining.compareTo(BigDecimal.ZERO) > 0) {
            if (allowShortage) {
                if (warnings != null) {
                    String sku = product.getSku() != null ? product.getSku() : String.valueOf(product.getId());
                    warnings.add((sawExpired ? "OFFLINE_EXPIRED_OR_SHORT_BATCH:" : "OFFLINE_BATCH_SHORTAGE:") + sku);
                }
                return;
            }
            if (sawExpired) {
                throw new CodedApiException(EXPIRED_STOCK_BLOCKED,
                        "Cannot sell expired stock for " + product.getNameEn() + " (insufficient unexpired batch quantity)");
            }
            throw new ApiException("Insufficient batch stock for " + product.getNameEn());
        }
    }

    @Transactional(readOnly = true)
    public List<StockBatch> listExpiringOrExpired(Long storeId, int withinDays) {
        LocalDate cutoff = BusinessTime.today().plusDays(Math.max(0, withinDays));
        return stockBatchRepository.findExpiringOrExpired(storeId, cutoff, BigDecimal.ZERO);
    }
}
