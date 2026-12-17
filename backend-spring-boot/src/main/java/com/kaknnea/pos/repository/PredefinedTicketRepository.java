package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.PredefinedTicket;
import java.util.List;
import org.springframework.data.jpa.repository.JpaRepository;

public interface PredefinedTicketRepository extends JpaRepository<PredefinedTicket, Long> {
    List<PredefinedTicket> findByStore_IdAndActiveTrueOrderBySortOrderAscIdAsc(Long storeId);

    List<PredefinedTicket> findByStore_IdAndTerminalIdAndActiveTrueOrderBySortOrderAscIdAsc(Long storeId,
            String terminalId);

    /** Every active slot, for the callers who may see all stores. */
    List<PredefinedTicket> findByActiveTrueOrderBySortOrderAscIdAsc();
}
