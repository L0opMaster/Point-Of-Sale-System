package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.SupplierCatalogDtos;
import com.kaknnea.pos.service.SupplierCatalogService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/supplier-catalog")
public class SupplierCatalogController {
    private final SupplierCatalogService supplierCatalogService;

    public SupplierCatalogController(SupplierCatalogService supplierCatalogService) {
        this.supplierCatalogService = supplierCatalogService;
    }

    @GetMapping
    @PreAuthorize("hasAnyAuthority('PERM_INV_SUPPLIERS_VIEW', 'PERM_INV_PURCHASES_VIEW')")
    public List<SupplierCatalogDtos.SupplierCatalogItemResponse> list(@RequestParam Long supplierId) {
        return supplierCatalogService.list(supplierId);
    }

    @PostMapping
    @PreAuthorize("hasAnyAuthority('PERM_INV_SUPPLIERS_MANAGE')")
    public SupplierCatalogDtos.SupplierCatalogItemResponse create(@Valid @RequestBody SupplierCatalogDtos.SupplierCatalogItemRequest request) {
        return supplierCatalogService.create(request);
    }

    @PutMapping("/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_INV_SUPPLIERS_MANAGE')")
    public SupplierCatalogDtos.SupplierCatalogItemResponse update(@PathVariable Long id, @Valid @RequestBody SupplierCatalogDtos.SupplierCatalogItemRequest request) {
        return supplierCatalogService.update(id, request);
    }
}
