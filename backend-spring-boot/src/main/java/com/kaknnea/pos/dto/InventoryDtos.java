package com.kaknnea.pos.dto;

import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.NotNull;
import lombok.Data;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.util.List;

public class InventoryDtos {
    @Data
    public static class StockResponse {
        private Long id;
        private Long productId;
        private String productNameEn;
        private String productNameKm;
        private String productCode;
        private BigDecimal quantity;
        private BigDecimal lowStockThreshold;
        private BigDecimal unitCost;
        private BigDecimal totalValue;
        private Long storeId;
        private String storeName;
        private String stockUnitCode;
        private Instant updatedAt;
    }

    @Data
    public static class StockAdjustRequest {
        @NotNull
        private Long productId;
        /** Signed delta; zero is rejected in the service. */
        @NotNull
        private BigDecimal quantity;
        /** Optional: when absent the caller's single permitted store is used (see StoreAccessService#resolveStoreId). */
        private Long storeId;
        private String reason;
    }

    @Data
    public static class StockInRequest {
        @NotNull
        private Long productId;
        @NotNull
        @DecimalMin(value = "0", inclusive = false)
        private BigDecimal quantity;
        /** Optional: when absent the caller's single permitted store is used (StoreAccessService#resolveStoreId). */
        private Long storeId;
        private String reason;
    }

    @Data
    public static class StockMovementResponse {
        private Long id;
        private Long productId;
        private String productNameEn;
        private String storeName;
        private Long storeId;
        private String movementType;
        private BigDecimal quantity;
        private String reason;
        private String createdBy;
        private java.time.Instant createdAt;
    }

    @Data
    public static class StockValuationResponse {
        private BigDecimal totalValue;
        private String valuedAt;
        private List<StockResponse> items;
    }

    @Data
    public static class InventoryCountPostResponse {
        private int itemsPosted;
        private int variancesApplied;
        private String snapshotDate;
        private Long storeId;
    }

    @Data
    public static class InventoryCountEntryRequest {
        @NotNull
        private LocalDate snapshotDate;
        /** Optional: when absent the caller's single permitted store is used (StoreAccessService#resolveStoreId). */
        private Long storeId;
        @NotNull
        private Long snapshotId;
        /** 0 is a valid physical count; negative is not. */
        @NotNull
        @DecimalMin("0")
        private BigDecimal countedQuantity;
        private String notes;
    }

    @Data
    public static class InventoryCountPostRequest {
        @NotNull
        private LocalDate snapshotDate;
        /** Optional: when absent the caller's single permitted store is used (StoreAccessService#resolveStoreId). */
        private Long storeId;
    }

    @Data
    public static class InventoryCountEntryResponse {
        private Long snapshotId;
        private Long productId;
        private String productNameEn;
        private String productNameKm;
        /** The system quantity when the count was started (the snapshot). */
        private BigDecimal expectedQuantity;
        /** The system quantity when the physical count was submitted; null until the line is counted. */
        private BigDecimal expectedAtCount;
        private BigDecimal countedQuantity;
        private Instant countedAt;
        private String countedBy;
        /** counted - expectedAtCount; null until counted. */
        private BigDecimal varianceQuantity;
        /** The correction added to stock when posted; null until posted. */
        private BigDecimal appliedVariance;
        private Instant postedAt;
        private String postedBy;
        private String countStatus;
        private String notes;
    }
}
