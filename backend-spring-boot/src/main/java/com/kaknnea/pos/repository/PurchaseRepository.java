package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.Purchase;
import jakarta.persistence.LockModeType;
import java.util.List;
import java.util.Optional;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface PurchaseRepository extends JpaRepository<Purchase, Long> {

    /** Row lock on the purchase for receive. Plain query on purpose (see ProductionOrderRepository). */
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select p from Purchase p where p.id = :id")
    Optional<Purchase> findByIdForUpdate(@Param("id") Long id);

    /**
     * The destination store as a scalar. EMPTY both when there is no such purchase and when the purchase has no
     * store (a legacy row) - callers tell the two apart with {@code existsById}.
     */
    @Query("select s.id from Purchase p join p.store s where p.id = :id")
    Optional<Long> findStoreIdById(@Param("id") Long id);

    @Query("""
            select p.status, line.quantity, concat('Purchase #', p.id), p.createdAt
            from Purchase p
            join p.lines line
            where line.product.id = :productId
            order by p.createdAt desc, p.id desc
            """)
    List<Object[]> findProductHistoryRows(Long productId);
}
