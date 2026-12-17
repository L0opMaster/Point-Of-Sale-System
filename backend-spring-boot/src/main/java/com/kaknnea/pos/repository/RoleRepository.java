package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.Role;
import java.util.List;
import java.util.Optional;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;

public interface RoleRepository extends JpaRepository<Role, Long> {
    @EntityGraph(attributePaths = {"permissions"})
    Optional<Role> findByName(String name);

    @Override
    @EntityGraph(attributePaths = {"permissions"})
    List<Role> findAll();

    @Override
    @EntityGraph(attributePaths = {"permissions"})
    Optional<Role> findById(Long id);
}
