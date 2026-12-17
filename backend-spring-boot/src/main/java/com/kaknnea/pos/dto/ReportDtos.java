package com.kaknnea.pos.dto;

import lombok.Data;
import org.springframework.data.domain.Page;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;

public class ReportDtos {
    @Data
    public static class DailySalesSummary {
        private String date;
        /** Sum of the sales' item subtotals (line discounts already taken off; before invoice discount, charges and tax). */
        private BigDecimal grossSales;
        /**
         * Kept for existing consumers. It is the sales' TOTAL INCLUDING TAX (original grand total), not a before-tax
         * "net": prefer {@link #totalSales} and {@link #salesBeforeTax}.
         */
        private BigDecimal netSales;
        private long salesCount;
        private BigDecimal discounts;
        private BigDecimal tax;
        private BigDecimal totalSales;
        private BigDecimal salesBeforeTax;
    }

    @Data
    public static class TopProduct {
        private Long productId;
        private String nameEn;
        private String nameKm;
        private BigDecimal quantity;
        private BigDecimal total;
    }

    @Data
    public static class CashierPerformance {
        private Long cashierId;
        private String cashierName;
        private BigDecimal salesTotal;
        private long salesCount;
    }

    @Data
    public static class PaymentBreakdown {
        private String method;
        private BigDecimal total;
        private long count;
    }

    @Data
    public static class DailyReportResponse {
        private DailySalesSummary summary;
        private List<TopProduct> topProducts;
        private List<CashierPerformance> cashiers;
        /** Money RECEIVED that day by method (the same figures as {@code financials.totals.payments.byMethod}). */
        private List<PaymentBreakdown> payments;
        private List<ShiftSummary> shifts;
        /** The Phase 2G-2 event-dated report: sales, payments, refunds, repayments and cash kept apart, by store / register / shift. */
        private DailyFinancials financials;
        /** The filters this report was built with (the same object as {@code financials.filters}); null fields mean "no filter". */
        private DailyFilters filters;
        /** What a payment-method filter did to each section; null when no method filter was given. */
        private DailyFilterSemantics filterSemantics;
    }

    @Data
    public static class PayableSummary {
        private Long supplierId;
        private BigDecimal totalPayable;
    }

    @Data
    public static class TaxReport {
        private String date;
        private BigDecimal taxCollected;
    }

    @Data
    public static class MonthlySales {
        private String month;
        private BigDecimal total;
        private long count;
    }

    @Data
    public static class CategoryPerformance {
        private Long categoryId;
        private String categoryNameEn;
        private String categoryNameKm;
        private BigDecimal total;
        private BigDecimal quantity;
    }

    @Data
    public static class StockMovementRow {
        private Long productId;
        private String productNameEn;
        private String movementType;
        private BigDecimal quantity;
        private Long storeId;
        private String createdAt;
    }

    @Data
    public static class AuditTrailRow {
        private Instant dateTime;
        private String user;
        private String module;
        private String action;
        private String reference;
        private String entity;
        private String entityId;
        private String beforeJson;
        private String afterJson;
    }

    @Data
    public static class LoginHistoryRow {
        private String user;
        private String email;
        private String ipAddress;
        private String device;
        private String browser;
        private Instant loginTime;
        private Instant logoutTime;
        private String status;
    }

    @Data
    public static class StockAdjustmentAuditRow {
        private String adjustmentNo;
        private String product;
        private BigDecimal oldQty;
        private BigDecimal newQty;
        private BigDecimal difference;
        private String reason;
        private String createdBy;
        private Instant dateTime;
    }

    @Data
    public static class StockCountVarianceRow {
        private String product;
        private String store;
        private LocalDate date;
        /** System quantity when the count was started (snapshot). */
        private BigDecimal systemQty;
        /** System quantity when the physical count was submitted (null on legacy lines). */
        private BigDecimal expectedAtCount;
        private BigDecimal countedQty;
        /** counted - expectedAtCount; stable once the count is submitted. */
        private BigDecimal variance;
        /** The correction actually applied to stock when posted (null until posted, and on legacy lines). */
        private BigDecimal appliedVariance;
        private String status;
    }

    @Data
    public static class CashAdjustmentRow {
        private LocalDate date;
        private String cashier;
        private BigDecimal expectedCash;
        private BigDecimal actualCash;
        private BigDecimal difference;
        private String status;
    }

    @Data
    public static class DailyZReport {
        private String date;
        private BigDecimal totalSales;
        private Integer transactionCount;
        private Map<String, BigDecimal> paymentMethodBreakdown;
        private List<ShiftSummary> shifts;
        private List<TopProduct> topProducts;
    }

    @Data
    public static class ShiftSummary {
        private Long shiftId;
        private String openedBy;
        private Instant openedAt;
        private Instant closedAt;
        private BigDecimal openingCash;
        private BigDecimal closingCash;
        private BigDecimal expectedCash;
        private BigDecimal variance;
        private String status;
        /** Sales of THIS shift completed on the report date (not all-time). */
        private BigDecimal salesTotal;
        private Long salesCount;
        private Long storeId;
        private String storeName;
        private Long registerId;
        private String registerCode;
        private String registerName;
    }

    @Data
    public static class SalesReportSummary {
        private LocalDate fromDate;
        private LocalDate toDate;
        private BigDecimal totalGrossSales;
        private BigDecimal totalNetSales;
        private BigDecimal totalPaidAmount;
        private BigDecimal totalBalance;
        private BigDecimal totalTax;
        private BigDecimal totalDiscount;
        private long totalSalesCount;
        private long totalItemsSold;
        private BigDecimal averageSaleAmount;
    }

    @Data
    public static class SalesDetail {
        private Long saleId;
        private String saleNumber;
        /** Shared by every ticket settled with one "Pay Bill" — null if paid alone. */
        private String billNumber;
        /** Shared by every table's tickets of one combined multi-table bill. */
        private String combinedBillNumber;
        private LocalDate saleDate;
        private Long customerId;
        private String customerName;
        private Long cashierId;
        private String cashierName;
        private BigDecimal grossAmount;
        private BigDecimal netAmount;
        private BigDecimal paidAmount;
        private BigDecimal balance;
        private BigDecimal taxAmount;
        private BigDecimal discountAmount;
        private String paymentMethod;
        private String status;
        private boolean creditSale;
        private Long tableId;
        private String tableNumber;
        private List<SaleItemDetail> items;
    }

    @Data
    public static class SaleItemDetail {
        private Long productId;
        private String productNameEn;
        private String productNameKm;
        private String sku;
        private BigDecimal quantity;
        private BigDecimal unitPrice;
        private BigDecimal totalPrice;
        private BigDecimal unitCost;
        private BigDecimal totalCost;
        private BigDecimal discount;
        private BigDecimal refundedQuantity;
    }

    @Data
    public static class SalesReportResponse {
        private SalesReportSummary summary;
        private Page<SalesDetail> sales;
        private List<PaymentBreakdown> paymentBreakdown;
        private List<TopProduct> topProducts;
        private List<SalesSummaryFilterOption> customers;
        private List<SalesSummaryFilterOption> stores;
        private List<SalesSummaryFilterOption> cashiers;
        private List<SalesSummaryFilterOption> paymentOptions;
    }

    @Data
    public static class SalesSummaryFilterOption {
        private String value;
        private String label;
    }

    @Data
    public static class SalesSummaryRow {
        private LocalDate date;
        private long orders;
        private BigDecimal quantity;
        private BigDecimal gross;
        private BigDecimal discount;
        private BigDecimal tax;
        private BigDecimal net;
    }

    @Data
    public static class SalesSummaryTotals {
        private BigDecimal totalSales;
        private BigDecimal gross;
        private BigDecimal discount;
        private BigDecimal tax;
        private BigDecimal net;
        private BigDecimal quantity;
        private long orders;
    }

    @Data
    public static class SalesSummaryReportResponse {
        private LocalDate fromDate;
        private LocalDate toDate;
        private Long selectedStoreId;
        private Long selectedCashierId;
        private String selectedPayment;
        private List<SalesSummaryFilterOption> stores;
        private List<SalesSummaryFilterOption> cashiers;
        private List<SalesSummaryFilterOption> payments;
        private Page<SalesSummaryRow> rows;
        private SalesSummaryTotals totals;
        // Sales count/total per cashier for the filtered range — same shape
        // as the dedicated "Sales by Cashier" report, shown here alongside
        // the daily breakdown so it's visible without switching screens.
        private List<CashierPerformance> cashierBreakdown;
    }

    @Data
    public static class PurchaseSummaryRow {
        private LocalDate date;
        private long purchaseOrders;
        private long goodsReceipts;
        private long supplierBills;
        private BigDecimal orderedValue;
        private BigDecimal receivedValue;
        private BigDecimal billedValue;
        private BigDecimal paidValue;
        private BigDecimal outstandingValue;
    }

    @Data
    public static class PurchaseSummaryTotals {
        private BigDecimal orderedValue;
        private BigDecimal receivedValue;
        private BigDecimal billedValue;
        private BigDecimal paidValue;
        private BigDecimal outstandingValue;
        private BigDecimal openCommitmentValue;
        private long purchaseOrders;
        private long goodsReceipts;
        private long supplierBills;
        private long suppliers;
    }

    @Data
    public static class PurchaseSummaryReportResponse {
        private LocalDate fromDate;
        private LocalDate toDate;
        private Long selectedStoreId;
        private Long selectedSupplierId;
        private List<SalesSummaryFilterOption> stores;
        private List<SalesSummaryFilterOption> suppliers;
        private List<PurchaseSummaryRow> rows;
        private PurchaseSummaryTotals totals;
    }

    /** One supplier's line of the purchase-cost report. */
    @Data
    public static class PurchaseCostSupplierRow {
        private Long supplierId;
        private String supplierName;
        private long purchaseOrders;
        private long goodsReceipts;
        private long supplierBills;
        private BigDecimal orderedValue;
        private BigDecimal receivedValue;
        private BigDecimal billedValue;
        private BigDecimal paidValue;
        private BigDecimal outstandingValue;
        /** The part that counts as cost on the chosen basis (billed or received). */
        private BigDecimal costValue;
    }

    /** One day of the purchase-cost report. */
    @Data
    public static class PurchaseCostDayRow {
        private LocalDate date;
        private BigDecimal supplierCost;
        private long dailyPurchaseCount;
        private BigDecimal dailyPurchases;
        private BigDecimal totalCost;
    }

    @Data
    public static class PurchaseCostTotals {
        private long suppliers;
        private BigDecimal orderedValue;
        private BigDecimal receivedValue;
        private BigDecimal billedValue;
        private BigDecimal paidValue;
        private BigDecimal outstandingValue;
        private BigDecimal supplierCost;
        private long dailyPurchaseCount;
        private BigDecimal dailyPurchases;
        /** Supplier cost + daily purchases. */
        private BigDecimal totalPurchaseCost;
        /** Goods sent back to suppliers in the period (POSTED purchase returns, by return date). */
        private BigDecimal purchaseReturns;
        /** totalPurchaseCost - purchaseReturns. Still purchase cost, not COGS. */
        private BigDecimal netPurchaseCost;
    }

    @Data
    public static class PurchaseCostReportResponse {
        private Long storeId;
        private String storeName;
        /** What no store was tagged with (company-wide, never allocated), apart from the store's own figures. Null unless the report is for one store. */
        private PurchaseCostTotals companyWide;
        private LocalDate fromDate;
        private LocalDate toDate;
        private String costBasis;
        private List<PurchaseCostSupplierRow> suppliers;
        private List<PurchaseCostDayRow> daily;
        /** Item-level purchase cost on the chosen basis, plus daily purchases. This is PURCHASE cost, not COGS. */
        private List<PurchaseCostLineRow> lines;
        private PurchaseCostTotals totals;
    }

    /** One purchased item: a supplier bill line, a goods-receipt line, or a daily purchase. */
    @Data
    public static class PurchaseCostLineRow {
        private LocalDate date;
        /** BILL, GRN or DAILY. */
        private String documentType;
        private String documentNumber;
        private Long supplierId;
        private String supplierName;
        /** For a BILL line: the goods receipt it is linked to, if any. */
        private String goodsReceiptNumber;
        private Long productId;
        private String productName;
        private String sku;
        private BigDecimal quantity;
        private BigDecimal unitCost;
        private BigDecimal totalCost;
    }

    @Data
    public static class PaymentMovementRow {
        private LocalDate date;
        private String direction;
        private String sourceType;
        private Long saleId;
        private Long customerId;
        private Long supplierId;
        private String documentNumber;
        private String referenceNumber;
        private String counterpartyName;
        private Long storeId;
        private String storeName;
        private String paymentMethod;
        private BigDecimal amount;
    }

    @Data
    public static class PaymentMovementTotals {
        private BigDecimal incomingAmount;
        private BigDecimal outgoingAmount;
        private BigDecimal netAmount;
        private long incomingCount;
        private long outgoingCount;
        private long totalCount;
    }

    @Data
    public static class PaymentMovementReportResponse {
        private LocalDate fromDate;
        private LocalDate toDate;
        private Long selectedStoreId;
        private String selectedMethod;
        private String selectedDirection;
        private List<SalesSummaryFilterOption> stores;
        private List<SalesSummaryFilterOption> methods;
        private List<PaymentMovementRow> rows;
        private PaymentMovementTotals totals;
    }

    @Data
    public static class ExpenseReportRow {
        /** The store of the expense; null = company-wide. */
        private String storeName;
        private LocalDate date;
        private String expenseNumber;
        private Long categoryId;
        private String categoryNameEn;
        private String categoryNameKm;
        private String description;
        private String status;
        private String paymentMethod;
        private String reference;
        private String approvedByName;
        private BigDecimal amount;
    }

    @Data
    public static class ExpenseCategorySummary {
        private Long categoryId;
        private String categoryNameEn;
        private String categoryNameKm;
        private String color;
        private BigDecimal totalAmount;
        private long count;
    }

    @Data
    public static class ExpenseReportTotals {
        private BigDecimal totalAmount;
        private BigDecimal approvedAmount;
        private BigDecimal draftAmount;
        private long totalCount;
        private long approvedCount;
        private long draftCount;
        private long categories;
    }

    @Data
    public static class ExpenseReportResponse {
        private Long storeId;
        private String storeName;
        /** Expenses with no store tag (company-wide, never allocated), apart from the store's own rows. Null unless the report is for one store. */
        private CompanyWideExpenses companyWide;
        private LocalDate fromDate;
        private LocalDate toDate;
        private Long selectedCategoryId;
        private String selectedStatus;
        private String selectedMethod;
        private List<SalesSummaryFilterOption> categories;
        private List<SalesSummaryFilterOption> methods;
        private List<ExpenseReportRow> rows;
        private List<ExpenseCategorySummary> byCategory;
        private List<ExpensePeriodSummary> byPaymentMethod;
        private List<ExpensePeriodSummary> byDay;
        private List<ExpensePeriodSummary> byMonth;
        private ExpenseReportTotals totals;
    }

    /** Expense total for one bucket: a payment method (key = method), a day (yyyy-MM-dd) or a month (yyyy-MM). */
    @Data
    public static class ExpensePeriodSummary {
        private String key;
        private BigDecimal totalAmount;
        private long count;
    }

    // EOD Owner Report DTOs
    @Data
    public static class EodSummary {
        private LocalDate eodDate;
        private String status;
        private String source;
        private Boolean snapshotBacked;
        /** The store this report is of; null for the company-wide report. */
        private Long storeId;
        private String storeName;
        /** True for the company-wide report of a shop with several stores (the company total, or an older snapshot); null in a one-store shop. */
        private Boolean companyWide;
        private BigDecimal netSalesToday;
        private BigDecimal cashCollectedToday;
        private BigDecimal newCreditToday;
        private BigDecimal totalArBalance;
        private BigDecimal overdueGt30Days;
        private Integer totalSalesCount;
        private Integer totalPaymentsCount;
        private LocalDateTime processedAt;
    }

    @Data
    public static class EodInvoiceRow {
        private Long saleId;
        private String invoiceNo;
        private LocalDate invoiceDate;
        private String customerName;
        private BigDecimal totalSale;
        private BigDecimal paidAmount;
        private BigDecimal balance;
        private Integer daysOutstanding;
        private String agingBucket;
        private String paymentStatus;
    }

    @Data
    public static class EodCollectionSummary {
        private String paymentMethod;
        private BigDecimal totalAmount;
        private Integer transactionCount;
    }

    @Data
    public static class EodAgingSummary {
        private String agingBucket;
        private BigDecimal totalBalance;
        private Integer invoiceCount;
    }

    @Data
    public static class EodCustomerCredit {
        private Long customerId;
        private String customerName;
        private BigDecimal creditLimit;
        private BigDecimal currentBalance;
        private String status;
    }

    @Data
    public static class EodReportResponse {
        private EodSummary summary;
        private List<EodInvoiceRow> invoices;
        private List<EodCollectionSummary> collectionSummary;
        private List<EodAgingSummary> agingSummary;
        private List<EodCustomerCredit> customerCredits;
    }

    @Data
    public static class EodRunResponse {
        private Long snapshotId;
        private String status;
        private String message;
    }

    // Sales by Item
    @Data
    public static class SalesByItemRow {
        private Long productId;
        private String nameEn;
        private String nameKm;
        private String sku;
        private String categoryNameEn;
        private String categoryNameKm;
        private BigDecimal quantitySold;
        private BigDecimal grossSales;
        private BigDecimal discount;
        private BigDecimal netSales;
        /** Revenue for profit purposes: after invoice discounts, tax excluded. */
        private BigDecimal revenue;
        /** Cost of goods sold from each line's frozen cost; lines with no recorded cost add nothing. */
        private BigDecimal cogs;
        private BigDecimal grossProfit;
        private BigDecimal grossMarginPercent;
        /** Sale lines with no recorded cost (sold before cost snapshots): COGS and profit are then incomplete. */
        private int uncostedLines;
    }

    // Sales by Modifier
    @Data
    public static class ModifierPerformance {
        private String groupName;
        private String optionName;
        private BigDecimal quantity;
        private BigDecimal revenue;
    }

    // Discounts
    @Data
    public static class DiscountRow {
        private Long saleId;
        private String saleNumber;
        private LocalDate date;
        private String employeeName;
        private String discountType;
        private BigDecimal amount;
        private String reason;
    }

    @Data
    public static class DiscountTotals {
        private long count;
        private BigDecimal totalAmount;
    }

    @Data
    public static class DiscountReportResponse {
        private LocalDate fromDate;
        private LocalDate toDate;
        private Page<DiscountRow> rows;
        private DiscountTotals totals;
    }

    // Tax range report
    @Data
    public static class TaxReportRow {
        private LocalDate date;
        private BigDecimal taxableSales;
        private BigDecimal taxCollected;
        private long salesCount;
    }

    @Data
    public static class TaxRangeReportResponse {
        private LocalDate fromDate;
        private LocalDate toDate;
        private Page<TaxReportRow> rows;
        private BigDecimal totalTaxCollected;
    }

    // ── Phase 2G-2: the event-dated Daily Report ─────────────────────────────────────────────────────────────────

    /**
     * Everything that happened on one business date, kept in separate ledgers that are never netted together:
     * sales activity, money received, refunds, credit returns, credit repayments and cash-drawer movement. Each figure
     * is attributed by the date of ITS OWN event and by the shift that owns it (see {@code DailyFinancialReportService}).
     * There is deliberately no store-level "expected cash": expected / counted / variance belong to one shift's drawer
     * and appear only on {@link DailyShift}.
     */
    @Data
    public static class DailyFinancials {
        private String date;
        private String timezone;
        private DailyFilters filters;
        private DailyFilterSemantics filterSemantics;
        /** Sum of every store plus {@link #unassigned}. */
        private DailyTotals totals;
        private List<DailyStore> stores = new ArrayList<>();
        /** Legacy rows with no shift (and shifts with no store); never assigned to an invented store or register. */
        private DailyUnassigned unassigned;
    }

    @Data
    public static class DailyStore {
        private Long storeId;
        private String storeName;
        private DailyTotals totals;
        private List<DailyRegister> registers = new ArrayList<>();
        /** Shifts of this store that predate registers (no register recorded). */
        private List<DailyShift> shiftsWithoutRegister = new ArrayList<>();
    }

    @Data
    public static class DailyRegister {
        private Long registerId;
        private String code;
        private String name;
        private DailyTotals totals;
        private List<DailyShift> shifts = new ArrayList<>();
    }

    /**
     * One shift's slice of the day: the events dated on the report date that belong to it. The shift's own reconciliation
     * (opening, counted, expected, variance) is the separate {@link #reconciliation} block: it describes the WHOLE shift,
     * is never summed across shifts or registers, and is repeated on every date an overnight shift appears on. Use
     * {@link #spansDates} / {@link #dateSlice} before presenting a row as a complete shift report.
     */
    @Data
    public static class DailyShift {
        private Long shiftId;
        private String status;
        private Long openedById;
        private String openedBy;
        private Instant openedAt;
        private Instant closedAt;
        /** Why this shift is on this date's report: OPENED, CLOSED, COUNTED, APPROVED and/or ACTIVITY (a financial event). */
        private List<String> appearsBecause = new ArrayList<>();
        /** True when the shift began before this date or was still running after it: the totals are only part of the shift. */
        private boolean spansDates;
        /** Same fact, named for clients: the totals cover this date's slice of the shift, not the whole shift. */
        private boolean dateSlice;
        private DailyReconciliation reconciliation;
        private DailyTotals totals;
    }

    /**
     * A shift's drawer reconciliation, as the shift itself knows it - never a daily sum and never recalculated from the
     * Daily Report. {@code source}: LIVE (open shift: opening plus the cash ledger so far), PENDING_SNAPSHOT (counted,
     * waiting for approval: the figures frozen at the count), Z_FINAL (finalized: the immutable Z Report), STORED_SHIFT
     * (closed before Z Reports existed: the values stored on the shift).
     */
    @Data
    public static class DailyReconciliation {
        private String source;
        private BigDecimal openingCash;
        private BigDecimal countedCash;
        private BigDecimal expectedCash;
        private BigDecimal variance;
        private Instant countedAt;
        /** The Z Report number when {@code source} is Z_FINAL. */
        private String zReportNumber;

        // Lombok's getZReportNumber() would be serialised as "zreportNumber"; name the JSON property explicitly.
        @com.fasterxml.jackson.annotation.JsonProperty("zReportNumber")
        public String getZReportNumber() {
            return zReportNumber;
        }
    }

    /**
     * Activity with no organisational owner. {@code totals} is activity whose row has NO shift (legacy data); it is never
     * given a store or register. {@code shifts} are shifts that have no store, each with its own totals.
     * {@code scope} says whether {@code totals} is part of the report's totals: INCLUDED, or OUTSIDE_SELECTED_SCOPE when a
     * store / register / shift filter is active (the data is still shown, but not added to any total).
     */
    @Data
    public static class DailyUnassigned {
        private String scope = "INCLUDED";
        private boolean includedInTotals = true;
        private DailyTotals totals;
        private List<DailyShift> shifts = new ArrayList<>();
    }

    /** The filters a Daily Report was built with. Null = not filtered. */
    @Data
    public static class DailyFilters {
        private String date;
        private String timezone;
        private Long storeId;
        private Long registerId;
        private Long shiftId;
        private String paymentMethod;
    }

    /**
     * What a payment-method filter did to each section. Values: NOT_FILTERED, FILTERED, NOT_ATTRIBUTABLE (the section is
     * shown in full because it has no single payment method), PAYMENT_EVENTS_ONLY (cash movement under CASH: only the
     * ledger events that are payments), EMPTY_FOR_METHOD (cash movement under a non-cash method: there is none).
     */
    @Data
    public static class DailyFilterSemantics {
        private String sales = "NOT_FILTERED";
        private String payments = "NOT_FILTERED";
        private String refunds = "NOT_FILTERED";
        private String repayments = "NOT_FILTERED";
        private String creditReturns = "NOT_FILTERED";
        private String cashMovement = "NOT_FILTERED";
    }

    @Data
    public static class DailyTotals {
        private DailySales sales = new DailySales();
        private DailyPayments payments = new DailyPayments();
        private DailyRefunds refunds = new DailyRefunds();
        private DailyCreditReturns creditReturns = new DailyCreditReturns();
        private DailyRepayments repayments = new DailyRepayments();
        private DailyCashMovement cashMovement = new DailyCashMovement();
    }

    /**
     * Sales ACTIVITY: sales whose {@code completed_at} falls on the date, grouped by {@code Sale.shift}. Original frozen
     * values: {@code totalSales = subtotal - discounts + charges + tax}, and later credit returns are NOT subtracted
     * (they are dated events in {@link DailyCreditReturns}). Not money received.
     */
    @Data
    public static class DailySales {
        private long salesCount;
        private BigDecimal subtotal = BigDecimal.ZERO;
        private BigDecimal discounts = BigDecimal.ZERO;
        private BigDecimal charges = BigDecimal.ZERO;
        private BigDecimal tax = BigDecimal.ZERO;
        /** The grand total including tax. */
        private BigDecimal totalSales = BigDecimal.ZERO;
        /** {@code totalSales - tax}. */
        private BigDecimal salesBeforeTax = BigDecimal.ZERO;
        private long creditSalesCount;
        private BigDecimal creditSales = BigDecimal.ZERO;
        /**
         * Informational. Sales owned by a shift that were completed AFTER that shift was counted / closed (a ticket left
         * open at close and paid later). They stay in the report on their completion date; the shift's Z Report, frozen at
         * the count, does not contain them and is never changed.
         */
        private boolean completedAfterShiftClose;
        private long lateCompletionCount;
        private BigDecimal lateCompletionTotal = BigDecimal.ZERO;
    }

    /** Money RECEIVED on the date by the shift that received it ({@code Payment.shift}); cash is the ledger's SALE_CASH. */
    @Data
    public static class DailyPayments {
        private BigDecimal cash = BigDecimal.ZERO;
        private BigDecimal nonCash = BigDecimal.ZERO;
        private BigDecimal total = BigDecimal.ZERO;
        private List<MethodAmount> byMethod = new ArrayList<>();
    }

    /** Refunds paid out on the date (negative), by the refunding shift and the refund's own method; cash is REFUND_CASH. */
    @Data
    public static class DailyRefunds {
        private BigDecimal cash = BigDecimal.ZERO;
        private BigDecimal nonCash = BigDecimal.ZERO;
        private BigDecimal total = BigDecimal.ZERO;
        private List<MethodAmount> byMethod = new ArrayList<>();
    }

    /**
     * Goods returned against CREDIT sales on the date (the debt reduction). {@code cashRefunded} is the money handed back
     * when the customer had overpaid; it is ALSO in {@link DailyRefunds} (its own refund payment row), so never add the two.
     *
     * <p>{@code refunds} lists payment events (money that left), {@code creditReturns} lists business events (goods
     * returned against debt). {@code cashRefunded} is an informational decomposition of the refund payment row, never an
     * additional outflow ({@link #cashRefundAccounting} says so in the data). Despite its name it is the money handed
     * back by whatever method the refund used: it sits in {@code refunds.cash} for a cash refund and in
     * {@code refunds.nonCash} otherwise. {@code bySource} splits the figures by how the return was recorded.
     */
    @Data
    public static class DailyCreditReturns {
        private long count;
        private BigDecimal returnedAmount = BigDecimal.ZERO;
        private BigDecimal returnedTax = BigDecimal.ZERO;
        private BigDecimal cashRefunded = BigDecimal.ZERO;
        private DailyCreditReturnAccounting cashRefundAccounting = new DailyCreditReturnAccounting();
        private List<DailyCreditReturnSource> bySource = new ArrayList<>();
    }

    /** How {@code creditReturns.cashRefunded} relates to {@code refunds}: it is already inside it. */
    @Data
    public static class DailyCreditReturnAccounting {
        private boolean includedInRefunds = true;
        private boolean additionalCashOutflow = false;
        private String note = "cashRefunded is the money handed back by a credit return; it is already counted in refunds "
                + "(cash or nonCash by the refund's method). Do not add it to refunds.";
    }

    /**
     * Credit returns of one recording source. LIVE = recorded by the return itself (exact instant and shift).
     * BACKFILL_AUDIT = rebuilt from the audit log (exact date, shift unknown). BACKFILL_UNDATED = the return's date was
     * lost: it is shown on the day of its sale ({@code datePrecision = SALE_DAY_FALLBACK}), not on a real return date.
     */
    @Data
    public static class DailyCreditReturnSource {
        private String source;
        private String datePrecision;
        private long count;
        private BigDecimal returnedAmount = BigDecimal.ZERO;
        private BigDecimal returnedTax = BigDecimal.ZERO;
        private BigDecimal cashRefunded = BigDecimal.ZERO;
    }

    /** Credit repayments received on the date (payments carrying a credit allocation); cash is CASH_REPAYMENT. */
    @Data
    public static class DailyRepayments {
        private BigDecimal cash = BigDecimal.ZERO;
        private BigDecimal nonCash = BigDecimal.ZERO;
        private BigDecimal total = BigDecimal.ZERO;
        private List<MethodAmount> byMethod = new ArrayList<>();
    }

    /**
     * Physical cash movement dated on the date, straight from the signed cash ledger (outflows are negative):
     * {@code netMovement = saleCash + cashRepayments + cashRefunds + cashIn + paidIn + cashOut + paidOut}.
     * Opening / closing / expected cash are NOT part of it.
     */
    @Data
    public static class DailyCashMovement {
        private BigDecimal saleCash = BigDecimal.ZERO;
        private BigDecimal cashRepayments = BigDecimal.ZERO;
        private BigDecimal cashRefunds = BigDecimal.ZERO;
        private BigDecimal cashIn = BigDecimal.ZERO;
        private BigDecimal paidIn = BigDecimal.ZERO;
        private BigDecimal cashOut = BigDecimal.ZERO;
        private BigDecimal paidOut = BigDecimal.ZERO;
        private BigDecimal netMovement = BigDecimal.ZERO;
    }

    @Data
    public static class MethodAmount {
        private String method;
        private BigDecimal total = BigDecimal.ZERO;
        private long count;
    }

    /** The company-wide (untagged) part of an expense report. */
    @Data
    public static class CompanyWideExpenses {
        private long count;
        private BigDecimal total = BigDecimal.ZERO;
    }
}
