package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.DiscountDtos;
import com.kaknnea.pos.service.DiscountService;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

/**
 * Discount catalog: reading the list is broad (anyone who can process a
 * sale needs to be able to pick a discount at checkout — same shape as
 * LoyaltyController#listRewards' READ_ACCESS), creating/editing/deleting
 * stays OWNER/MANAGER only, same as PERM_LOYALTY_MANAGE's shape.
 */
@RestController
@RequestMapping("/api/discounts")
@RequiredArgsConstructor
public class DiscountController {
    private static final String READ_ACCESS =
            "hasAnyAuthority('PERM_DISCOUNT_MANAGE', 'PERM_POS_SALE') "
                    + "or hasAnyRole('CASHIER', 'ACCOUNTANT', 'OWNER', 'MANAGER')";

    private static final String MANAGE_ACCESS =
            "hasAnyAuthority('PERM_DISCOUNT_MANAGE') or hasAnyRole('OWNER', 'MANAGER')";

    private final DiscountService discountService;

    @GetMapping
    @PreAuthorize(READ_ACCESS)
    public List<DiscountDtos.DiscountResponse> list() {
        return discountService.list();
    }

    @PostMapping
    @PreAuthorize(MANAGE_ACCESS)
    public DiscountDtos.DiscountResponse create(@Valid @RequestBody DiscountDtos.DiscountRequest request) {
        return discountService.create(request);
    }

    @PutMapping("/{id}")
    @PreAuthorize(MANAGE_ACCESS)
    public DiscountDtos.DiscountResponse update(@PathVariable Long id,
            @Valid @RequestBody DiscountDtos.DiscountRequest request) {
        return discountService.update(id, request);
    }

    @DeleteMapping("/{id}")
    @PreAuthorize(MANAGE_ACCESS)
    public void delete(@PathVariable Long id) {
        discountService.delete(id);
    }
}
