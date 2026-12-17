package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.EodSnapshot;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;

import java.time.LocalDate;
import java.util.Optional;

@Repository
public interface EodSnapshotRepository extends JpaRepository<EodSnapshot, Long> {

    /** The company-wide snapshot of a day (no store: the company total, or one made before stores had their own). */
    Optional<EodSnapshot> findByEodDateAndStoreIsNull(LocalDate eodDate);

    Optional<EodSnapshot> findByEodDateAndStoreId(LocalDate eodDate, Long storeId);

    @Query("SELECT e FROM EodSnapshot e WHERE e.eodDate = :date AND e.status = 'COMPLETED' AND e.store.id = :storeId")
    Optional<EodSnapshot> findCompletedByDateAndStore(@Param("date") LocalDate date, @Param("storeId") Long storeId);

    @Query("SELECT e FROM EodSnapshot e WHERE e.eodDate = :date AND e.status = 'COMPLETED' AND e.store IS NULL")
    Optional<EodSnapshot> findCompletedCompanyByDate(@Param("date") LocalDate date);

    @Query("SELECT e FROM EodSnapshot e WHERE e.eodDate = :date AND e.status = 'COMPLETED'")
    Optional<EodSnapshot> findCompletedByDate(@Param("date") LocalDate date);

    @Query("SELECT e FROM EodSnapshot e WHERE e.status = 'COMPLETED' ORDER BY e.eodDate DESC")
    Optional<EodSnapshot> findLatestCompleted();
}