package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.KitchenTicket;
import org.springframework.data.domain.Pageable;
import org.springframework.data.domain.Slice;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.Collection;
import java.util.List;
import java.util.Optional;

public interface KitchenTicketRepository extends JpaRepository<KitchenTicket, Long> {

    boolean existsBySaleId(Long saleId);

    Optional<KitchenTicket> findBySaleId(Long saleId);

    /** Feeds the waiter app's ticket list (grouped/filtered by status) — see KitchenTicketService#list. */
    List<KitchenTicket> findByStatusInOrderByCreatedAtAsc(Collection<String> statuses);

    /**
     * One page of the same list, in the order a waiter needs it: tickets
     * still in play (WAITING/COOKING/FINISHED) first, oldest first — the one
     * that has waited longest on top — then delivered ones (CUSTOMER_RECEIVED)
     * newest first. Delivered tickets pile up without bound, so without this
     * split a long-finished order would sit ahead of a table still waiting.
     * {@code id} breaks ties so a page boundary never repeats or skips a row.
     * A {@code Slice}: the app only asks "is there another page", so no COUNT.
     */
    @Query("""
            select kt from KitchenTicket kt
            where kt.status in :statuses
            order by case when kt.status = 'CUSTOMER_RECEIVED' then 1 else 0 end asc,
                     case when kt.status = 'CUSTOMER_RECEIVED' then kt.createdAt end desc,
                     case when kt.status = 'CUSTOMER_RECEIVED' then kt.id end desc,
                     kt.createdAt asc,
                     kt.id asc
            """)
    Slice<KitchenTicket> findPageByStatusIn(@Param("statuses") Collection<String> statuses, Pageable pageable);

    /**
     * {@link #findByStatusInOrderByCreatedAtAsc} narrowed to a store scope IN THE QUERY (see {@code StoreScopeGuard.QueryScope}):
     * a ticket's store is its order's store, else its table's, else its shift's (or that shift's register's). {@code restrict}
     * false = every store; {@code storeIds} is never empty; {@code includeUnassigned} = tickets whose store is unknown.
     */
    @Query("""
            select kt from KitchenTicket kt
              join kt.sale s left join s.table tb left join s.shift sh left join sh.register shr
            where kt.status in :statuses
              and ((:restrict = false and (:includeUnassigned = true or coalesce(s.store.id, tb.store.id, sh.store.id, shr.store.id) is not null))
                   or (:restrict = true and ((coalesce(s.store.id, tb.store.id, sh.store.id, shr.store.id) is not null and coalesce(s.store.id, tb.store.id, sh.store.id, shr.store.id) in :storeIds)
                                             or (:includeUnassigned = true and coalesce(s.store.id, tb.store.id, sh.store.id, shr.store.id) is null))))
            order by kt.createdAt asc, kt.id asc
            """)
    List<KitchenTicket> findScopedByStatusIn(@Param("statuses") Collection<String> statuses, @Param("restrict") boolean restrict,
            @Param("storeIds") Collection<Long> storeIds, @Param("includeUnassigned") boolean includeUnassigned);

    /** {@link #findPageByStatusIn} (same order) narrowed to a store scope in the query, so a page is a full page of the caller's store. */
    @Query("""
            select kt from KitchenTicket kt
              join kt.sale s left join s.table tb left join s.shift sh left join sh.register shr
            where kt.status in :statuses
              and ((:restrict = false and (:includeUnassigned = true or coalesce(s.store.id, tb.store.id, sh.store.id, shr.store.id) is not null))
                   or (:restrict = true and ((coalesce(s.store.id, tb.store.id, sh.store.id, shr.store.id) is not null and coalesce(s.store.id, tb.store.id, sh.store.id, shr.store.id) in :storeIds)
                                             or (:includeUnassigned = true and coalesce(s.store.id, tb.store.id, sh.store.id, shr.store.id) is null))))
            order by case when kt.status = 'CUSTOMER_RECEIVED' then 1 else 0 end asc,
                     case when kt.status = 'CUSTOMER_RECEIVED' then kt.createdAt end desc,
                     case when kt.status = 'CUSTOMER_RECEIVED' then kt.id end desc,
                     kt.createdAt asc,
                     kt.id asc
            """)
    Slice<KitchenTicket> findScopedPageByStatusIn(@Param("statuses") Collection<String> statuses, @Param("restrict") boolean restrict,
            @Param("storeIds") Collection<Long> storeIds, @Param("includeUnassigned") boolean includeUnassigned, Pageable pageable);
}
