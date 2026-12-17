package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.Position;
import java.util.List;
import java.util.Optional;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;

public interface PositionRepository extends JpaRepository<Position, Long> {
    @EntityGraph(attributePaths = "department")
    List<Position> findAllByActiveTrueOrderByTitleAsc();

    @EntityGraph(attributePaths = "department")
    List<Position> findAllByOrderByTitleAsc();

    Optional<Position> findByTitleIgnoreCase(String title);
}
