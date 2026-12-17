package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.SaleCreditReturn;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.Repository;
import org.springframework.data.repository.query.Param;

import java.time.Instant;
import java.util.List;

/** Append-only like the Z Report repository: a credit return can be recorded and read, never edited or deleted. */
public interface SaleCreditReturnRepository extends Repository<SaleCreditReturn, Long> {

    SaleCreditReturn save(SaleCreditReturn event);

    List<SaleCreditReturn> findBySaleIdOrderByIdAsc(Long saleId);

    /**
     * Daily Report: the returns dated in [start, end), one row per processing shift (null shift = unassigned):
     * shiftId, source, count, returnedAmount, returnedTax, cashRefunded (one row per shift and recording source).
     */
    @Query("""
            select r.shift.id, r.source, count(r), coalesce(sum(r.returnedAmount), 0), coalesce(sum(r.returnedTax), 0),
                   coalesce(sum(r.cashRefunded), 0)
            from SaleCreditReturn r
            where r.createdAt >= :start and r.createdAt < :end
            group by r.shift.id, r.source
            """)
    List<Object[]> dailyByShift(@Param("start") Instant start, @Param("end") Instant end);
}
