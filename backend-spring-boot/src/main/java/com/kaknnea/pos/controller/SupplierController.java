package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.SupplierDtos;
import com.kaknnea.pos.security.AuthConstants;
import com.kaknnea.pos.service.SupplierService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/suppliers")
public class SupplierController {
    private final SupplierService supplierService;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.service.FeatureModuleService featureModuleService;

    public SupplierController(SupplierService supplierService) {
        this.supplierService = supplierService;
    }

    @GetMapping
    @PreAuthorize("hasAnyAuthority('PERM_INV_SUPPLIERS_VIEW', 'PERM_INV_PURCHASES_VIEW', "
            + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES
            + ")")
    public Object list(@RequestParam(required = false) String q,
                       @RequestParam(required = false) Integer page,
                       @RequestParam(defaultValue = "25") int size) {
        if (featureModuleService != null) {
            featureModuleService.requireEnabled(com.kaknnea.pos.service.FeatureModuleService.PURCHASING);
        }
        List<SupplierDtos.SupplierResponse> all = supplierService.list();
        if (q != null && !q.isBlank()) {
            String needle = q.trim().toLowerCase(java.util.Locale.ROOT);
            all = all.stream().filter(s ->
                    (s.getName() != null && s.getName().toLowerCase(java.util.Locale.ROOT).contains(needle))
                            || (s.getPhone() != null && s.getPhone().toLowerCase(java.util.Locale.ROOT).contains(needle))
            ).toList();
        }
        return page != null ? com.kaknnea.pos.dto.PageResponse.slice(all, page, size) : all;
    }

    @GetMapping("/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_INV_SUPPLIERS_VIEW', 'PERM_INV_PURCHASES_VIEW', "
            + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES
            + ")")
    public SupplierDtos.SupplierResponse get(@PathVariable Long id) {
        if (featureModuleService != null) {
            featureModuleService.requireEnabled(com.kaknnea.pos.service.FeatureModuleService.PURCHASING);
        }
        return supplierService.get(id);
    }

    @PostMapping
    @PreAuthorize("hasAnyAuthority('PERM_INV_SUPPLIERS_MANAGE')")
    public SupplierDtos.SupplierResponse create(@Valid @RequestBody SupplierDtos.SupplierRequest request) {
        return supplierService.create(request);
    }

    @PutMapping("/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_INV_SUPPLIERS_MANAGE')")
    public SupplierDtos.SupplierResponse update(@PathVariable Long id, @Valid @RequestBody SupplierDtos.SupplierRequest request) {
        return supplierService.update(id, request);
    }

    @DeleteMapping("/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_INV_SUPPLIERS_DELETE')")
    public void delete(@PathVariable Long id) {
        supplierService.delete(id);
    }
}
