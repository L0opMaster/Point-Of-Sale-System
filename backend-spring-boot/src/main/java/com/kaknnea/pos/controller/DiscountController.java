package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.DiscountDtos;
import com.kaknnea.pos.security.AuthConstants;
import com.kaknnea.pos.service.DiscountService;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

/**
 * Discount catalog: reading the list is broad (anyone who can process a
 * sale needs to be able to pick a discount at checkout — same shape as
 * LoyaltyController#listRewards), creating/editing/deleting needs its own
 * CATALOG_DISCOUNTS_* permission.
 */
@RestController
@RequestMapping("/api/discounts")
@RequiredArgsConstructor
public class DiscountController {
    private final DiscountService discountService;

    @GetMapping
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_DISCOUNTS_VIEW', " + AuthConstants.ANY_POS_REGISTER_AUTHORITIES + ", " + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES + ")")
    public List<DiscountDtos.DiscountResponse> list() {
        return discountService.list();
    }

    @PostMapping
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_DISCOUNTS_CREATE')")
    public DiscountDtos.DiscountResponse create(@Valid @RequestBody DiscountDtos.DiscountRequest request) {
        return discountService.create(request);
    }

    @PutMapping("/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_DISCOUNTS_EDIT')")
    public DiscountDtos.DiscountResponse update(@PathVariable Long id,
            @Valid @RequestBody DiscountDtos.DiscountRequest request) {
        return discountService.update(id, request);
    }

    @DeleteMapping("/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_DISCOUNTS_DELETE')")
    public void delete(@PathVariable Long id) {
        discountService.delete(id);
    }
}
