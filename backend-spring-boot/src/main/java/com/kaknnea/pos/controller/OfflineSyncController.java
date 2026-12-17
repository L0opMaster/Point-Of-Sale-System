package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.OfflineSyncDtos;
import com.kaknnea.pos.security.AuthConstants;
import com.kaknnea.pos.service.OfflineSyncService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/pos/offline-sync")
public class OfflineSyncController {

    private final OfflineSyncService offlineSyncService;

    public OfflineSyncController(OfflineSyncService offlineSyncService) {
        this.offlineSyncService = offlineSyncService;
    }

    @GetMapping("/bootstrap")
    @PreAuthorize("hasAnyAuthority(" + AuthConstants.ANY_POS_REGISTER_AUTHORITIES + ")")
    public OfflineSyncDtos.OfflineBootstrapResponse bootstrap(@RequestParam(required = false) Long storeId) {
        return offlineSyncService.bootstrap(storeId);
    }

    @PostMapping("/sales")
    @PreAuthorize("hasAnyAuthority('PERM_POS_REGISTER_SELL', 'PERM_POS_REGISTER_PAY')")
    public OfflineSyncDtos.OfflineSaleSyncResponse syncSale(
            @RequestHeader(value = "Idempotency-Key", required = false) String idempotencyKey,
            @Valid @RequestBody OfflineSyncDtos.OfflineSaleSyncRequest request) {
        if ((request.getClientRef() == null || request.getClientRef().isBlank())
                && idempotencyKey != null && !idempotencyKey.isBlank()) {
            request.setClientRef(idempotencyKey.trim());
        }
        return offlineSyncService.syncSale(request);
    }
}
