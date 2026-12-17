package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.ProductionOrder;
import com.kaknnea.pos.domain.ProductionOrderLine;
import jakarta.persistence.LockModeType;
import java.util.Collection;
import java.util.List;
import java.util.Optional;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface ProductionOrderRepository extends JpaRepository<ProductionOrder, Long> {

    /**
     * Row lock on the order itself, for start / complete / cancel. Deliberately a plain query (no entity graph, no
     * joins): a locking SELECT that joins other tables also locks their rows in MySQL. The status MUST be re-read
     * from the entity returned here - and the order must not have been loaded earlier in the same transaction, or
     * the persistence context hands back its stale copy (see {@link #findStoreIdById}).
     */
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select o from ProductionOrder o where o.id = :id")
    Optional<ProductionOrder> findByIdForUpdate(@Param("id") Long id);

    /** The order's store as a scalar - authorizes without loading (and so caching) the order before it is locked. */
    @Query("select o.store.id from ProductionOrder o where o.id = :id")
    Optional<Long> findStoreIdById(@Param("id") Long id);

    /**
     * The order's lines with a LOCKING (current) read, in component-product-id order - which is also the order their
     * product locks are taken in. Start and cancel read and write {@code consumedQuantity}, which another transaction
     * may have changed while this one waited for the order lock.
     *
     * <p>Why not just {@code order.getLines()}: the store lookup and the authorization before the lock are ordinary
     * (consistent) reads, and under MySQL's default REPEATABLE READ the first one fixes this transaction's snapshot -
     * BEFORE the lock wait. A lock query returns current data, but an ordinary read after it still sees that older
     * snapshot, so a cancel that waited behind a start would see {@code consumedQuantity = 0} and restock nothing.
     * Anything mutable that is read after the lock must therefore be read with a locking query too.
     */
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select l from ProductionOrderLine l where l.productionOrder.id = :orderId order by l.componentProduct.id asc, l.id asc")
    List<ProductionOrderLine> findLinesForUpdate(@Param("orderId") Long orderId);

    List<ProductionOrder> findByStoreIdInOrderByIdAsc(Collection<Long> storeIds);
}
