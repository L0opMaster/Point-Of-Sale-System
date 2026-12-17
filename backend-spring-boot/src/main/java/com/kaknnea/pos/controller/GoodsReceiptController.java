package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.PurchasingWorkflowDtos;
import com.kaknnea.pos.security.AuthConstants;
import com.kaknnea.pos.service.PurchasingWorkflowService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/goods-receipts")
public class GoodsReceiptController {
    private final PurchasingWorkflowService purchasingWorkflowService;

    public GoodsReceiptController(PurchasingWorkflowService purchasingWorkflowService) {
        this.purchasingWorkflowService = purchasingWorkflowService;
    }

    @GetMapping
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_VIEW', "
            + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES
            + ")")
    public List<PurchasingWorkflowDtos.GoodsReceiptResponse> list(@RequestParam(required = false) Long storeId) {
        return purchasingWorkflowService.listGoodsReceipts(storeId);
    }

    @GetMapping("/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_VIEW', "
            + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES
            + ")")
    public PurchasingWorkflowDtos.GoodsReceiptResponse get(@PathVariable Long id) {
        return purchasingWorkflowService.getGoodsReceipt(id);
    }

    @PostMapping
    @PreAuthorize("hasAnyAuthority('PERM_INV_PURCHASES_RECEIVE')")
    public PurchasingWorkflowDtos.GoodsReceiptResponse create(
            @Valid @RequestBody PurchasingWorkflowDtos.GoodsReceiptRequest request) {
        return purchasingWorkflowService.createGoodsReceipt(request);
    }
}
