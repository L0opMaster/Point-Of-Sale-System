package com.kaknnea.pos.dto;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import lombok.Data;

/**
 * Responses of the financial reports (Profit &amp; Loss, COGS, Income, Gross Profit).
 * All money is in the shop's single base currency; see {@code FinancialReportService}.
 */
public final class FinancialReportDtos {

    private FinancialReportDtos() {}

    // ── Profit & Loss ────────────────────────────────────────────────────

    @Data
    public static class ProfitLossTotals {
        private long saleCount;
        /** Revenue of finalized sales before refunds, tax excluded. */
        private BigDecimal revenueBeforeRefunds;
        private BigDecimal refundedRevenue;
        /** Sales revenue: finalized sales, tax excluded, net of refunds. Not cash received. */
        private BigDecimal salesRevenue;
        /** Memo: tax charged on those sales. A liability to the tax authority, never revenue. */
        private BigDecimal taxCollected;
        private BigDecimal otherIncome;
        /** salesRevenue + otherIncome. */
        private BigDecimal totalIncome;
        /** Cost of goods actually sold, from each sale line's cost snapshot, net of returns. */
        private BigDecimal cogs;
        /** salesRevenue - cogs. */
        private BigDecimal grossProfit;
        private BigDecimal grossMarginPercent;
        /** Approved expenses (expenses table). */
        private BigDecimal expenses;
        /** Payroll runs that are APPROVED or PAID, gross pay. */
        private BigDecimal payroll;
        /** Employee expense claims that are APPROVED or PAID. */
        private BigDecimal employeeExpenses;
        /** Bought day to day with no supplier and never stocked; expensed when bought. */
        private BigDecimal dailyPurchases;
        private boolean dailyPurchasesIncluded;
        /** Net supplier goods received (after purchase returns), counted when profitMode is PURCHASES. */
        private BigDecimal supplierPurchases = BigDecimal.ZERO;
        private BigDecimal operatingExpenses;
        /** grossProfit + otherIncome - operatingExpenses. */
        private BigDecimal netProfit;
        private BigDecimal netMarginPercent;
        /** Sale lines with no recorded historical cost (sold before cost snapshots, or not yet deducted). */
        private int uncostedLines;
        private BigDecimal uncostedRevenue;
        /** False when some revenue has no cost: COGS is then incomplete and gross profit overstated. */
        private boolean costComplete;
    }

    @Data
    public static class ProfitLossDayRow {
        private LocalDate date;
        private long saleCount;
        private BigDecimal salesRevenue;
        private BigDecimal otherIncome;
        private BigDecimal cogs;
        private BigDecimal grossProfit;
        private BigDecimal supplierPurchases = BigDecimal.ZERO;
        private BigDecimal operatingExpenses;
        private BigDecimal netProfit;
    }

    @Data
    public static class InventoryContext {
        private BigDecimal orderedValue = BigDecimal.ZERO;
        private BigDecimal receivedValue = BigDecimal.ZERO;
        private BigDecimal billedValue = BigDecimal.ZERO;
        private BigDecimal paidValue = BigDecimal.ZERO;
        private BigDecimal outstandingValue = BigDecimal.ZERO;
        private BigDecimal stockValuation = BigDecimal.ZERO;
    }

    @Data
    public static class AmountBucket {
        private String key;
        private String nameEn;
        private String nameKm;
        private BigDecimal amount;
        private long count;
    }

    @Data
    public static class ProfitLossResponse {
        /** The store this report is for; null = every store together (or a one-store shop). */
        private Long storeId;
        private String storeName;
        /** Rows with no store tag (company-wide, never allocated): shown apart from a store's figures. Null in a one-store shop. */
        private StoreSection companyWide;
        /** The combined view's breakdown: one section per store. Null for a single store's report and in a one-store shop. */
        private List<StoreSection> byStore;
        private LocalDate fromDate;
        private LocalDate toDate;
        private String timezone;
        private String costMethod;
        private String profitMode = "COGS";
        private ProfitLossTotals totals;
        private InventoryContext inventoryContext;
        private List<ProfitLossDayRow> daily;
        private List<AmountBucket> expenseByCategory;
    }

    /** The figures of one store (or of the company-wide rows) inside a profit and loss or income report. */
    @Data
    public static class StoreSection {
        private Long storeId;
        private String storeName;
        private long saleCount;
        private BigDecimal salesRevenue = BigDecimal.ZERO;
        private BigDecimal cogs = BigDecimal.ZERO;
        private BigDecimal grossProfit = BigDecimal.ZERO;
        private BigDecimal otherIncome = BigDecimal.ZERO;
        private BigDecimal expenses = BigDecimal.ZERO;
        private BigDecimal payroll = BigDecimal.ZERO;
        private BigDecimal employeeExpenses = BigDecimal.ZERO;
        private BigDecimal dailyPurchases = BigDecimal.ZERO;
        private BigDecimal supplierPurchases = BigDecimal.ZERO;
        private BigDecimal operatingExpenses = BigDecimal.ZERO;
        private BigDecimal netProfit = BigDecimal.ZERO;
    }

    // ── COGS ─────────────────────────────────────────────────────────────

    @Data
    public static class CogsRow {
        private LocalDate date;
        private Long saleId;
        private String saleNumber;
        private String channel;
        private String storeName;
        private Long productId;
        private String productNameEn;
        private String productNameKm;
        private String sku;
        private String categoryNameEn;
        private BigDecimal quantitySold;
        private BigDecimal quantityReturned;
        /** Cost of one sale unit when the line was sold; null = never recorded. */
        private BigDecimal unitCost;
        private boolean costKnown;
        private BigDecimal revenue;
        private BigDecimal cogs;
        /** revenue - cogs; null when the cost is unknown. */
        private BigDecimal grossProfit;
    }

    @Data
    public static class CogsTotals {
        private long lineCount;
        private BigDecimal revenue;
        private BigDecimal cogs;
        private BigDecimal grossProfit;
        private BigDecimal grossMarginPercent;
        private int uncostedLines;
        private BigDecimal uncostedRevenue;
        private boolean costComplete;
    }

    @Data
    public static class CogsReportResponse {
        private LocalDate fromDate;
        private LocalDate toDate;
        private String costMethod;
        private List<CogsRow> rows;
        private CogsTotals totals;
    }

    // ── Income ───────────────────────────────────────────────────────────

    @Data
    public static class IncomeRow {
        private LocalDate date;
        /** SALE or OTHER. */
        private String source;
        private String documentNumber;
        private Long documentId;
        /** POS, QR, WAITER for sales; null for other income. */
        private String channel;
        private String counterparty;
        private String category;
        private String status;
        private String paymentMethod;
        /** Sale: net revenue (tax excluded, after refunds). Other income: its amount. */
        private BigDecimal amount;
        /** Sales only: money actually collected on the sale so far (net of refunds). */
        private BigDecimal cashReceived;
        /** Sales only: still owed by the customer. */
        private BigDecimal outstanding;
        /** Sales only, memo: tax on the sale. */
        private BigDecimal tax;
    }

    @Data
    public static class IncomeTotals {
        private BigDecimal salesRevenue;
        private BigDecimal otherIncome;
        private BigDecimal totalIncome;
        private BigDecimal taxCollected;
        /** Cash received against these sales (accrual revenue and cash differ for credit sales). */
        private BigDecimal cashReceivedOnSales;
        /** Customer debt on credit sales in range. A repayment is NOT new revenue. */
        private BigDecimal receivableOutstanding;
    }

    /** One customer payment that settled credit-sale debt: cash in, not income. */
    @Data
    public static class CollectionRow {
        private LocalDate date;
        private String reference;
        private String customerName;
        private String paymentMethod;
        private BigDecimal amount;
    }

    /**
     * Customer cash for the period by PAYMENT date — a different question from income, which is by
     * SALE date. A repayment shows here and nowhere in revenue, COGS or profit.
     */
    @Data
    public static class CollectionTotals {
        /** Paid at the time of sale (POS, QR, waiter, deposits). */
        private BigDecimal immediatePayments;
        /** Customers paying off earlier credit sales. Cash received, NOT income. */
        private BigDecimal creditRepayments;
        /** Cash handed back to customers in refunds. */
        private BigDecimal refundsPaid;
        /** immediatePayments + creditRepayments - refundsPaid. */
        private BigDecimal netCashFromCustomers;
        /** What customers owe right now across all credit sales (accounts receivable). */
        private BigDecimal receivableOutstandingNow;
        /** Revenue of the credit sales made in the period (already inside sales revenue). */
        private BigDecimal creditSalesRevenue;
        /** Total physical CASH received (immediate + credit repayments). */
        private BigDecimal cashPayments;
        /** Total Bank / Non-Cash received (KHQR, CARD, BANK_TRANSFER, ABA, etc.). */
        private BigDecimal nonCashPayments;
        /** Total physical CASH refunded out of the drawer. */
        private BigDecimal cashRefunds;
        /** Total Bank / Non-Cash refunded. */
        private BigDecimal nonCashRefunds;
        /** Net physical CASH from customers (cashPayments - cashRefunds). */
        private BigDecimal netPhysicalCash;
        /** Net Bank / Non-Cash from customers (nonCashPayments - nonCashRefunds). */
        private BigDecimal netNonCash;
        /** Net collections grouped by payment method (CASH, KHQR, CARD, ...). */
        private List<AmountBucket> byMethod;
    }

    @Data
    public static class IncomeReportResponse {
        private Long storeId;
        private String storeName;
        /** Other income with no store tag (company-wide), apart from the store's own. Null in a one-store shop. */
        private StoreSection companyWide;
        private LocalDate fromDate;
        private LocalDate toDate;
        private List<IncomeRow> rows;
        private List<AmountBucket> byChannel;
        private IncomeTotals totals;
        private CollectionTotals collectionTotals;
        private List<CollectionRow> collections;
    }

    // ── Gross profit ─────────────────────────────────────────────────────

    @Data
    public static class ProfitBucket {
        private String key;
        private String label;
        private String labelKm;
        private BigDecimal quantity;
        private BigDecimal revenue;
        private BigDecimal cogs;
        private BigDecimal grossProfit;
        private BigDecimal grossMarginPercent;
        private BigDecimal uncostedRevenue;
    }

    @Data
    public static class GrossProfitResponse {
        private LocalDate fromDate;
        private LocalDate toDate;
        private String costMethod;
        private CogsTotals totals;
        private List<ProfitBucket> byDay;
        private List<ProfitBucket> byProduct;
        private List<ProfitBucket> byCategory;
        private List<ProfitBucket> byChannel;
        private List<ProfitBucket> byStore;
    }
}
