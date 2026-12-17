package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.Device;
import java.util.Optional;
import org.springframework.data.jpa.repository.JpaRepository;

public interface DeviceRepository extends JpaRepository<Device, Long> {
    @org.springframework.data.jpa.repository.EntityGraph(attributePaths = {"store", "register", "register.store"})
    Optional<Device> findByTerminalId(String terminalId);

    Optional<Device> findByRegisterId(Long registerId);

    java.util.List<Device> findAllByOrderByIdAsc();

    /** Every device bound to a register of this store. */
    java.util.List<Device> findByRegisterStoreIdOrderByIdAsc(Long storeId);

    /**
     * Every device whose store is one of these: the store of its register while it holds one, else the store assigned to the device itself.
     * A device with neither belongs to no store and is not returned.
     */
    @org.springframework.data.jpa.repository.Query("select d from Device d left join d.register r "
            + "where (r.id is not null and r.store.id in :storeIds) or (r.id is null and d.store.id in :storeIds) order by d.id asc")
    java.util.List<Device> findByEffectiveStoreIdIn(@org.springframework.data.repository.query.Param("storeIds") java.util.Collection<Long> storeIds);
}
