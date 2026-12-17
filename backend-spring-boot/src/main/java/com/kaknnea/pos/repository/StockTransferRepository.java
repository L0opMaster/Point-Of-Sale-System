package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.StockTransfer;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.Collection;
import java.util.List;
import java.util.Optional;

public interface StockTransferRepository extends JpaRepository<StockTransfer, Long> {
    /** Replaces unbounded findAll() in list(). Returns the 200 most recent transfers. */
    List<StockTransfer> findTop200ByOrderByIdDesc();

    /** The 200 most recent transfers whose source OR destination is one of the given stores. */
    List<StockTransfer> findTop200ByFromStoreIdInOrToStoreIdInOrderByIdDesc(
            Collection<Long> fromStoreIds, Collection<Long> toStoreIds);

    /** Row lock on the transfer for complete / cancel. Plain query on purpose (see ProductionOrderRepository). */
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select t from StockTransfer t where t.id = :id")
    Optional<StockTransfer> findByIdForUpdate(@Param("id") Long id);

    /** The SOURCE store as a scalar - authorizes without loading the transfer before it is locked. */
    @Query("select t.fromStore.id from StockTransfer t where t.id = :id")
    Optional<Long> findFromStoreIdById(@Param("id") Long id);

    @Query("""
            select transfer.status, line.quantity, concat('Transfer #', transfer.id), transfer.createdAt
            from StockTransfer transfer
            join transfer.lines line
            where line.product.id = :productId
            order by transfer.createdAt desc, transfer.id desc
            """)
    List<Object[]> findProductHistoryRows(Long productId);
}
