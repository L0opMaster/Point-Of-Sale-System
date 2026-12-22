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

    /**
     * Keeps batch-tracked SKUs in sync on inbound receipts (GRN / stock-in): creates a batch when
     * lot/expiry metadata is supplied OR when the SKU already has batch rows in this store.
     * Non-batch-tracked SKUs without batch metadata remain untouched.
     */
    @Transactional
    public void receiveIfTrackedOrSpecified(Store store, Product product, BigDecimal quantity,
            String batchNumber, String lotNumber, LocalDate expiryDate, BigDecimal unitCost) {
        if (store == null || product == null || quantity == null || quantity.compareTo(BigDecimal.ZERO) <= 0) {
            return;
        }
        boolean hasMetadata = (batchNumber != null && !batchNumber.isBlank()) || expiryDate != null;
        List<StockBatch> existing = hasMetadata
                ? List.of()
                : stockBatchRepository.findAllBatchesFefoForUpdate(store.getId(), product.getId());
        if (!hasMetadata && existing.isEmpty()) {
            return;
        }
        StockBatch batch = new StockBatch();
        batch.setStore(store);
        batch.setProduct(product);
        batch.setBatchNumber((batchNumber != null && !batchNumber.isBlank())
                ? batchNumber.trim()
                : "AUTO-" + BusinessTime.today() + "-" + System.currentTimeMillis() % 100_000);
        batch.setLotNumber(lotNumber);
        batch.setExpiryDate(expiryDate);
        batch.setQuantity(quantity);
        batch.setUnitCost(unitCost);
        stockBatchRepository.save(batch);
    }

    /** Restores returned/voided stock into the newest unexpired batch when the SKU is batch-tracked. */
    @Transactional
    public void restoreIfTracked(Store store, Product product, BigDecimal quantity, String reference) {
        if (store == null || product == null || quantity == null || quantity.compareTo(BigDecimal.ZERO) <= 0) {
            return;
        }
        List<StockBatch> batches = stockBatchRepository.findAllBatchesFefoForUpdate(store.getId(), product.getId());
        if (batches.isEmpty()) {
            return;
        }
        LocalDate today = BusinessTime.today();
        StockBatch target = null;
        for (int i = batches.size() - 1; i >= 0; i--) {
            StockBatch b = batches.get(i);
            if (b.getExpiryDate() == null || !b.getExpiryDate().isBefore(today)) {
                target = b;
                break;
            }
        }
        if (target == null) {
            target = new StockBatch();
            target.setStore(store);
            target.setProduct(product);
            target.setBatchNumber(reference != null && !reference.isBlank() ? reference : "RET-" + today);
            target.setQuantity(BigDecimal.ZERO);
        }
        target.setQuantity(target.getQuantity().add(quantity));
        stockBatchRepository.save(target);
    }

    /** Moves batch quantities FEFO from source store to destination store when source is batch-tracked. */
    @Transactional
    public void transferIfTracked(Store fromStore, Store toStore, Product product, BigDecimal quantity, String transferRef) {
        if (fromStore == null || toStore == null || product == null || quantity == null || quantity.compareTo(BigDecimal.ZERO) <= 0) {
            return;
        }
        List<StockBatch> fromBatches = stockBatchRepository.findPositiveBatchesFefoForUpdate(fromStore.getId(), product.getId());
        if (fromBatches.isEmpty()) {
            return;
        }
        BigDecimal remaining = quantity;
        for (StockBatch src : fromBatches) {
            if (remaining.compareTo(BigDecimal.ZERO) <= 0) {
                break;
            }
            BigDecimal take = src.getQuantity().min(remaining);
            src.setQuantity(src.getQuantity().subtract(take));
            stockBatchRepository.save(src);

            StockBatch dst = new StockBatch();
            dst.setStore(toStore);
            dst.setProduct(product);
            dst.setBatchNumber(src.getBatchNumber());
            dst.setLotNumber(src.getLotNumber());
            dst.setExpiryDate(src.getExpiryDate());
            dst.setQuantity(take);
            dst.setUnitCost(src.getUnitCost());
            stockBatchRepository.save(dst);
            remaining = remaining.subtract(take);
        }
    }

    /** Synchronizes batch rows on signed stock adjustments / inventory counts when the SKU is batch-tracked. */
    @Transactional
    public void adjustIfTracked(Store store, Product product, BigDecimal signedDelta, String reason) {
        if (store == null || product == null || signedDelta == null || signedDelta.compareTo(BigDecimal.ZERO) == 0) {
            return;
        }
        if (signedDelta.signum() > 0) {
            restoreIfTracked(store, product, signedDelta, reason);
        } else {
            List<StockBatch> batches = stockBatchRepository.findPositiveBatchesFefoForUpdate(store.getId(), product.getId());
            if (batches.isEmpty()) {
                return;
            }
            BigDecimal remaining = signedDelta.abs();
            for (StockBatch batch : batches) {
                if (remaining.compareTo(BigDecimal.ZERO) <= 0) {
                    break;
                }
                BigDecimal take = batch.getQuantity().min(remaining);
                batch.setQuantity(batch.getQuantity().subtract(take));
                stockBatchRepository.save(batch);
                remaining = remaining.subtract(take);
            }
        }
    }
}
