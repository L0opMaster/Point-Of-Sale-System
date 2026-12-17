package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.PurchasingWorkflowDtos;
import com.kaknnea.pos.security.AuthConstants;
import com.kaknnea.pos.service.PurchaseAttachmentService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/purchase-attachments")
public class PurchaseAttachmentController {
    private final PurchaseAttachmentService purchaseAttachmentService;

    public PurchaseAttachmentController(PurchaseAttachmentService purchaseAttachmentService) {
        this.purchaseAttachmentService = purchaseAttachmentService;
    }

    @GetMapping
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_VIEW', "
            + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES
            + ")")
    public List<PurchasingWorkflowDtos.PurchaseAttachmentResponse> list(
            @RequestParam String documentType,
            @RequestParam Long documentId) {
        return purchaseAttachmentService.list(documentType, documentId);
    }

    @PostMapping
    // a supplier manager files supplier paperwork too, without the right to create purchase orders (INV_PURCHASES_CREATE)
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_CREATE', 'PERM_INV_SUPPLIERS_MANAGE')")
    public PurchasingWorkflowDtos.PurchaseAttachmentResponse create(
            @Valid @RequestBody PurchasingWorkflowDtos.PurchaseAttachmentRequest request) {
        return purchaseAttachmentService.create(request);
    }
}
