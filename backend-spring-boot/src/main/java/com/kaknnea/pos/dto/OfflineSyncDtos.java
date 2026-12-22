package com.kaknnea.pos.dto;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotEmpty;
import lombok.Data;

import java.math.BigDecimal;
import java.util.List;

public class OfflineSyncDtos {

    @Data
    public static class OfflineSaleSyncRequest {
        @NotBlank
        private String clientRef;

        private String offlineReceiptRef;
        private String clientCreatedAt;
        private Long storeId;
        private Long shiftId;
        private String terminalId;
        private Long customerId;
        private String offlineCashierEmail;
        private String displayName;
        private String note;
        private String orderMode;
        private BigDecimal invoiceDiscount = BigDecimal.ZERO;
        private String discountReason;
        private BigDecimal clientGrandTotal;

        @Valid
        @NotEmpty
        private List<SaleDtos.SaleLineRequest> lines;

        @Valid
        private List<SaleDtos.PaymentRequest> payments;
    }

    @Data
    public static class OfflineSaleSyncResponse {
        private SaleDtos.SaleResponse sale;
        private boolean deduplicated;
        private List<String> warnings;
    }

    @Data
    public static class OfflineSettingsSnapshot {
        private String businessName;
        private String businessAddress;
        private String businessPhone;
        private String taxId;
        private String receiptFooter;
        private String receiptHeader;
        private String receiptLogoUrl;
        private String currency;
        private BigDecimal exchangeRateKhr;
        private String taxMode;
        private boolean itemTaxModeEnabled;
        private boolean globalTaxModeEnabled;
        private double globalTaxRate;
        private boolean taxInclusive;
        private boolean requireShiftForSales;
        private boolean autoPrintReceipt;
        private boolean cashDrawerEnabled;
        private String cashDrawerOpenMode;
    }

    @Data
    public static class OfflineCategorySnapshot {
        private Long id;
        private String nameEn;
        private String nameKm;
        private boolean active;
    }

    @Data
    public static class OfflinePaymentMethodSnapshot {
        private Long id;
        private String code;
        private String name;
        private boolean cash;
        private boolean active;
    }

    @Data
    public static class OfflineCustomerSnapshot {
        private Long id;
        private String code;
        private String displayName;
        private String nameEn;
        private String nameKm;
        private String phone;
        private String email;
        private int loyaltyPoints;
        private BigDecimal creditLimit;
        private BigDecimal creditBalance;
    }

    @Data
    public static class OfflineBootstrapResponse {
        private String generatedAt;
        private Long storeId;
        private OfflineSettingsSnapshot settings;
        private List<OfflineCategorySnapshot> categories;
        private List<ProductDtos.ProductResponse> products;
        private List<OfflinePaymentMethodSnapshot> paymentMethods;
        private List<OfflineCustomerSnapshot> customers;
    }
}
