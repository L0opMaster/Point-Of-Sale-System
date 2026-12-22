package com.kaknnea.pos.dto;

import jakarta.validation.Valid;
import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotEmpty;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import java.math.BigDecimal;
import java.util.List;
import lombok.Data;

/**
 * DTOs for the unauthenticated customer-facing QR menu API
 * ({@code /api/public/qr/**}). Deliberately separate from the staff-facing
 * ProductDtos/ModifierDtos/SaleDtos — these expose only what a customer
 * should see (no cost, no stock, no internal SKU management fields) and
 * accept only what a customer should be able to send (never price/tax/total,
 * which the backend always computes itself).
 */
public class QrPublicDtos {
    @Data
    public static class TableInfoResponse {
        private Long tableId;
        /** The table's store (the QR code belongs to a table, the table to a store); null while the table has none. */
        private Long storeId;
        private String storeName;
        private String storeType;
        private String tableNumber;
        private String displayName;
        private String section;
        private String status;
        private boolean canOrder;
        private String businessName;
        private String logoUrl;
        private String currencyCode;
        private String currencySymbol;
        private boolean taxInclusive;
    }

    @Data
    public static class CategoryResponse {
        private Long id;
        private String nameEn;
        private String nameKm;
    }

    @Data
    public static class ModifierOptionResponse {
        private Long id;
        private String nameEn;
        private String nameKm;
        private BigDecimal priceDelta;
    }

    @Data
    public static class ModifierGroupResponse {
        private Long id;
        private String nameEn;
        private String nameKm;
        private boolean required;
        private boolean multiSelect;
        private List<ModifierOptionResponse> options;
    }

    @Data
    public static class ProductResponse {
        private Long id;
        private Long categoryId;
        private String nameEn;
        private String nameKm;
        private String description;
        private String imageUrl;
        private BigDecimal price;
        /**
         * Fraction (0.08 = 8%) actually charged on this product right now — 0
         * when it isn't taxable or the shop's Global Tax switch is off. The
         * menu previews the order's tax from this; the backend still prices
         * the order itself.
         */
        private double effectiveTaxRate;
        /** Whether this product's stock is tracked at all — untracked products are never out of stock. */
        private boolean trackInventory;
        /** Null for untracked products; otherwise the same available-to-sell quantity ProductService computes for the POS. */
        private BigDecimal availableSaleQty;
        private boolean outOfStock;
        private boolean lowStock;
        private List<ModifierGroupResponse> modifierGroups;
    }

    @Data
    public static class ModifierSelectionRequest {
        @NotNull
        private Long groupId;
        @NotNull
        private Long optionId;
    }

    @Data
    public static class OrderItemRequest {
        @NotNull
        private Long productId;
        @NotNull
        @DecimalMin("0.01")
        @DecimalMax("100")
        private BigDecimal quantity;
        @Size(max = 250)
        private String note;

        @Valid
        @Size(max = 20)
        private List<ModifierSelectionRequest> modifierSelections;
    }

    @Data
    public static class QrOrderSubmitRequest {
        @NotBlank
        @Size(max = 128)
        private String tableToken;

        /** Idempotency key for this Confirm-Order attempt — same value on any retry. */
        @NotBlank
        @Size(min = 8, max = 120)
        private String roundId;

        @Valid
        @NotEmpty
        @Size(max = 50)
        private List<OrderItemRequest> items;
    }

    @Data
    public static class QrOrderResponse {
        private Long saleId;
        private String saleNumber;
        private String tableNumber;
        private int itemCount;
        private BigDecimal grandTotal;
        private String currency;
        /**
         * True unless this call replayed an already-processed idempotent
         * submission (see {@code roundId}) — every fresh QR order always
         * starts its own new Sale, mirroring WaiterOrderService.
         */
        private boolean created;
    }

    @Data
    public static class QrOrderStatusResponse {
        private Long saleId;
        private String saleNumber;
        private String tableNumber;
        /** One of SENT, COMPLETED, CANCELLED — mapped from the real Sale.status, never invented. */
        private String status;
        private int itemCount;
        private BigDecimal grandTotal;
        private String currency;
    }
}
