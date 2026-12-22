package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.OrderAuditLogDtos;
import com.kaknnea.pos.service.OrderAuditLogService;
import java.time.Instant;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Sort;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

/**
 * "Who placed this order" audit log — see {@code OrderAuditLogService}'s
 * doc comment. Owner/manager-only: it's an accountability view over staff
 * activity, not a general POS operation.
 */
@RestController
@RequestMapping("/api/pos/order-audit-log")
public class OrderAuditLogController {
    private final OrderAuditLogService orderAuditLogService;

    public OrderAuditLogController(OrderAuditLogService orderAuditLogService) {
        this.orderAuditLogService = orderAuditLogService;
    }

    @GetMapping
    @PreAuthorize("hasAnyAuthority('PERM_POS_ORDER_AUDIT_VIEW', 'PERM_ORDER_AUDIT_VIEW')")
    public OrderAuditLogDtos.OrderAuditLogPageResponse search(
            @RequestParam(required = false) Long actorId,
            @RequestParam(required = false) Long storeId,
            @RequestParam(required = false) Instant from,
            @RequestParam(required = false) Instant to,
            @RequestParam(required = false) String q,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return orderAuditLogService.search(actorId, storeId, from, to, q,
                PageRequest.of(page, size, Sort.by(Sort.Direction.DESC, "createdAt")));
    }
}
