package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.AuditLogDtos;
import com.kaknnea.pos.dto.PageResponse;
import com.kaknnea.pos.service.AuditService;
import jakarta.servlet.http.HttpServletRequest;
import java.time.Instant;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

/**
 * Two-tier Audit Log REST endpoints:
 * <ul>
 *   <li>{@code /api/platform/audit-logs/**} — {@code SUPER_ADMIN} ONLY (Always-ON, sees PLATFORM + CLIENT across all apps).</li>
 *   <li>{@code /api/audit-logs/**} — Client organizations (requires {@code AUDIT_LOGS} feature module enabled by SUPER_ADMIN
 *       + {@code PERM_AUDIT_LOGS_VIEW}, strictly filtered to {@code CLIENT} scope, {@code created_at >= enabled_since}, and caller stores).</li>
 * </ul>
 */
@RestController
public class AuditLogController {

    private final AuditService auditService;

    public AuditLogController(AuditService auditService) {
        this.auditService = auditService;
    }

    @GetMapping("/api/platform/audit-logs")
    @PreAuthorize("hasRole('SUPER_ADMIN')")
    public PageResponse<AuditLogDtos.AuditLogResponse> listPlatform(
            @RequestParam(required = false) String scope,
            @RequestParam(required = false) String httpMethod,
            @RequestParam(required = false) String sourceApp,
            @RequestParam(required = false) Long storeId,
            @RequestParam(required = false) String action,
            @RequestParam(required = false) String entity,
            @RequestParam(required = false) String q,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE_TIME) Instant from,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE_TIME) Instant to,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "25") int size) {
        return auditService.searchPlatform(scope, httpMethod, sourceApp, storeId, action, entity, q, from, to, page, size);
    }

    @GetMapping("/api/platform/audit-logs/summary")
    @PreAuthorize("hasRole('SUPER_ADMIN')")
    public AuditLogDtos.AuditSummaryResponse platformSummary() {
        return auditService.platformSummary();
    }

    @GetMapping("/api/audit-logs")
    @PreAuthorize("hasAuthority('PERM_AUDIT_LOGS_VIEW')")
    public PageResponse<AuditLogDtos.AuditLogResponse> listClient(
            @RequestParam(required = false) String httpMethod,
            @RequestParam(required = false) String sourceApp,
            @RequestParam(required = false) Long storeId,
            @RequestParam(required = false) String action,
            @RequestParam(required = false) String entity,
            @RequestParam(required = false) String q,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE_TIME) Instant from,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE_TIME) Instant to,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "25") int size) {
        return auditService.searchClient(httpMethod, sourceApp, storeId, action, entity, q, from, to, page, size);
    }

    /** Lightweight endpoint for POS Desktop to log paired BARCODE_SCANNER / CUSTOMER_SCREEN relay connect/disconnect events. */
    @PostMapping("/api/audit-logs/client-event")
    @PreAuthorize("isAuthenticated()")
    public AuditLogDtos.AuditLogResponse recordClientEvent(
            @RequestBody AuditLogDtos.ClientAuditEventRequest request,
            HttpServletRequest http) {
        return auditService.recordClientEvent(request, http.getRemoteAddr());
    }
}
