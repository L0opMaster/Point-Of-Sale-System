package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.DailyPurchase;
import java.time.LocalDate;
import java.util.List;
import org.springframework.data.jpa.repository.JpaRepository;

public interface DailyPurchaseRepository extends JpaRepository<DailyPurchase, Long> {

    List<DailyPurchase> findByActiveTrueAndPurchaseDateBetweenOrderByPurchaseDateDescIdDesc(
            LocalDate from, LocalDate to);
}
