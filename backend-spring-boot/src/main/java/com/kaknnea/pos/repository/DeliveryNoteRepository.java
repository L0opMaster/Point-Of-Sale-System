package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.DeliveryNote;
import jakarta.persistence.LockModeType;
import java.util.Collection;
import java.util.List;
import java.util.Optional;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface DeliveryNoteRepository extends JpaRepository<DeliveryNote, Long> {
    Optional<DeliveryNote> findTopByOrderByIdDesc();
    boolean existsBySaleIdAndStatusIn(Long saleId, Collection<String> statuses);
    boolean existsBySaleIdAndStatusInAndIdNot(Long saleId, Collection<String> statuses, Long id);

    /**
     * Store-scoped delivery note list with sale eager-fetched in one query, avoiding both unbounded
     * {@code findAll()} memory loads and N+1 {@code n.getSale()} queries.
     */
    @Query("select n from DeliveryNote n left join fetch n.sale s left join fetch s.store st "
            + "left join fetch s.table t left join fetch t.store tst "
            + "left join fetch s.shift sh left join fetch sh.store shst "
            + "left join fetch sh.register r left join fetch r.store rst "
            + "where :restrict = false "
            + "or coalesce(st.id, tst.id, shst.id, rst.id) in :storeIds "
            + "or (:includeUnassigned = true and coalesce(st.id, tst.id, shst.id, rst.id) is null)")
    List<DeliveryNote> findScoped(
            @Param("restrict") boolean restrict,
            @Param("storeIds") Collection<Long> storeIds,
            @Param("includeUnassigned") boolean includeUnassigned);

    /**
     * The note row, locked for the rest of the transaction, so two requests for the same note take turns and the second
     * one reads the status the first one wrote. Always taken AFTER the sale row lock (see
     * {@code DeliveryNoteService#updateStatus}), the order refund, void and payment use for the sale.
     */
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select n from DeliveryNote n where n.id = :id")
    Optional<DeliveryNote> findByIdForUpdate(@Param("id") Long id);
}
