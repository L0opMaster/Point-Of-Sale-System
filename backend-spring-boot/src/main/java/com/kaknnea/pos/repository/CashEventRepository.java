package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.CashEvent;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.math.BigDecimal;
import java.util.List;

public interface CashEventRepository extends JpaRepository<CashEvent, Long> {
    List<CashEvent> findByShiftIdOrderByCreatedAtDesc(Long shiftId);

    /** One page of a shift's events; the caller supplies the sort (see CashEventService#listByShift). */
    Page<CashEvent> findByShiftId(Long shiftId, Pageable pageable);

    @Query("select coalesce(sum(c.amount),0) from CashEvent c where c.shift.id = :shiftId and c.type in :types")
    BigDecimal sumByShiftIdAndTypes(@Param("shiftId") Long shiftId, @Param("types") List<String> types);

    /**
     * Daily Report cash movement: the drawer-moving ledger events dated in [start, end), by shift and type
     * (shiftId, type, signed amount, count). cash_events.shift_id is NOT NULL, so unlike sales and payments there is
     * no unassigned cash. OPEN_SHIFT / CLOSE_SHIFT / OPEN_DRAWER are not in {@code types}: they are not movements.
     */
    @Query("""
            select c.shift.id, c.type, coalesce(sum(c.amount), 0), count(c) from CashEvent c
            where c.createdAt >= :start and c.createdAt < :end and c.type in :types
            group by c.shift.id, c.type
            """)
    List<Object[]> dailyMovementByShiftType(@Param("start") java.time.Instant start, @Param("end") java.time.Instant end,
            @Param("types") List<String> types);

    /** All-time sum of the drawer-moving ledger events of each shift in [shiftIds] (shiftId, signed sum) - one query for many shifts. */
    @Query("""
            select c.shift.id, coalesce(sum(c.amount), 0) from CashEvent c
            where c.shift.id in :shiftIds and c.type in :types
            group by c.shift.id
            """)
    List<Object[]> sumByShiftsAndTypes(@Param("shiftIds") java.util.Collection<Long> shiftIds, @Param("types") List<String> types);
}
