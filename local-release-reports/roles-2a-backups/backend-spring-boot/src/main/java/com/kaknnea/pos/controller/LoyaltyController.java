package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.LoyaltyDtos;
import com.kaknnea.pos.service.LoyaltyService;
import jakarta.validation.Valid;
import java.util.List;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

/**
 * Customer-phone lookup and profile creation already exist at
 * {@code /api/customers} (search/create) — this controller only adds what's
 * genuinely new: the reward catalog and the points ledger/balance.
 */
@RestController
@RequestMapping("/api/loyalty")
public class LoyaltyController {
    private final LoyaltyService loyaltyService;

    public LoyaltyController(LoyaltyService loyaltyService) {
        this.loyaltyService = loyaltyService;
    }

    @GetMapping("/rewards")
    @PreAuthorize("hasAnyAuthority('PERM_CUSTOMER_MANAGE', 'PERM_POS_SALE') or hasAnyRole('CASHIER', 'ACCOUNTANT', 'OWNER', 'MANAGER')")
    public List<LoyaltyDtos.RewardResponse> listRewards() {
        return loyaltyService.listRewards();
    }

    @PostMapping("/rewards")
    @PreAuthorize("hasAnyAuthority('PERM_LOYALTY_MANAGE') or hasAnyRole('OWNER', 'MANAGER')")
    public LoyaltyDtos.RewardResponse createReward(@Valid @RequestBody LoyaltyDtos.RewardRequest request) {
        return loyaltyService.createReward(request);
    }

    @PutMapping("/rewards/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_LOYALTY_MANAGE') or hasAnyRole('OWNER', 'MANAGER')")
    public LoyaltyDtos.RewardResponse updateReward(@PathVariable Long id, @Valid @RequestBody LoyaltyDtos.RewardRequest request) {
        return loyaltyService.updateReward(id, request);
    }

    @GetMapping("/customers/{customerId}/points")
    @PreAuthorize("hasAnyAuthority('PERM_CUSTOMER_MANAGE', 'PERM_POS_SALE') or hasAnyRole('CASHIER', 'ACCOUNTANT', 'OWNER', 'MANAGER')")
    public LoyaltyDtos.PointsBalanceResponse getPointsBalance(@PathVariable Long customerId,
            @RequestParam(required = false) Integer page,
            @RequestParam(required = false) Integer size) {
        // No page/size → the whole ledger (unchanged); with either → one page of it, newest first.
        return loyaltyService.getPointsBalance(customerId, page, size);
    }

    /**
     * Manual staff correction to a customer's points balance — gated
     * separately from the plain balance read above since granting/revoking
     * points outright is the sensitive operation, not viewing them.
     */
    @PostMapping("/customers/{customerId}/points/adjust")
    @PreAuthorize("hasAnyAuthority('PERM_LOYALTY_MANAGE') or hasAnyRole('OWNER', 'MANAGER')")
    public LoyaltyDtos.PointsBalanceResponse adjustPoints(@PathVariable Long customerId,
            @Valid @RequestBody LoyaltyDtos.PointsAdjustmentRequest request) {
        return loyaltyService.adjustPoints(customerId, request);
    }
}
