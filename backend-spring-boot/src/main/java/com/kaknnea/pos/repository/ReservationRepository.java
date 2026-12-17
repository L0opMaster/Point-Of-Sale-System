package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.Reservation;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDate;
import java.util.List;
import java.util.Set;

public interface ReservationRepository extends JpaRepository<Reservation, Long> {

    /** Active (non-terminal-status) reservations for a table on a date — used for conflict detection. */
    @Query("""
            select r from Reservation r
            where r.table.id = :tableId
              and r.reservationDate = :date
              and r.status in :activeStatuses
            """)
    List<Reservation> findActiveByTableAndDate(@Param("tableId") Long tableId,
            @Param("date") LocalDate date,
            @Param("activeStatuses") Set<String> activeStatuses);

    @Query("""
            select r from Reservation r
            where (:status is null or r.status = :status)
              and (:dateFrom is null or r.reservationDate >= :dateFrom)
              and (:dateTo is null or r.reservationDate <= :dateTo)
              and (:search is null
                   or lower(r.customerName) like :search
                   or r.customerPhone like :search)
            order by r.reservationDate asc, r.reservationTime asc
            """)
    List<Reservation> search(@Param("status") String status,
            @Param("dateFrom") LocalDate dateFrom,
            @Param("dateTo") LocalDate dateTo,
            @Param("search") String search);
}
