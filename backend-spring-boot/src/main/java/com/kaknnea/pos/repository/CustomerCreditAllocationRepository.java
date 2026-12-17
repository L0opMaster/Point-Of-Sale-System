package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.CustomerCreditAllocation;
import java.util.Collection;
import java.util.List;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface CustomerCreditAllocationRepository extends JpaRepository<CustomerCreditAllocation, Long> {
    List<CustomerCreditAllocation> findByCustomerIdOrderByCreatedAtDesc(Long customerId);
    List<CustomerCreditAllocation> findByPaymentIdOrderByCreatedAtAsc(Long paymentId);

    /** Which of these payments settled customer debt (they have at least one allocation). */
    @Query("select distinct a.payment.id from CustomerCreditAllocation a where a.payment.id in :paymentIds")
    List<Long> findPaymentIdsWithAllocations(@Param("paymentIds") Collection<Long> paymentIds);

    /** When each sale last received a repayment: [saleId, latest allocation time]. */
    @Query("select a.sale.id, max(a.createdAt) from CustomerCreditAllocation a where a.sale.id in :saleIds group by a.sale.id")
    List<Object[]> findLastRepaymentAtBySaleIds(@Param("saleIds") Collection<Long> saleIds);
}
