package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.PurchasingWorkflowDtos;
import com.kaknnea.pos.security.AuthConstants;
import com.kaknnea.pos.service.PurchasingWorkflowService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/purchase-rfqs")
public class PurchaseRfqController {
    private final PurchasingWorkflowService purchasingWorkflowService;

    public PurchaseRfqController(PurchasingWorkflowService purchasingWorkflowService) {
        this.purchasingWorkflowService = purchasingWorkflowService;
    }

    @GetMapping
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_VIEW', "
            + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES
            + ")")
    public List<PurchasingWorkflowDtos.PurchaseRfqResponse> list(@RequestParam(required = false) Long storeId) {
        return purchasingWorkflowService.listPurchaseRfqs(storeId);
    }

    @GetMapping("/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_VIEW', "
            + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES
            + ")")
    public PurchasingWorkflowDtos.PurchaseRfqResponse get(@PathVariable Long id) {
        return purchasingWorkflowService.getPurchaseRfq(id);
    }

    @PostMapping
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_CREATE')")
    public PurchasingWorkflowDtos.PurchaseRfqResponse create(@Valid @RequestBody PurchasingWorkflowDtos.PurchaseRfqRequest request) {
        return purchasingWorkflowService.createPurchaseRfq(request);
    }

    @PutMapping("/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_CREATE')")
    public PurchasingWorkflowDtos.PurchaseRfqResponse update(@PathVariable Long id, @Valid @RequestBody PurchasingWorkflowDtos.PurchaseRfqRequest request) {
        return purchasingWorkflowService.updatePurchaseRfq(id, request);
    }

    @PostMapping("/{id}/submit")
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_CREATE')")
    public PurchasingWorkflowDtos.PurchaseRfqResponse submit(@PathVariable Long id) {
        return purchasingWorkflowService.transitionPurchaseRfq(id, "submit");
    }

    @PostMapping("/{id}/approve")
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_APPROVE')")
    public PurchasingWorkflowDtos.PurchaseRfqResponse approve(@PathVariable Long id) {
        return purchasingWorkflowService.transitionPurchaseRfq(id, "approve");
    }

    @PostMapping("/{id}/cancel")
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_CANCEL')")
    public PurchasingWorkflowDtos.PurchaseRfqResponse cancel(@PathVariable Long id) {
        return purchasingWorkflowService.transitionPurchaseRfq(id, "cancel");
    }

    @PostMapping("/{id}/convert-to-po")
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_CREATE')")
    public PurchasingWorkflowDtos.PurchaseOrderResponse convertToPurchaseOrder(@PathVariable Long id) {
        return purchasingWorkflowService.convertRfqToPurchaseOrder(id);
    }
}
