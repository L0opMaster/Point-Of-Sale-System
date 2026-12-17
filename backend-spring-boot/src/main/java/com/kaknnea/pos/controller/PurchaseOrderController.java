package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.PurchasingWorkflowDtos;
import com.kaknnea.pos.security.AuthConstants;
import com.kaknnea.pos.service.PurchasingWorkflowService;
import jakarta.validation.Valid;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Pageable;
import org.springframework.data.domain.Sort;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.time.LocalDate;
import java.util.List;

@RestController
@RequestMapping("/api/purchase-orders")
public class PurchaseOrderController {
    private final PurchasingWorkflowService purchasingWorkflowService;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.service.FeatureModuleService featureModuleService;

    public PurchaseOrderController(PurchasingWorkflowService purchasingWorkflowService) {
        this.purchasingWorkflowService = purchasingWorkflowService;
    }

    @GetMapping
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_VIEW', "
            + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES
            + ")")
    public Object list(
            @RequestParam(required = false) Integer page,
            @RequestParam(defaultValue = "25") int size,
            @RequestParam(required = false) String q,
            @RequestParam(required = false) String status,
            @RequestParam(required = false) Long supplierId,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
            @RequestParam(required = false) Long storeId) {
        if (featureModuleService != null) {
            featureModuleService.requireEnabled(com.kaknnea.pos.service.FeatureModuleService.PURCHASING);
        }
        if (page != null) {
            Pageable pageable = PageRequest.of(Math.max(0, page), Math.min(Math.max(1, size), 200),
                    Sort.by(Sort.Direction.DESC, "orderedAt", "id"));
            return purchasingWorkflowService.listPurchaseOrdersPage(q, status, supplierId, from, to, storeId, pageable);
        }
        return purchasingWorkflowService.listPurchaseOrders(storeId);
    }

    @GetMapping("/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_VIEW', "
            + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES
            + ")")
    public PurchasingWorkflowDtos.PurchaseOrderResponse get(@PathVariable Long id) {
        if (featureModuleService != null) {
            featureModuleService.requireEnabled(com.kaknnea.pos.service.FeatureModuleService.PURCHASING);
        }
        return purchasingWorkflowService.getPurchaseOrder(id);
    }

    @PostMapping
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_CREATE')")
    public PurchasingWorkflowDtos.PurchaseOrderResponse create(
            @Valid @RequestBody PurchasingWorkflowDtos.PurchaseOrderRequest request) {
        return purchasingWorkflowService.createPurchaseOrder(request);
    }

    @PutMapping("/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_CREATE')")
    public PurchasingWorkflowDtos.PurchaseOrderResponse update(@PathVariable Long id,
            @Valid @RequestBody PurchasingWorkflowDtos.PurchaseOrderRequest request) {
        return purchasingWorkflowService.updatePurchaseOrder(id, request);
    }

    /**
     * The workflow actions are separate endpoints so each carries its own permission. The paths are the ones the generic
     * {@code /{id}/{action}} route served ({@code submit, approve, send, close, cancel}); the service still owns the state rules.
     */
    @PostMapping("/{id}/submit")
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_CREATE')")
    public PurchasingWorkflowDtos.PurchaseOrderResponse submit(@PathVariable Long id) {
        return purchasingWorkflowService.transitionPurchaseOrder(id, "submit");
    }

    @PostMapping("/{id}/approve")
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_APPROVE')")
    public PurchasingWorkflowDtos.PurchaseOrderResponse approve(@PathVariable Long id) {
        return purchasingWorkflowService.transitionPurchaseOrder(id, "approve");
    }

    @PostMapping("/{id}/send")
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_CREATE')")
    public PurchasingWorkflowDtos.PurchaseOrderResponse send(@PathVariable Long id) {
        return purchasingWorkflowService.transitionPurchaseOrder(id, "send");
    }

    @PostMapping("/{id}/close")
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_CREATE')")
    public PurchasingWorkflowDtos.PurchaseOrderResponse close(@PathVariable Long id) {
        return purchasingWorkflowService.transitionPurchaseOrder(id, "close");
    }

    @PostMapping("/{id}/cancel")
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_CANCEL')")
    public PurchasingWorkflowDtos.PurchaseOrderResponse cancel(@PathVariable Long id) {
        return purchasingWorkflowService.transitionPurchaseOrder(id, "cancel");
    }
}
