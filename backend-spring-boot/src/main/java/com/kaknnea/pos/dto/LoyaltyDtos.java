package com.kaknnea.pos.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import java.math.BigDecimal;
import java.util.List;
import lombok.Data;

public class LoyaltyDtos {
    private LoyaltyDtos() {}

    @Data
    public static class RewardRequest {
        @NotBlank
        private String nameEn;
        private String nameKm;
        @Positive
        private int pointsCost;
        @NotBlank
        private String discountType = "FIXED";
        @NotNull
        private BigDecimal discountValue;
        /** Minimum order/cart subtotal required to redeem this reward — only enforced when minOrderRequired is true. */
        private BigDecimal minOrderAmount = BigDecimal.ZERO;
        private boolean minOrderRequired = false;
        private boolean active = true;
    }

    @Data
    public static class RewardResponse {
        private Long id;
        private String nameEn;
        private String nameKm;
        private int pointsCost;
        private String discountType;
        private BigDecimal discountValue;
        private BigDecimal minOrderAmount;
        private boolean minOrderRequired;
        private boolean active;
    }

    @Data
    public static class PointsTransactionResponse {
        private Long id;
        private String type;
        private int points;
        private int balanceAfter;
        private String note;
        private Long saleId;
        private String createdAt;
        private String createdBy;
    }

    @Data
    public static class PointsBalanceResponse {
        private Long customerId;
        private int loyaltyPoints;
        private List<PointsTransactionResponse> history;
    }

    /** Manual staff correction to a customer's points balance — see LoyaltyService#adjustPoints. */
    @Data
    public static class PointsAdjustmentRequest {
        /** Signed delta: positive to grant points, negative to deduct. Never zero. */
        @NotNull
        private Integer points;
        @NotBlank
        private String reason;
    }
}
