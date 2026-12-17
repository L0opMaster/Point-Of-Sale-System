package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.OrderAuditLog;
import java.time.Instant;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface OrderAuditLogRepository extends JpaRepository<OrderAuditLog, Long> {
    @Query("""
            select o from OrderAuditLog o
            where (:actorId is null or o.actor.id = :actorId)
              and (:from is null or o.createdAt >= :from)
              and (:to is null or o.createdAt < :to)
              and (:q = '' or lower(o.actorFullName) like lower(concat('%', :q, '%'))
                or lower(o.actorEmail) like lower(concat('%', :q, '%'))
                or lower(o.ticketNumber) like lower(concat('%', :q, '%')))
            """)
    Page<OrderAuditLog> search(
            @Param("actorId") Long actorId,
            @Param("from") Instant from,
            @Param("to") Instant to,
            @Param("q") String q,
            Pageable pageable);
}
