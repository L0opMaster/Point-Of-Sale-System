package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.DiningSession;
import com.kaknnea.pos.domain.OrderAuditLog;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.OrderAuditLogDtos;
import com.kaknnea.pos.repository.OrderAuditLogRepository;
import com.kaknnea.pos.util.DocumentNumberUtil;
import java.time.Instant;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * Append-only "who placed this order" log — see {@link OrderAuditLog}'s doc
 * comment for why this exists separately from {@code Sale#createdBy}.
 * {@link #record} is called once, at order-creation time, from both
 * {@code WaiterOrderService#submitOrder} and {@code SaleService#create} —
 * never from an edit/hold/void/pay path, so this stays a record of who
 * *placed* each order, not a general ticket activity log.
 */
@Service
public class OrderAuditLogService {
    public static final String SOURCE_WAITER_APP = "WAITER_APP";
    public static final String SOURCE_POS_APP = "POS_APP";

    private final OrderAuditLogRepository orderAuditLogRepository;

    public OrderAuditLogService(OrderAuditLogRepository orderAuditLogRepository) {
        this.orderAuditLogRepository = orderAuditLogRepository;
    }

    public void record(Sale sale, DiningSession diningSession, User actor, String source) {
        OrderAuditLog entry = new OrderAuditLog();
        entry.setSale(sale);
        entry.setDiningSession(diningSession);
        entry.setTicketNumber(diningSession == null ? null : DocumentNumberUtil.ticketNumber(diningSession));
        entry.setActor(actor);
        entry.setActorFullName(actor.getFullName());
        entry.setActorEmail(actor.getEmail());
        entry.setSource(source);
        orderAuditLogRepository.save(entry);
    }

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.security.StoreAccessService storeAccess;

    @Transactional(readOnly = true)
    public OrderAuditLogDtos.OrderAuditLogPageResponse search(Long actorId, Instant from, Instant to, String q,
            Pageable pageable) {
        return search(actorId, null, from, to, q, pageable);
    }

    @Transactional(readOnly = true)
    public OrderAuditLogDtos.OrderAuditLogPageResponse search(Long actorId, Long storeId, Instant from, Instant to, String q,
            Pageable pageable) {
        Long effectiveStoreId = storeId;
        java.util.Set<Long> multiStoreFilter = null;
        if (storeAccess != null) {
            if (effectiveStoreId != null) {
                if (!storeAccess.hasAllStoresAccess()) {
                    storeAccess.requireStoreAccess(effectiveStoreId);
                }
            } else if (!storeAccess.hasAllStoresAccess()) {
                var permitted = storeAccess.permittedStoreIds();
                if (permitted.size() == 1) {
                    effectiveStoreId = permitted.iterator().next();
                } else if (permitted.isEmpty()) {
                    OrderAuditLogDtos.OrderAuditLogPageResponse empty = new OrderAuditLogDtos.OrderAuditLogPageResponse();
                    empty.setEntries(Page.empty(pageable));
                    return empty;
                } else {
                    multiStoreFilter = permitted;
                }
            }
        }
        String query = q == null ? "" : q.trim();
        Page<OrderAuditLog> page = multiStoreFilter != null
                ? orderAuditLogRepository.searchInStores(actorId, multiStoreFilter, from, to, query, pageable)
                : orderAuditLogRepository.search(actorId, effectiveStoreId, from, to, query, pageable);
        OrderAuditLogDtos.OrderAuditLogPageResponse response = new OrderAuditLogDtos.OrderAuditLogPageResponse();
        response.setEntries(page.map(this::toEntry));
        return response;
    }

    private OrderAuditLogDtos.OrderAuditLogEntry toEntry(OrderAuditLog log) {
        OrderAuditLogDtos.OrderAuditLogEntry dto = new OrderAuditLogDtos.OrderAuditLogEntry();
        dto.setId(log.getId());
        dto.setSaleId(log.getSale().getId());
        dto.setSaleNumber(log.getSale().getSaleNumber());
        dto.setTicketNumber(log.getTicketNumber());
        dto.setTableNumber(log.getSale().getTable() == null ? null : log.getSale().getTable().getTableNumber());
        dto.setActorFullName(log.getActorFullName());
        dto.setActorEmail(log.getActorEmail());
        dto.setSource(log.getSource());
        dto.setCreatedAt(log.getCreatedAt());
        return dto;
    }
}
