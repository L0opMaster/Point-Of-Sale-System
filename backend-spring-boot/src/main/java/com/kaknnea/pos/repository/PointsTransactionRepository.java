package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.PointsTransaction;
import java.util.List;
import java.util.Optional;
import org.springframework.data.domain.Pageable;
import org.springframework.data.domain.Slice;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface PointsTransactionRepository extends JpaRepository<PointsTransaction, Long> {
    List<PointsTransaction> findByCustomerIdOrderByCreatedAtDesc(Long customerId);

    /** One page of a customer's ledger; the caller supplies the sort (see LoyaltyService#getPointsBalance). */
    Slice<PointsTransaction> findByCustomerId(Long customerId, Pageable pageable);

    Optional<PointsTransaction> findBySaleIdAndType(Long saleId, String type);

    boolean existsBySaleIdAndType(Long saleId, String type);

    /**
     * Sum of the signed {@code points} delta already posted for this sale
     * under {@code type} — e.g. summing "EARN_REVERSE" rows (always
     * negative) tells {@link com.kaknnea.pos.service.LoyaltyService} how
     * many of a sale's earned points have already been clawed back by a
     * prior partial refund, so a later refund on the same sale reverses
     * only its own incremental share instead of double-counting.
     */
    @Query("select coalesce(sum(pt.points), 0) from PointsTransaction pt where pt.sale.id = :saleId and pt.type = :type")
    int sumPointsBySaleIdAndType(@Param("saleId") Long saleId, @Param("type") String type);
}
