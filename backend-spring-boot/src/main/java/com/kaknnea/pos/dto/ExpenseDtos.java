package com.kaknnea.pos.dto;

import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import lombok.Data;

import java.math.BigDecimal;
import java.util.List;

public class ExpenseDtos {

    @Data
    public static class ExpenseCategoryRequest {
        @NotBlank
        private String nameEn;
        @NotBlank
        private String nameKm;
        private String color = "#6366f1";
        private boolean active = true;
    }

    @Data
    public static class ExpenseCategoryResponse {
        private Long id;
        private String nameEn;
        private String nameKm;
        private String color;
        private boolean active;
    }

    @Data
    public static class ExpenseRequest {
        /** Store the row belongs to (an all-stores user may name any store); omit to use the caller's own store. */
        private Long storeId;
        /** true = a company-wide row (no store); only a user with access to every store may create one. */
        private Boolean companyWide;

        @NotNull
        private String expenseDate;
        @NotNull
        private Long categoryId;
        @NotBlank
        private String description;
        @NotNull
        @DecimalMin("0.00")
        private BigDecimal amount;
        @Size(max = 30)
        private String paymentMethod = "CASH";
        private String reference;
        private String note;
    }

    @Data
    public static class ExpenseResponse {
        private Long storeId;
        private String storeName;
        /** true = company-wide (no store tag). */
        private boolean companyWide;

        private Long id;
        private String expenseNumber;
        private String expenseDate;
        private Long categoryId;
        private String categoryNameEn;
        private String categoryNameKm;
        private String categoryColor;
        private String description;
        private BigDecimal amount;
        private String paymentMethod;
        private String reference;
        private String note;
        private String status;
        private String createdByName;
        private String approvedByName;
        private String approvedAt;
        private String createdAt;
        /** Non-blocking notices (e.g. the same reference is already on an employee claim). */
        private List<String> warnings = new java.util.ArrayList<>();
    }

    @Data
    public static class ExpenseSummary {
        private Long storeId;
        private String storeName;
        /** Rows with no store tag, apart from a store's own totals (only when a store is selected). */
        private FinanceDtos.CompanyWideMonthTotals companyWide;
        private BigDecimal totalThisMonth;
        private BigDecimal totalLastMonth;
        private long countDraft;
        private long countApproved;
        private List<CategoryBreakdown> byCategory;
    }

    @Data
    public static class CategoryBreakdown {
        private Long categoryId;
        private String categoryNameEn;
        private String categoryNameKm;
        private String categoryColor;
        private BigDecimal total;
    }
}
