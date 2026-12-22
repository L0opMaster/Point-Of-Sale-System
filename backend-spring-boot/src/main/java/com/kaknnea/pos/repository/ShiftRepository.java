package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.Shift;
import java.time.Instant;
import java.util.List;
import java.util.Optional;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface ShiftRepository extends JpaRepository<Shift, Long> {
    Optional<Shift> findFirstByOpenedByIdAndStatusOrderByOpenedAtDesc(Long openedById, String status);
    Optional<Shift> findByClientRef(String clientRef);
    /** Every shift of one status for a cashier (a cashier may run one shift per register). */
    List<Shift> findByOpenedByIdAndStatus(Long openedById, String status);

    /** The active (OPEN / PENDING_APPROVAL) shifts of a register - at most one, guaranteed by the database. */
    List<Shift> findByRegisterIdAndStatusIn(Long registerId, java.util.Collection<String> statuses);

    boolean existsByRegisterId(Long registerId);

    /**
     * Loads a shift and takes its row lock (SELECT ... FOR UPDATE). Close, approve and reject all start here, so a
     * cashier's close and a manager's decision on the same shift take turns instead of interleaving.
     */
    @org.springframework.data.jpa.repository.Lock(jakarta.persistence.LockModeType.PESSIMISTIC_WRITE)
    @org.springframework.data.jpa.repository.Query("select s from Shift s where s.id = :id")
    Optional<Shift> findByIdForUpdate(@org.springframework.data.repository.query.Param("id") Long id);

    /**
     * The shift's CURRENT status read under a row lock, bypassing any copy already loaded in this transaction.
     * Drawer movements check this, so a payment cannot slip in while a close is deciding the shift's fate.
     */
    @org.springframework.data.jpa.repository.Query(value = "select status from shifts where id = :id for update", nativeQuery = true)
    String lockStatusById(@org.springframework.data.repository.query.Param("id") Long id);

    @EntityGraph(attributePaths = {"openedBy", "closedBy", "store", "register"})
    List<Shift> findByStatusOrderByClosedAtAscIdAsc(String status);

    Optional<Shift> findFirstByOpenedByIdAndStoreIdAndStatusOrderByOpenedAtDesc(Long openedById, Long storeId, String status);

    @EntityGraph(attributePaths = {"openedBy", "store"})
    List<Shift> findByOpenedAtGreaterThanEqualAndOpenedAtLessThanOrderByOpenedAtAsc(Instant start, Instant end);

    @EntityGraph(attributePaths = {"openedBy", "store"})
    @Query("""
            select s from Shift s
            where s.closedAt >= :start
              and s.closedAt < :end
              and s.variance is not null
              and s.variance <> 0
            order by s.closedAt desc
            """)
    List<Shift> findCashAdjustmentShifts(Instant start, Instant end);

    /**
     * Daily Report: the shifts to list for [start, end) as scalar rows - never the Shift or User entities, so no roles are
     * loaded and no per-opener query is issued. A shift is a candidate when it had financial activity ([ids]), opened or
     * closed in the range, was approved on or after the start (it may have been COUNTED in the range), or is waiting for
     * approval (its count time lives in the snapshot, so the caller decides). Columns: id, status, openerId, openerName,
     * openedAt, closedAt, approvedAt, openingCash, closingCash, expectedCash, variance, registerId, registerCode,
     * registerName, registerStoreId, registerStoreName, shiftStoreId, shiftStoreName, pendingSnapshot (only for
     * PENDING_APPROVAL shifts, otherwise empty).
     */
    @Query("""
            select s.id, s.status, ob.id, ob.fullName, s.openedAt, s.closedAt, s.approvedAt, s.openingCash, s.closingCash,
                   s.expectedCash, s.variance, r.id, r.code, r.name, rs.id, rs.name, ss.id, ss.name,
                   case when s.status = 'PENDING_APPROVAL' then s.pendingZFigures else '' end
            from Shift s
            left join s.openedBy ob left join s.register r left join r.store rs left join s.store ss
            where s.id in :ids
               or (s.openedAt >= :start and s.openedAt < :end)
               or (s.closedAt >= :start and s.closedAt < :end)
               or (s.approvedAt >= :start and s.openedAt < :end)
               or (s.status = 'PENDING_APPROVAL' and s.openedAt < :end)
            """)
    List<Object[]> dailyShiftRows(@Param("ids") java.util.Collection<Long> ids, @Param("start") Instant start,
            @Param("end") Instant end);

    /** Store-scoped shift list with store/register/users fetched in one query, avoiding unbounded findAll() + N+1 loads. */
    @Query("select s from Shift s left join fetch s.store st left join fetch s.register r left join fetch r.store rst "
            + "left join fetch s.openedBy left join fetch s.closedBy "
            + "where :restrict = false "
            + "or coalesce(st.id, rst.id) in :storeIds "
            + "or (:includeUnassigned = true and coalesce(st.id, rst.id) is null)")
    List<Shift> findScoped(
            @Param("restrict") boolean restrict,
            @Param("storeIds") java.util.Collection<Long> storeIds,
            @Param("includeUnassigned") boolean includeUnassigned);
}
