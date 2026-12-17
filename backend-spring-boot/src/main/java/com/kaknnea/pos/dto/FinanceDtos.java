package com.kaknnea.pos.dto;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;
import lombok.Data;

public class FinanceDtos {
    /** A month's totals of the rows with no store tag (company-wide), shown apart from a store's own totals. */
    @Data
    public static class CompanyWideMonthTotals {
        private BigDecimal totalThisMonth = BigDecimal.ZERO;
        private BigDecimal totalLastMonth = BigDecimal.ZERO;
    }

    /** One store's (or the company-wide / unassigned part's) share of a supplier-balance summary. */
    @Data
    public static class StoreAmount {
        private Long storeId;
        private String storeName;
        private BigDecimal totalOutstanding = BigDecimal.ZERO;
        private int invoiceCount;
    }

    /** One store's customer-credit activity: credit sales made there and what has been collected on them. The credit itself is shared. */
    @Data
    public static class StoreActivity {
        private Long storeId;
        private String storeName;
        private int invoiceCount;
        private BigDecimal creditSalesTotal = BigDecimal.ZERO;
        private BigDecimal collectedTotal = BigDecimal.ZERO;
        private BigDecimal outstanding = BigDecimal.ZERO;
    }

    @Data
    public static class AgingBucket {
        private String bucket;
        private BigDecimal amount;
        private int count;
    }

    @Data
    public static class PayableRow {
        private Long supplierInvoiceId;
        private String invoiceNumber;
        private String supplierName;
        private String invoiceDate;
        private String status;
        private BigDecimal totalAmount;
        private BigDecimal paidAmount;
        private BigDecimal outstandingAmount;
        private int ageDays;
    }

    @Data
    public static class ReceivableRow {
        private Long saleId;
        private String invoiceNumber;
        private Long customerId;
        private String customerName;
        private String createdAt;
        private String dueAt;
        private String status;
        private BigDecimal grandTotal;
        private BigDecimal paidAmount;
        private BigDecimal outstandingAmount;
        /** Goods returned against this sale that cancelled part of the debt (already out of grandTotal). */
        private BigDecimal returnedAmount;
        /** When the customer last paid toward this sale (a repayment), or null if never. */
        private String lastPaymentAt;
        private int ageDays;
    }

    @Data
    public static class PayablesSummaryResponse {
        private Long storeId;
        private String storeName;
        /** Bills with no store (company-wide); shown apart whenever the shop has several stores. */
        private StoreAmount companyWide;
        /** The combined view's breakdown, one entry per store with open bills; null for one store's view and in a one-store shop. */
        private List<StoreAmount> byStore;
        private BigDecimal totalOutstanding;
        private BigDecimal totalOpenInvoices;
        private int invoiceCount;
        private List<AgingBucket> aging;
        private List<PayableRow> invoices;
    }

    @Data
    public static class ReceivablesSummaryResponse {
        private Long storeId;
        private String storeName;
        /** The selected store's credit activity; null in the combined view and in a one-store shop. */
        private StoreActivity storeActivity;
        /** The combined view's breakdown, one entry per store; null for one store's view and in a one-store shop. */
        private List<StoreActivity> byStore;
        /** Credit sales whose store is unknown (combined view of a several-store shop only). */
        private StoreActivity unassigned;
        private BigDecimal totalOutstanding;
        private BigDecimal totalCreditLimit;
        private int invoiceCount;
        private List<AgingBucket> aging;
        private List<ReceivableRow> invoices;
    }

    @Data
    public static class ApLedgerEntry {
        private String entryType;
        private Long supplierId;
        private String supplierName;
        private Long documentId;
        private String documentNumber;
        private Instant occurredAt;
        private BigDecimal debit = BigDecimal.ZERO;
        private BigDecimal credit = BigDecimal.ZERO;
        private BigDecimal balanceImpact = BigDecimal.ZERO;
        private String note;
    }
}
