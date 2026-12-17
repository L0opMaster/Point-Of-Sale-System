package com.kaknnea.pos.repository;

import java.math.BigDecimal;
import com.kaknnea.pos.domain.StockItem;
import java.util.Optional;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import jakarta.persistence.LockModeType;

import java.util.List;

public interface StockItemRepository extends JpaRepository<StockItem, Long> {
    @EntityGraph(attributePaths = {"product", "product.stockUnit", "store"})
    Optional<StockItem> findByProductIdAndStoreId(Long productId, Long storeId);

    /**
     * Row lock on exactly one stock row. Deliberately NO {@code @EntityGraph}: a locking SELECT that joins products,
     * units and stores ends in a plain {@code FOR UPDATE}, which in MySQL locks the joined rows too - the product, the
     * store and the unit - serialising every stock operation of the store and deadlocking multi-line operations
     * against single-product ones. Product / store / unit stay lazy and are loaded (without a lock) if a caller
     * touches them inside its transaction.
     */
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select s from StockItem s where s.product.id = :productId and s.store.id = :storeId")
    Optional<StockItem> findByProductIdAndStoreIdForUpdate(@Param("productId") Long productId, @Param("storeId") Long storeId);

    @EntityGraph(attributePaths = {"product", "product.stockUnit", "store"})
    List<StockItem> findAllByProductId(Long productId);

    /**
     * Every stock row of the product, across ALL stores, read with a shared row lock (a CURRENT read). The receive paths
     * need it to weight the product's cost by its total on hand: a plain read in MySQL's default isolation level (REPEATABLE
     * READ) uses the transaction's snapshot and would not see a receipt that committed while this transaction waited for the
     * product lock. Called only after the product row is locked, which every stock writer also does before its stock row.
     * Deliberately NO {@code @EntityGraph} (see {@link #findByProductIdAndStoreIdForUpdate}).
     */
    @Lock(LockModeType.PESSIMISTIC_READ)
    @Query("select s from StockItem s where s.product.id = :productId")
    List<StockItem> findAllByProductIdForShare(@Param("productId") Long productId);

    /** The product's total on hand across all stores, from {@link #findAllByProductIdForShare}. Zero when it has no rows. */
    default BigDecimal totalOnHandLocked(Long productId) {
        return findAllByProductIdForShare(productId).stream()
                .map(StockItem::getQuantity)
                .filter(java.util.Objects::nonNull)
                .reduce(BigDecimal.ZERO, BigDecimal::add);
    }

    @EntityGraph(attributePaths = {"product", "product.stockUnit", "store"})
    List<StockItem> findAllByStoreId(Long storeId);

    @EntityGraph(attributePaths = {"product", "product.stockUnit", "store"})
    List<StockItem> findAllByStoreIdIn(java.util.Collection<Long> storeIds);

    @Override
    @EntityGraph(attributePaths = {"product", "product.stockUnit", "store"})
    List<StockItem> findAll();

    @Query("""
            select s from StockItem s
            join fetch s.product p
            left join fetch p.stockUnit
            join fetch s.store
            where s.lowStockThreshold is not null
              and s.quantity <= s.lowStockThreshold
            order by s.quantity asc, s.id asc
            """)
    List<StockItem> findLowStockItems(Pageable pageable);

    @Query("""
            select s from StockItem s
            join fetch s.product p
            left join fetch p.stockUnit
            join fetch s.store
            order by p.nameEn asc, s.id asc
            """)
    List<StockItem> findStockCountFallbackRows(Pageable pageable);
}
