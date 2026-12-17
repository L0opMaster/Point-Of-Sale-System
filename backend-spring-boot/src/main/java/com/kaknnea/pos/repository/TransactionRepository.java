package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.Transaction;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Optional;

@Repository
public interface TransactionRepository extends JpaRepository<Transaction, Long> {

    List<Transaction> findByPaymentId(Long paymentId);

    Optional<Transaction> findByGatewayTransactionId(String gatewayTransactionId);

    List<Transaction> findByTransactionType(Transaction.TransactionType transactionType);

    List<Transaction> findByStatus(Transaction.TransactionStatus status);

    @Query("SELECT t FROM Transaction t WHERE t.payment.id = :paymentId AND t.transactionType = :transactionType ORDER BY t.transactionDate DESC")
    List<Transaction> findPaymentTransactionsByType(Long paymentId, Transaction.TransactionType transactionType);

    @Query("SELECT t FROM Transaction t WHERE t.status = :status AND t.transactionDate >= :startDate AND t.transactionDate <= :endDate")
    List<Transaction> findByStatusAndDateRange(Transaction.TransactionStatus status, LocalDateTime startDate,
            LocalDateTime endDate);

    @Query("SELECT t FROM Transaction t WHERE t.payment.id = :paymentId ORDER BY t.transactionDate DESC")
    List<Transaction> findPaymentTransactionHistory(Long paymentId);

    long countByStatus(Transaction.TransactionStatus status);

    @Query("SELECT COUNT(t) FROM Transaction t WHERE t.status = :status AND t.transactionDate >= :startDate AND t.transactionDate <= :endDate")
    long countByStatusAndDateRange(Transaction.TransactionStatus status, LocalDateTime startDate,
            LocalDateTime endDate);

    /** What has already been refunded against a payment: the sum of its successful REFUND transactions. */
    @Query("select coalesce(sum(t.amount), 0) from Transaction t where t.payment.id = :paymentId"
            + " and t.transactionType = :type and t.status = :status")
    java.math.BigDecimal sumAmountByPaymentAndTypeAndStatus(@Param("paymentId") Long paymentId,
            @Param("type") Transaction.TransactionType type, @Param("status") Transaction.TransactionStatus status);

    default java.math.BigDecimal sumSuccessfulRefunds(Long paymentId) {
        return sumAmountByPaymentAndTypeAndStatus(paymentId, Transaction.TransactionType.REFUND,
                Transaction.TransactionStatus.SUCCESS);
    }
}
