package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.NeedsStoreDtos;
import com.kaknnea.pos.dto.TableDtos;
import com.kaknnea.pos.service.NeedsStoreService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/** The "Needs a store" list and its assign actions (owners and managers - checked by the service). */
@RestController
@RequestMapping("/api/pos/needs-store")
@PreAuthorize("isAuthenticated()")
public class NeedsStoreController {

    private final NeedsStoreService needsStoreService;

    public NeedsStoreController(NeedsStoreService needsStoreService) {
        this.needsStoreService = needsStoreService;
    }

    @GetMapping
    public NeedsStoreDtos.NeedsStoreResponse list() {
        return needsStoreService.list();
    }

    @PostMapping("/tickets/{id}/store")
    public void assignTicket(@PathVariable Long id, @Valid @RequestBody NeedsStoreDtos.AssignRequest request) {
        needsStoreService.assignTicket(id, request.getStoreId());
    }

    @PostMapping("/tables/{id}/store")
    public TableDtos.TableResponse assignTable(@PathVariable Long id, @Valid @RequestBody NeedsStoreDtos.AssignRequest request) {
        return needsStoreService.assignTable(id, request.getStoreId());
    }

    @PostMapping("/reservations/{id}/store")
    public void assignReservation(@PathVariable Long id, @Valid @RequestBody NeedsStoreDtos.AssignRequest request) {
        needsStoreService.assignReservation(id, request.getStoreId());
    }
}
