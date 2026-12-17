package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.UserStore;
import java.util.List;
import java.util.Optional;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;

public interface UserStoreRepository extends JpaRepository<UserStore, Long> {

    /** Read on every authorization decision, never cached, so a revocation applies to the very next request. */
    boolean existsByUserIdAndStoreIdAndActiveTrue(Long userId, Long storeId);

    Optional<UserStore> findByUserIdAndStoreId(Long userId, Long storeId);

    /** The ids of the stores the user holds an ACTIVE membership for (used to scope lists). Read on every request. */
    /** The ids of the users that hold an ACTIVE membership in any of {@code storeIds}. */
    @Query("select distinct us.user.id from UserStore us where us.active = true and us.store.id in :storeIds")
    List<Long> findActiveUserIdsByStoreIds(java.util.Collection<Long> storeIds);

    @Query("select us.store.id from UserStore us where us.user.id = :userId and us.active = true")
    List<Long> findActiveStoreIdsByUserId(Long userId);

    @Query("select us from UserStore us join fetch us.store where us.user.id = :userId and us.active = true order by us.store.name asc, us.store.id asc")
    List<UserStore> findActiveByUserIdWithStore(Long userId);

    @Query("select us from UserStore us join fetch us.store where us.user.id = :userId order by us.store.name asc, us.store.id asc")
    List<UserStore> findAllByUserIdWithStore(Long userId);
}
