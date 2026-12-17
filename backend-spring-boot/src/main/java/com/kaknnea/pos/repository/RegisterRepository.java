package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.Register;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface RegisterRepository extends JpaRepository<Register, Long> {
    List<Register> findByStoreIdOrderByCodeAsc(Long storeId);

    List<Register> findByStoreIdAndActiveTrueOrderByCodeAsc(Long storeId);

    List<Register> findAllByOrderByStoreIdAscCodeAsc();

    Optional<Register> findByStoreIdAndCodeIgnoreCase(Long storeId, String code);
}
