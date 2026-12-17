package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.ProductConversionDtos;
import com.kaknnea.pos.service.ProductConversionService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/product-conversions")
public class ProductConversionController {
    private final ProductConversionService productConversionService;

    public ProductConversionController(ProductConversionService productConversionService) {
        this.productConversionService = productConversionService;
    }

    @GetMapping
    @PreAuthorize("hasAnyAuthority('PERM_INV_ADJUSTMENTS_VIEW', 'PERM_INV_ADJUSTMENTS_CONVERT')")
    public List<ProductConversionDtos.ConversionResponse> list(@RequestParam Long productId) {
        return productConversionService.listForProduct(productId);
    }

    @PostMapping
    @PreAuthorize("hasAnyAuthority('PERM_INV_ADJUSTMENTS_CONVERT')")
    public ProductConversionDtos.ConversionResponse create(@Valid @RequestBody ProductConversionDtos.ConversionRequest request) {
        return productConversionService.create(request);
    }

    @PutMapping("/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_INV_ADJUSTMENTS_CONVERT')")
    public ProductConversionDtos.ConversionResponse update(@PathVariable Long id,
                                                           @Valid @RequestBody ProductConversionDtos.ConversionRequest request) {
        return productConversionService.update(id, request);
    }

    @PostMapping("/execute")
    @PreAuthorize("hasAnyAuthority('PERM_INV_ADJUSTMENTS_CONVERT')")
    public void execute(@Valid @RequestBody ProductConversionDtos.ConversionExecuteRequest request) {
        productConversionService.execute(request);
    }
}
