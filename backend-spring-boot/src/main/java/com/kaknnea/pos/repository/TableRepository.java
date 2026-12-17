package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.RestaurantTable;
import jakarta.persistence.LockModeType;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface TableRepository extends JpaRepository<RestaurantTable, Long> {

    /** Every table with this number (numbers are unique per store, so several stores may each have one). */
    List<RestaurantTable> findAllByTableNumberOrderByIdAsc(String tableNumber);

    /**
     * The table with this number when there is exactly ONE; with none or several (two stores each have a table "1") the answer is empty -
     * a number alone no longer names a table, and nothing is guessed. Callers that know the store use {@link #findByStore_IdAndTableNumber}.
     */
    default Optional<RestaurantTable> findByTableNumber(String tableNumber) {
        List<RestaurantTable> all = findAllByTableNumberOrderByIdAsc(tableNumber);
        return all.size() == 1 ? Optional.of(all.get(0)) : Optional.empty();
    }

    List<RestaurantTable> findByStore_IdAndTableNumber(Long storeId, String tableNumber);

    @Query("select t from RestaurantTable t where t.store is null and t.tableNumber = :number")
    List<RestaurantTable> findUnassignedByTableNumber(@Param("number") String number);

    @Query("select t from RestaurantTable t where t.store is null order by t.tableNumber")
    List<RestaurantTable> findUnassigned();

    /**
     * Same convention as {@code SaleRepository#findByIdForUpdate} — locks
     * this table's row for the rest of the caller's transaction so two
     * concurrent requests for the same table (e.g. two waiter submissions,
     * or a submission racing a payment) serialize instead of both reading a
     * stale state. See {@code DiningSessionService#getOrOpenActiveSession}
     * for why this is needed: without it, two concurrent callers could each
     * find no OPEN session and both create one for the same table.
     */
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select t from RestaurantTable t where t.id = :id")
    Optional<RestaurantTable> findByIdForUpdate(@Param("id") Long id);

    Optional<RestaurantTable> findByQrToken(String qrToken);

    boolean existsByQrToken(String qrToken);

    Page<RestaurantTable> findByStatus(String status, Pageable pageable);

    Page<RestaurantTable> findBySection(String section, Pageable pageable);

    Page<RestaurantTable> findByIsActiveTrue(Pageable pageable);

    /**
     * The paged table search with its filters AND the store scope in one query, so page counts and totals are those of the rows the caller
     * may see (see {@code StoreScopeGuard.QueryScope}): {@code restrict} false = every store, {@code storeIds} never empty,
     * {@code includeUnassigned} = tables with no store. A null filter means "no filter".
     */
    @Query("""
            select t from RestaurantTable t
            where (:status is null or t.status = :status)
              and (:section is null or t.section = :section)
              and (:active is null or t.isActive = :active)
              and (:pattern is null or lower(t.tableNumber) like :pattern or lower(t.displayName) like :pattern)
              and ((:restrict = false and (:includeUnassigned = true or t.store is not null))
                   or (:restrict = true and ((t.store is not null and t.store.id in :storeIds)
                                             or (:includeUnassigned = true and t.store is null))))
            """)
    Page<RestaurantTable> searchScoped(@Param("status") String status, @Param("section") String section, @Param("active") Boolean active,
            @Param("pattern") String pattern, @Param("restrict") boolean restrict, @Param("storeIds") java.util.Collection<Long> storeIds,
            @Param("includeUnassigned") boolean includeUnassigned, Pageable pageable);

    @Query("SELECT t FROM RestaurantTable t WHERE t.isActive = true AND t.status = :status ORDER BY t.tableNumber")
    List<RestaurantTable> findActiveByStatus(@Param("status") String status);

    @Query("SELECT t FROM RestaurantTable t WHERE t.isActive = true ORDER BY t.tableNumber")
    List<RestaurantTable> findAllActive();

    long countByIsActive(boolean isActive);

    long countByStatusAndIsActive(String status, boolean isActive);

    long countByStatus(String status);
}
