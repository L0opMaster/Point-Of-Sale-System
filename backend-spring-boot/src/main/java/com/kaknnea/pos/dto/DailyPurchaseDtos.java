package com.kaknnea.pos.dto;

import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import java.math.BigDecimal;
import lombok.Data;

public class DailyPurchaseDtos {

    @Data
    public static class DailyPurchaseRequest {
        /** Store the row belongs to (an all-stores user may name any store); omit to use the caller's own store. */
        private Long storeId;
        /** true = a company-wide row (no store); only a user with access to every store may create one. */
        private Boolean companyWide;

        /** ISO date (yyyy-MM-dd); today when omitted. */
        private String purchaseDate;

        @NotBlank
        @Size(max = 200)
        private String itemName;

        @NotNull
        @DecimalMin(value = "0.001", message = "Quantity must be greater than zero")
        private BigDecimal quantity;

        @Size(max = 30)
        private String unit;

        @NotNull
        @DecimalMin(value = "0.00", message = "Price cannot be negative")
        private BigDecimal unitPrice;

        /** What was actually paid. When omitted it is quantity x unit price. */
        @DecimalMin(value = "0.00", message = "Total price cannot be negative")
        private BigDecimal totalPrice;

        @Size(max = 500)
        private String note;
    }

    @Data
    public static class DailyPurchaseResponse {
        private Long storeId;
        private String storeName;
        /** true = company-wide (no store tag). */
        private boolean companyWide;

        private Long id;
        private String purchaseDate;
        private String itemName;
        private BigDecimal quantity;
        private String unit;
        private BigDecimal unitPrice;
        private BigDecimal totalPrice;
        private String note;
        private String createdByName;
        private String createdAt;
    }

    @Data
    public static class CompanyWideTotals {
        private long count;
        private BigDecimal totalAmount = BigDecimal.ZERO;
    }

    @Data
    public static class DailyPurchaseSummary {
        private Long storeId;
        private String storeName;
        /** Purchases with no store tag, apart from a store's own (only when a store is selected). */
        private CompanyWideTotals companyWide;
        private String from;
        private String to;
        private long count;
        private BigDecimal totalAmount;
    }
}
