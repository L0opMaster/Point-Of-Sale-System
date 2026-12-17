package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.PurchasingWorkflowDtos;
import com.kaknnea.pos.security.AuthConstants;
import com.kaknnea.pos.service.PurchasingWorkflowService;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/purchasing")
public class PurchasingInsightsController {
    private final PurchasingWorkflowService purchasingWorkflowService;

    public PurchasingInsightsController(PurchasingWorkflowService purchasingWorkflowService) {
        this.purchasingWorkflowService = purchasingWorkflowService;
    }

    @GetMapping("/dashboard")
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_VIEW', "
            + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES
            + ")")
    public PurchasingWorkflowDtos.PurchaseDashboardResponse dashboard() {
        return purchasingWorkflowService.purchasingDashboard();
    }

    @GetMapping("/activities/{documentType}/{documentId}")
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_VIEW', "
            + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES
            + ")")
    public List<PurchasingWorkflowDtos.PurchaseActivityResponse> activities(@PathVariable String documentType, @PathVariable Long documentId) {
        return purchasingWorkflowService.listActivities(documentType.toUpperCase(), documentId);
    }
}
