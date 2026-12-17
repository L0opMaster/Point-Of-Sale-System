package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.PurchasingWorkflowDtos;
import com.kaknnea.pos.security.AuthConstants;
import com.kaknnea.pos.service.PurchasingWorkflowService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/purchase-returns")
public class PurchaseReturnController {
    private final PurchasingWorkflowService purchasingWorkflowService;

    public PurchaseReturnController(PurchasingWorkflowService purchasingWorkflowService) {
        this.purchasingWorkflowService = purchasingWorkflowService;
    }

    @GetMapping
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_VIEW', "
            + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES
            + ")")
    public List<PurchasingWorkflowDtos.PurchaseReturnResponse> list(@RequestParam(required = false) Long storeId) {
        return purchasingWorkflowService.listPurchaseReturns(storeId);
    }

    @GetMapping("/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_VIEW', "
            + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES
            + ")")
    public PurchasingWorkflowDtos.PurchaseReturnResponse get(@PathVariable Long id) {
        return purchasingWorkflowService.getPurchaseReturn(id);
    }

    @PostMapping
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_RETURN')")
    public PurchasingWorkflowDtos.PurchaseReturnResponse create(
            @Valid @RequestBody PurchasingWorkflowDtos.PurchaseReturnRequest request) {
        return purchasingWorkflowService.createPurchaseReturn(request);
    }
}
