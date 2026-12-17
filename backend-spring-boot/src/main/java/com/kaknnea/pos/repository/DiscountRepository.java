package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.Discount;
import java.util.List;
import org.springframework.data.jpa.repository.JpaRepository;

public interface DiscountRepository extends JpaRepository<Discount, Long> {
    List<Discount> findAllByOrderByNameEnAsc();
}
