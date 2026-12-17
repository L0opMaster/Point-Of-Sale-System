package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.ShiftZReport;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.Repository;
import org.springframework.data.repository.query.Param;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;
import java.util.Optional;

/**
 * Deliberately NOT a JpaRepository: a finalized Z Report can be created and read, never updated or deleted, so this
 * repository exposes only {@code save} (used once, by the finalizing transaction) and reads.
 */
public interface ShiftZReportRepository extends Repository<ShiftZReport, Long> {

    ShiftZReport save(ShiftZReport report);

    Optional<ShiftZReport> findByShiftId(Long shiftId);

    boolean existsByShiftId(Long shiftId);

    /**
     * One row of the "which Z Reports can I open" list. Read from the columns of the report and its shift only - the
     * stored snapshot JSON is never loaded for a listing.
     */
    interface ListRow {
        Long getShiftId();
        String getReportNumber();
        Instant getFinalizedAt();
        String getStoreName();
        String getRegisterCode();
        String getRegisterName();
        Long getOpenedById();
        String getOpenedByName();
        Instant getOpenedAt();
        Instant getClosedAt();
        BigDecimal getClosingCash();
        BigDecimal getVariance();
    }

    String LIST_SELECT = """
            select s.id as shiftId, z.reportNumber as reportNumber, z.finalizedAt as finalizedAt,
                   st.name as storeName, r.code as registerCode, r.name as registerName,
                   u.id as openedById, u.fullName as openedByName, s.openedAt as openedAt, s.closedAt as closedAt,
                   s.closingCash as closingCash, s.variance as variance
            from ShiftZReport z join z.shift s left join s.openedBy u left join s.store st left join s.register r
            """;

    /** A store scope in the query (see StoreScopeGuard.QueryScope): the shift's store, else its register's. */
    String STORE_SCOPE = """
               (:restrict = false
                or coalesce(s.store.id, r.store.id) in :storeIds
                or (:includeUnassigned = true and coalesce(s.store.id, r.store.id) is null))
            """;

    /** Every finalized report, newest first - only for callers who may read any shift's report. */
    @Query(LIST_SELECT + " where " + STORE_SCOPE + " order by z.finalizedAt desc, z.id desc")
    List<ListRow> findAllListed(@Param("restrict") boolean restrict, @Param("storeIds") java.util.Collection<Long> storeIds,
            @Param("includeUnassigned") boolean includeUnassigned, Pageable page);

    /** Only the reports of shifts this user opened. */
    @Query(LIST_SELECT + " where u.id = :userId and " + STORE_SCOPE + " order by z.finalizedAt desc, z.id desc")
    List<ListRow> findListedByOpenedBy(@Param("userId") Long userId, @Param("restrict") boolean restrict,
            @Param("storeIds") java.util.Collection<Long> storeIds, @Param("includeUnassigned") boolean includeUnassigned, Pageable page);

    /**
     * The Z Reports of one store finalized in [from, to): (shiftId, reportNumber, snapshotJson, finalizedAt). A shift's store is its own,
     * else its register's.
     */
    @Query("""
            select z.shift.id, z.reportNumber, z.snapshotJson, z.finalizedAt
            from ShiftZReport z join z.shift s left join s.register r
            where z.finalizedAt >= :from and z.finalizedAt < :to and coalesce(s.store.id, r.store.id) = :storeId
            order by z.finalizedAt asc, z.id asc
            """)
    List<Object[]> finalizedInForStore(@Param("from") Instant from, @Param("to") Instant to, @Param("storeId") Long storeId);

    /** Daily Report: (shiftId, reportNumber, snapshotJson) of the finalized shifts in [shiftIds] - read only, one query. */
    @Query("select z.shift.id, z.reportNumber, z.snapshotJson from ShiftZReport z where z.shift.id in :shiftIds")
    List<Object[]> snapshotsForShifts(@Param("shiftIds") java.util.Collection<Long> shiftIds);
}
