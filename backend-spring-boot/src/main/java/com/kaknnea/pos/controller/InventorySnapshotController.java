package com.kaknnea.pos.controller;

import com.kaknnea.pos.security.StoreAccessService;
import com.kaknnea.pos.service.InventorySnapshotService;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.time.LocalDate;

@RestController
@RequestMapping("/api/inventory/snapshots")
public class InventorySnapshotController {
    private final InventorySnapshotService inventorySnapshotService;
    private final StoreAccessService storeAccess;

    public InventorySnapshotController(InventorySnapshotService inventorySnapshotService, StoreAccessService storeAccess) {
        this.inventorySnapshotService = inventorySnapshotService;
        this.storeAccess = storeAccess;
    }

    @PostMapping
    @PreAuthorize("hasAnyAuthority('PERM_INV_COUNTS_START')")
    public void snapshot(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date,
            @RequestParam(required = false) Long storeId
    ) {
        // A missing store falls back to the caller's single permitted store (else 400); a store the caller may not use is a 403 - checked before anything is written.
        inventorySnapshotService.snapshot(date, storeAccess.requireStoreAccessOrDefault(storeId).getId());
    }
}
