package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.ProductDtos;
import com.kaknnea.pos.security.AuthConstants;
import com.kaknnea.pos.dto.ProductConversionDtos;
import com.kaknnea.pos.security.PermissionUtil;
import com.kaknnea.pos.service.ProductService;
import jakarta.validation.Valid;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/products")
public class ProductController {
    private final ProductService productService;

    public ProductController(ProductService productService) {
        this.productService = productService;
    }

    @GetMapping
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_ITEMS_VIEW', " + AuthConstants.ANY_POS_REGISTER_AUTHORITIES + ", " + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES + ", 'PERM_INV_STOCK_LEVELS_VIEW', 'PERM_INV_PURCHASES_VIEW', 'PERM_INV_TRANSFERS_VIEW', 'PERM_INV_ADJUSTMENTS_VIEW', 'PERM_INV_COUNTS_VIEW', 'PERM_INV_PRODUCTION_VIEW', 'PERM_INV_HISTORY_VIEW')")
    public Page<ProductDtos.ProductResponse> search(@RequestParam(defaultValue = "") String q,
            @RequestParam(required = false) Long categoryId,
            @RequestParam(required = false) Boolean active,
            @RequestParam(required = false) Boolean sellable,
            @RequestParam(required = false) Boolean stockTracked,
            @RequestParam(required = false) Boolean purchasable,
            @RequestParam(required = false) Long storeId,
            @RequestParam(required = false) String productType,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return productService.search(q, categoryId, active, sellable, stockTracked, purchasable, storeId, productType,
                PageRequest.of(page, size));
    }

    @GetMapping("/pos-catalog")
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_ITEMS_VIEW', " + AuthConstants.ANY_POS_REGISTER_AUTHORITIES + ", " + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES + ", 'PERM_INV_STOCK_LEVELS_VIEW', 'PERM_INV_PURCHASES_VIEW', 'PERM_INV_TRANSFERS_VIEW', 'PERM_INV_ADJUSTMENTS_VIEW', 'PERM_INV_COUNTS_VIEW', 'PERM_INV_PRODUCTION_VIEW', 'PERM_INV_HISTORY_VIEW')")
    public java.util.List<ProductDtos.ProductResponse> posCatalog(@RequestParam(required = false) Long storeId,
            @RequestParam(required = false) Integer page,
            @RequestParam(required = false) Integer size,
            @RequestParam(required = false) String q,
            @RequestParam(required = false) Long categoryId,
            @RequestParam(required = false) Long tableId) {
        // No page/size → the whole catalog (unchanged); with either → one page.
        // q / categoryId (waiter grid) narrow it, and page the narrowed result.
        // Stock is for ONE store: the store sent, else the table's (tableId), else the caller's own (bound device / single membership);
        // a caller with several stores (or none) still sees every store together.
        return productService.posCatalogForCaller(storeId, tableId, page, size, q, categoryId);
    }

    @GetMapping("/inventory-catalog")
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_ITEMS_VIEW', 'PERM_INV_STOCK_LEVELS_VIEW', "
            + "'PERM_INV_ADJUSTMENTS_VIEW', 'PERM_INV_COUNTS_VIEW', 'PERM_INV_TRANSFERS_VIEW', 'PERM_INV_PRODUCTION_VIEW', "
            + "'PERM_INV_SUMMARY_VIEW', "
            + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES
            + ")")
    public java.util.List<ProductDtos.ProductResponse> inventoryCatalog(@RequestParam(required = false) Long storeId) {
        return productService.inventoryCatalog(storeId);
    }

    @GetMapping("/purchasable-catalog")
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_ITEMS_VIEW', 'PERM_INV_PURCHASES_VIEW', "
            + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES
            + ")")
    public java.util.List<ProductDtos.ProductResponse> purchasableCatalog(@RequestParam(required = false) Long storeId) {
        return productService.purchasableCatalog(storeId);
    }

    @PostMapping
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_ITEMS_CREATE')")
    public ProductDtos.ProductResponse create(@Valid @RequestBody ProductDtos.ProductRequest request) {
        if (!mayWriteOpeningStock()) {
            // Creating a product is a catalog action; its opening stock is a stock movement, which needs a stock permission. Without
            // one the stock request is ignored (not refused): the product is created with no stock, and the store - which is only
            // used to place that opening stock - is dropped with it.
            request.setInitialStock(null);
            request.setStoreId(null);
        }
        return productService.create(request);
    }

    /**
     * May the caller put stock on a shelf? The same people who may post a stock-in: {@code INV_ADJUSTMENTS_STOCK_IN} (V205 gave it to every
     * former INVENTORY_ADJUST holder). OWNER holds every permission, so it always may.
     */
    private static boolean mayWriteOpeningStock() {
        return PermissionUtil.hasPermission("INV_ADJUSTMENTS_STOCK_IN");
    }

    /**
     * Literal segments, never collides with GET /{id} below — Spring's path
     * matching ranks a literal segment as more specific than a {variable}
     * one, so "generate-sku"/"generate-barcode" never get parsed as an id.
     */
    @GetMapping("/generate-sku")
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_ITEMS_CREATE', 'PERM_CATALOG_ITEMS_EDIT')")
    public java.util.Map<String, String> generateSku() {
        return java.util.Map.of("sku", productService.generateSku());
    }

    @GetMapping("/generate-barcode")
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_ITEMS_CREATE', 'PERM_CATALOG_ITEMS_EDIT')")
    public java.util.Map<String, String> generateBarcode() {
        return java.util.Map.of("barcode", productService.generateBarcode());
    }

    @GetMapping("/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_ITEMS_VIEW', " + AuthConstants.ANY_POS_REGISTER_AUTHORITIES + ", " + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES + ", 'PERM_INV_STOCK_LEVELS_VIEW', 'PERM_INV_PURCHASES_VIEW', 'PERM_INV_TRANSFERS_VIEW', 'PERM_INV_ADJUSTMENTS_VIEW', 'PERM_INV_COUNTS_VIEW', 'PERM_INV_PRODUCTION_VIEW', 'PERM_INV_HISTORY_VIEW')")
    public ProductDtos.ProductResponse getById(@PathVariable Long id) {
        return productService.getById(id);
    }

    @PutMapping("/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_ITEMS_EDIT')")
    public ProductDtos.ProductResponse update(@PathVariable Long id,
            @Valid @RequestBody ProductDtos.ProductRequest request) {
        return productService.update(id, request);
    }

    @PutMapping("/{id}/cost")
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_ITEMS_COST_ADJUST')")
    public ProductDtos.ProductResponse adjustCost(@PathVariable Long id,
            @Valid @RequestBody ProductDtos.CostAdjustRequest request) {
        return productService.adjustCost(id, request);
    }

    @DeleteMapping("/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_ITEMS_DELETE')")
    public void delete(@PathVariable Long id) {
        productService.delete(id);
    }

    @PostMapping("/{id}/archive")
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_ITEMS_DELETE')")
    public ProductDtos.ProductResponse archive(@PathVariable Long id) {
        return productService.archive(id);
    }

    @GetMapping("/{id}/history")
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_ITEMS_VIEW', 'PERM_INV_STOCK_LEVELS_VIEW', 'PERM_INV_HISTORY_VIEW', "
            + "'PERM_INV_PURCHASES_VIEW', 'PERM_INV_TRANSFERS_VIEW')")
    public ProductConversionDtos.ProductHistoryResponse history(@PathVariable Long id) {
        return productService.history(id);
    }

    @PostMapping("/seed-samples")
    @PreAuthorize("hasAuthority('PERM_CATALOG_ITEMS_SEED')")
    public ProductDtos.SampleSeedResponse seedSamples(@RequestBody ProductDtos.SampleSeedRequest request) {
        return productService.seedSampleProducts(request);
    }
}
