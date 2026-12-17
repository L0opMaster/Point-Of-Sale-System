package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.PurchaseOrderLine;
import jakarta.persistence.LockModeType;
import java.util.List;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface PurchaseOrderLineRepository extends JpaRepository<PurchaseOrderLine, Long> {

    /**
     * The order's lines with a LOCKING (current) read, in line-id order. A goods receipt reads and writes
     * {@code receivedQuantity}, which another receipt may have changed while this one waited for the order lock; under
     * MySQL's REPEATABLE READ an ordinary read after the lock wait could still return the pre-wait snapshot.
     * Deliberately a plain query (no joins, no entity graph): a locking SELECT that joins also locks the joined rows.
     * The caller must already hold the order row lock ({@link PurchaseOrderRepository#findByIdForUpdate}).
     */
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select l from PurchaseOrderLine l where l.purchaseOrder.id = :orderId order by l.id asc")
    List<PurchaseOrderLine> findByPurchaseOrderIdForUpdate(@Param("orderId") Long orderId);
}
