package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.PurchaseOrder;
import jakarta.persistence.LockModeType;
import java.time.Instant;
import java.util.Collection;
import java.util.List;
import java.util.Optional;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.JpaSpecificationExecutor;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface PurchaseOrderRepository extends JpaRepository<PurchaseOrder, Long>, JpaSpecificationExecutor<PurchaseOrder> {
    /**
     * Row lock on the order itself, for goods receipts. A plain query (no fetch joins): a locking SELECT that joins
     * other tables also locks their rows in MySQL. The status MUST be re-read from the entity returned here, and the
     * order must not have been loaded earlier in the same transaction (see {@link #findStoreIdById}).
     */
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select o from PurchaseOrder o where o.id = :id")
    Optional<PurchaseOrder> findByIdForUpdate(@Param("id") Long id);

    /** The order's store as a scalar - authorizes without loading (and so caching) the order before it is locked. */
    @Query("select o.store.id from PurchaseOrder o where o.id = :id")
    Optional<Long> findStoreIdById(@Param("id") Long id);

    long countByStatus(String status);

    long countByStatusIn(Collection<String> statuses);

    @Query("""
            select po.supplier.id, max(po.orderedAt)
            from PurchaseOrder po
            where po.orderedAt is not null
            group by po.supplier.id
            """)
    List<Object[]> summarizeLatestOrderedAtBySupplier();

    @Query("""
            select max(po.orderedAt)
            from PurchaseOrder po
            where po.supplier.id = :supplierId
              and po.orderedAt is not null
            """)
    Instant findLatestOrderedAtBySupplierId(Long supplierId);

    @Query("""
            select po from PurchaseOrder po
            join fetch po.supplier
            join fetch po.store
            where ((po.orderedAt is not null and po.orderedAt >= :start and po.orderedAt < :end)
                or (po.orderedAt is null and po.createdAt >= :start and po.createdAt < :end))
            order by po.orderedAt asc, po.id asc
            """)
    List<PurchaseOrder> findReportOrders(Instant start, Instant end);
}
