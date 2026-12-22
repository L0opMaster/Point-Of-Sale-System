package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.StockBatch;
import jakarta.persistence.LockModeType;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface StockBatchRepository extends JpaRepository<StockBatch, Long> {

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("""
            SELECT b FROM StockBatch b
            WHERE b.store.id = :storeId
              AND b.product.id = :productId
              AND b.quantity > 0
            ORDER BY CASE WHEN b.expiryDate IS NULL THEN 1 ELSE 0 END ASC, b.expiryDate ASC, b.id ASC
            """)
    List<StockBatch> findPositiveBatchesFefoForUpdate(@Param("storeId") Long storeId, @Param("productId") Long productId);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("""
            SELECT b FROM StockBatch b
            WHERE b.store.id = :storeId
              AND b.product.id = :productId
            ORDER BY CASE WHEN b.expiryDate IS NULL THEN 1 ELSE 0 END ASC, b.expiryDate ASC, b.id ASC
            """)
    List<StockBatch> findAllBatchesFefoForUpdate(@Param("storeId") Long storeId, @Param("productId") Long productId);

    @Query("""
            SELECT b FROM StockBatch b
            WHERE b.store.id = :storeId
              AND b.quantity > :zero
              AND b.expiryDate IS NOT NULL
              AND b.expiryDate <= :cutoff
            ORDER BY b.expiryDate ASC, b.id ASC
            """)
    List<StockBatch> findExpiringOrExpired(
            @Param("storeId") Long storeId,
            @Param("cutoff") LocalDate cutoff,
            @Param("zero") BigDecimal zero);
}
