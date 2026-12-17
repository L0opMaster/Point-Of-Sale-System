package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.InventorySnapshot;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import jakarta.persistence.LockModeType;

import java.time.LocalDate;
import java.util.List;

public interface InventorySnapshotRepository extends JpaRepository<InventorySnapshot, Long> {
    @EntityGraph(attributePaths = {"product", "store", "countedBy", "postedBy"})
    List<InventorySnapshot> findAllBySnapshotDateAndStoreIdOrderByProduct_NameEnAsc(LocalDate snapshotDate, Long storeId);

    @Override
    @EntityGraph(attributePaths = {"product", "store"})
    java.util.Optional<InventorySnapshot> findById(Long id);

    @EntityGraph(attributePaths = {"product", "store"})
    List<InventorySnapshot> findTop500ByOrderByCreatedAtDesc();

    @EntityGraph(attributePaths = {"product", "store"})
    List<InventorySnapshot> findTop500BySnapshotDateBetweenOrderByCreatedAtDesc(LocalDate from, LocalDate to);

    @Query("""
            select snapshot.countStatus, snapshot.varianceQuantity, snapshot.notes, snapshot.postedAt
            from InventorySnapshot snapshot
            where snapshot.product.id = :productId
              and snapshot.postedAt is not null
            order by snapshot.postedAt desc, snapshot.id desc
            """)
    List<Object[]> findProductHistoryRows(Long productId);

    /**
     * Row lock on one count line, with no join fetch: a locking SELECT locks every joined table's rows, and the
     * product / store rows must not be locked here (the lock order is Product -> StockItem -> StockMovement).
     */
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select s from InventorySnapshot s where s.id = :id")
    java.util.Optional<InventorySnapshot> findByIdForUpdate(@Param("id") Long id);

    /** Row lock on every count line of a store and date, in id order; see {@link #findByIdForUpdate}. */
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select s from InventorySnapshot s where s.snapshotDate = :date and s.store.id = :storeId order by s.id")
    List<InventorySnapshot> findAllBySnapshotDateAndStoreIdForUpdate(@Param("date") LocalDate date, @Param("storeId") Long storeId);

    boolean existsBySnapshotDateAndStoreId(LocalDate snapshotDate, Long storeId);

    boolean existsByProductId(Long productId);
}
