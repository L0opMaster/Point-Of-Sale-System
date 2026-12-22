package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.InventoryDtos;
import com.kaknnea.pos.security.AuthConstants;
import com.kaknnea.pos.security.StoreAccessService;
import com.kaknnea.pos.service.InventoryService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.time.LocalDate;

@RestController
@RequestMapping("/api/inventory")
public class InventoryController {
    private final InventoryService inventoryService;
    private final StoreAccessService storeAccess;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.service.FeatureModuleService featureModuleService;

    public InventoryController(InventoryService inventoryService, StoreAccessService storeAccess) {
        this.inventoryService = inventoryService;
        this.storeAccess = storeAccess;
    }

    private void requireInventoryModule() {
        if (featureModuleService != null) {
            featureModuleService.requireEnabled(com.kaknnea.pos.service.FeatureModuleService.INVENTORY);
        }
    }

    /**
     * The store a READ is for: one store (the named one - any store for a caller with all-stores access, see
     * {@link StoreAccessService#requireReadableStore} - else the caller's default), or {@code null} for EVERY store when {@code allStores=true}.
     * "All stores" is explicit (a missing storeId still means "my store", so existing clients are unchanged) and only for a caller with global
     * access: anyone else gets 403, and naming a store as well is a 400.
     */
    private Long readStore(Long storeId, boolean allStores) {
        if (!allStores) {
            return storeAccess.requireReadableStore(storeId).getId();
        }
        if (storeId != null) {
            throw new com.kaknnea.pos.exception.ApiException("Send either storeId or allStores, not both");
        }
        if (!storeAccess.hasAllStoresAccess()) {
            throw new com.kaknnea.pos.exception.ActionForbiddenException("Only Top Management can view every store at once");
        }
        return null;
    }

    @GetMapping("/stocks")
    @PreAuthorize("hasAnyAuthority('PERM_INV_STOCK_LEVELS_VIEW', 'PERM_INV_SUMMARY_VIEW', "
            + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES
            + ")")
    public Object list(@RequestParam(required = false) Long storeId,
            @RequestParam(defaultValue = "false") boolean allStores,
            @RequestParam(required = false) String q,
            @RequestParam(required = false) Integer page,
            @RequestParam(defaultValue = "25") int size) {
        requireInventoryModule();
        List<InventoryDtos.StockResponse> all = inventoryService.listStocks(readStore(storeId, allStores));
        if (q != null && !q.isBlank()) {
            String needle = q.trim().toLowerCase(java.util.Locale.ROOT);
            all = all.stream().filter(s ->
                    (s.getProductNameEn() != null && s.getProductNameEn().toLowerCase(java.util.Locale.ROOT).contains(needle))
                            || (s.getProductCode() != null && s.getProductCode().toLowerCase(java.util.Locale.ROOT).contains(needle))
            ).toList();
        }
        return page != null ? com.kaknnea.pos.dto.PageResponse.slice(all, page, size) : all;
    }

    @PostMapping("/stocks/in")
    @PreAuthorize("hasAnyAuthority('PERM_INV_ADJUSTMENTS_STOCK_IN')")
    public InventoryDtos.StockResponse stockIn(@Valid @RequestBody InventoryDtos.StockInRequest request) {
        requireInventoryModule();
        request.setStoreId(storeAccess.requireStoreAccessOrDefault(request.getStoreId()).getId());
        return inventoryService.stockIn(request);
    }

    @PostMapping("/stock-in")
    @PreAuthorize("hasAnyAuthority('PERM_INV_ADJUSTMENTS_STOCK_IN')")
    public InventoryDtos.StockResponse stockInAlias(@Valid @RequestBody InventoryDtos.StockInRequest request) {
        requireInventoryModule();
        request.setStoreId(storeAccess.requireStoreAccessOrDefault(request.getStoreId()).getId());
        return inventoryService.stockIn(request);
    }

    @PostMapping("/stocks/adjust")
    @PreAuthorize("hasAnyAuthority('PERM_INV_ADJUSTMENTS_CREATE')")
    public InventoryDtos.StockResponse adjust(@Valid @RequestBody InventoryDtos.StockAdjustRequest request) {
        requireInventoryModule();
        request.setStoreId(storeAccess.requireStoreAccessOrDefault(request.getStoreId()).getId());
        return inventoryService.adjust(request);
    }

    @PostMapping("/adjust")
    @PreAuthorize("hasAnyAuthority('PERM_INV_ADJUSTMENTS_CREATE')")
    public InventoryDtos.StockResponse adjustAlias(@Valid @RequestBody InventoryDtos.StockAdjustRequest request) {
        requireInventoryModule();
        request.setStoreId(storeAccess.requireStoreAccessOrDefault(request.getStoreId()).getId());
        return inventoryService.adjust(request);
    }

    @GetMapping("/valuation")
    @PreAuthorize("hasAnyAuthority('PERM_INV_VALUATION_VIEW', 'PERM_REPORTS_PROFIT_VIEW') "
            + "or (hasAuthority('PERM_REPORTS_INVENTORY_VIEW') and hasAuthority('PERM_COST_VIEW'))")
    public InventoryDtos.StockValuationResponse valuation(@RequestParam(required = false) Long storeId,
            @RequestParam(defaultValue = "false") boolean allStores) {
        requireInventoryModule();
        return inventoryService.valuation(readStore(storeId, allStores));
    }

    @GetMapping("/movements")
    @PreAuthorize("hasAnyAuthority('PERM_INV_HISTORY_VIEW', 'PERM_INV_ADJUSTMENTS_VIEW', "
            + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES
            + ")")
    public Object movements(@RequestParam(required = false) Long storeId,
            @RequestParam(defaultValue = "false") boolean allStores,
            @RequestParam(required = false) String q,
            @RequestParam(required = false) Integer page,
            @RequestParam(defaultValue = "25") int size) {
        requireInventoryModule();
        java.util.List<InventoryDtos.StockMovementResponse> all = inventoryService.movements(readStore(storeId, allStores));
        if (q != null && !q.isBlank()) {
            String needle = q.trim().toLowerCase(java.util.Locale.ROOT);
            all = all.stream().filter(m ->
                    (m.getProductNameEn() != null && m.getProductNameEn().toLowerCase(java.util.Locale.ROOT).contains(needle))
                            || (m.getReason() != null && m.getReason().toLowerCase(java.util.Locale.ROOT).contains(needle))
                            || (m.getMovementType() != null && m.getMovementType().toLowerCase(java.util.Locale.ROOT).contains(needle))
            ).toList();
        }
        return page != null ? com.kaknnea.pos.dto.PageResponse.slice(all, page, size) : all;
    }

    @GetMapping("/counts")
    @PreAuthorize("hasAnyAuthority('PERM_INV_COUNTS_VIEW', "
            + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES
            + ")")
    public List<InventoryDtos.InventoryCountEntryResponse> counts(@RequestParam LocalDate date,
            @RequestParam(required = false) Long storeId) {
        requireInventoryModule();
        // A missing store falls back to the caller's single permitted store (else 400); a store the caller may not use is a 403 - except for
        // top management (all-stores access), who may read any store's count sheet.
        storeId = storeAccess.requireReadableStore(storeId).getId();
        return inventoryService.listCountEntries(date, storeId);
    }

    @PostMapping("/counts/entry")
    @PreAuthorize("hasAnyAuthority('PERM_INV_COUNTS_ENTER')")
    public InventoryDtos.InventoryCountEntryResponse recordCount(
            @Valid @RequestBody InventoryDtos.InventoryCountEntryRequest request) {
        requireInventoryModule();
        request.setStoreId(storeAccess.requireStoreAccessOrDefault(request.getStoreId()).getId());
        return inventoryService.recordCount(request);
    }

    @PostMapping("/counts/post")
    @PreAuthorize("hasAnyAuthority('PERM_INV_COUNTS_POST')")
    public InventoryDtos.InventoryCountPostResponse postCount(
            @Valid @RequestBody InventoryDtos.InventoryCountPostRequest request) {
        requireInventoryModule();
        request.setStoreId(storeAccess.requireStoreAccessOrDefault(request.getStoreId()).getId());
        return inventoryService.postCount(request);
    }
}
