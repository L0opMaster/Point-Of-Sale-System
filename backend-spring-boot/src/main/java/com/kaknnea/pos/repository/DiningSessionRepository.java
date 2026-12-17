package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.DiningSession;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface DiningSessionRepository extends JpaRepository<DiningSession, Long> {

    /** A table has at most one OPEN session at a time; "first ... desc" is a defensive tie-breaker, not a real multiplicity. */
    Optional<DiningSession> findFirstByTableIdAndStatusOrderByIdDesc(Long tableId, String status);

    /** Every currently-open session across every table — the candidate pool for the multi-table bill picker. */
    List<DiningSession> findByStatusOrderByIdAsc(String status);
}
