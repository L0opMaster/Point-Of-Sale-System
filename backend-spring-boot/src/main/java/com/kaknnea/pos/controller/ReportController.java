package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.FinancialReportDtos;
import com.kaknnea.pos.util.BusinessTime;
import com.kaknnea.pos.dto.ReportDtos;
import com.kaknnea.pos.service.CostBasis;
import com.kaknnea.pos.service.FinancialReportService;
import com.kaknnea.pos.service.PurchaseCostReportService;
import com.kaknnea.pos.service.ReportService;
import com.kaknnea.pos.service.InventoryService;
import org.springframework.data.domain.Page;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.time.LocalDate;
import java.util.Map;

@RestController
@RequestMapping("/api/reports")
public class ReportController {

    // Granular permissions (V196) only. The store filter of every scoped report is applied by ReportStoreScopeConfig for a caller holding
    // ANY of these (see ReportPermissions).
    private static final String DAILY = "hasAnyAuthority('PERM_REPORTS_DAILY_VIEW')";
    private static final String DAILY_EXPORT = "hasAnyAuthority('PERM_REPORTS_DAILY_EXPORT')";
    private static final String SALES = "hasAnyAuthority('PERM_REPORTS_SALES_VIEW')";
    private static final String SALES_EXPORT = "hasAnyAuthority('PERM_REPORTS_SALES_EXPORT')";
    private static final String STAFF = "hasAnyAuthority('PERM_REPORTS_STAFF_VIEW')";
    private static final String TAXES = "hasAnyAuthority('PERM_REPORTS_TAXES_VIEW')";
    private static final String INVENTORY = "hasAnyAuthority('PERM_REPORTS_INVENTORY_VIEW', 'PERM_INV_SUMMARY_VIEW')";
    private static final String INVENTORY_EXPORT = "hasAnyAuthority('PERM_REPORTS_INVENTORY_EXPORT', 'PERM_INV_SUMMARY_VIEW')";
    /** Reports that never took INV_SUMMARY_VIEW: the stock adjustment audit and the stock count variance. */
    private static final String INVENTORY_STRICT = "hasAnyAuthority('PERM_REPORTS_INVENTORY_VIEW')";
    /** The stock valuation shows cost: the inventory category AND the product-cost permission. */
    private static final String INVENTORY_COST = "hasAnyAuthority('PERM_REPORTS_INVENTORY_VIEW') and hasAuthority('PERM_COST_VIEW')";
    private static final String FINANCE = "hasAnyAuthority('PERM_REPORTS_FINANCE_VIEW')";
    private static final String AUDIT = "hasAnyAuthority('PERM_REPORTS_AUDIT_VIEW')";
    /** Profit and cost reports: the profit permission alone. */
    private static final String PROFIT = "hasAuthority('PERM_REPORTS_PROFIT_VIEW')";
    private final ReportService reportService;
    private final InventoryService inventoryService;
    private final PurchaseCostReportService purchaseCostReportService;
    private final FinancialReportService financialReportService;
    private final com.kaknnea.pos.security.StoreAccessService storeAccess;

    public ReportController(ReportService reportService, InventoryService inventoryService,
            PurchaseCostReportService purchaseCostReportService, FinancialReportService financialReportService,
            com.kaknnea.pos.security.StoreAccessService storeAccess) {
        this.storeAccess = storeAccess;
        this.financialReportService = financialReportService;
        this.reportService = reportService;
        this.inventoryService = inventoryService;
        this.purchaseCostReportService = purchaseCostReportService;
    }

    @GetMapping("/daily")
    @PreAuthorize(DAILY)
    public ReportDtos.DailyReportResponse daily(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date,
            @RequestParam(required = false) Long storeId,
            @RequestParam(required = false) Long registerId,
            @RequestParam(required = false) Long shiftId,
            @RequestParam(required = false) String paymentMethod) {
        return reportService.dailyReport(date,
                new com.kaknnea.pos.service.DailyFinancialReportService.Filter(storeId, registerId, shiftId, paymentMethod));
    }

    @GetMapping(value = "/daily-z-report.pdf", produces = "application/pdf")
    @PreAuthorize(DAILY_EXPORT)
    public byte[] dailyZReportPdf(
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date) {
        LocalDate reportDate = date != null ? date : BusinessTime.today();
        return reportService.dailyZReportPdf(reportDate);
    }

    @GetMapping("/sales")
    @PreAuthorize(SALES)
    public ReportDtos.SalesReportResponse salesReport(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
            @RequestParam(required = false) Long customerId,
            @RequestParam(required = false) Long storeId,
            @RequestParam(required = false) Long cashierId,
            @RequestParam(required = false) String payment,
            @RequestParam(required = false) Integer fromHour,
            @RequestParam(required = false) Integer toHour,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return reportService.salesReport(from, to, customerId, storeId, cashierId, payment, fromHour, toHour, page,
                size);
    }

    @GetMapping("/sales-summary")
    @PreAuthorize(SALES)
    public ReportDtos.SalesSummaryReportResponse salesSummary(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
            @RequestParam(required = false) Long storeId,
            @RequestParam(required = false) Long cashierId,
            @RequestParam(required = false) String payment,
            @RequestParam(required = false) Integer fromHour,
            @RequestParam(required = false) Integer toHour,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return reportService.salesSummaryReport(from, to, storeId, cashierId, payment, fromHour, toHour, page, size);
    }

    @GetMapping("/sales-by-item")
    @PreAuthorize(SALES)
    public Page<ReportDtos.SalesByItemRow> salesByItem(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
            @RequestParam(required = false) Integer fromHour,
            @RequestParam(required = false) Integer toHour,
            @RequestParam(required = false) Long employeeId,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size,
            @RequestParam(defaultValue = "revenue") String sort) {
        return reportService.salesByItemReport(from, to, fromHour, toHour, employeeId, page, size, sort);
    }

    @GetMapping("/sales-by-modifier")
    @PreAuthorize(SALES)
    public Page<ReportDtos.ModifierPerformance> salesByModifier(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
            @RequestParam(required = false) Integer fromHour,
            @RequestParam(required = false) Integer toHour,
            @RequestParam(required = false) Long employeeId,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return reportService.salesByModifierReport(from, to, fromHour, toHour, employeeId, page, size);
    }

    @GetMapping("/discounts")
    @PreAuthorize(STAFF)
    public ReportDtos.DiscountReportResponse discounts(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
            @RequestParam(required = false) Integer fromHour,
            @RequestParam(required = false) Integer toHour,
            @RequestParam(required = false) Long employeeId,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return reportService.discounts(from, to, fromHour, toHour, employeeId, page, size);
    }

    @GetMapping("/tax-report")
    @PreAuthorize(TAXES)
    public ReportDtos.TaxRangeReportResponse taxRangeReport(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
            @RequestParam(required = false) Integer fromHour,
            @RequestParam(required = false) Integer toHour,
            @RequestParam(required = false) Long employeeId,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return reportService.taxRangeReport(from, to, fromHour, toHour, employeeId, page, size);
    }

    @GetMapping("/purchase-summary")
    @PreAuthorize(INVENTORY)
    public ReportDtos.PurchaseSummaryReportResponse purchaseSummary(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
            @RequestParam(required = false) Long storeId,
            @RequestParam(required = false) Long supplierId) {
        return reportService.purchaseSummaryReport(from, to, storeId, supplierId);
    }

    @GetMapping("/payment-in-out")
    @PreAuthorize(FINANCE)
    public ReportDtos.PaymentMovementReportResponse paymentInOut(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
            @RequestParam(required = false) Long storeId,
            @RequestParam(required = false) String method,
            @RequestParam(required = false) Long customerId,
            @RequestParam(required = false) Long supplierId,
            @RequestParam(required = false) String direction) {
        return reportService.paymentMovementReport(from, to, storeId, method, customerId, supplierId, direction);
    }

    @GetMapping("/expense")
    @PreAuthorize(FINANCE)
    public ReportDtos.ExpenseReportResponse expenseReport(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
            @RequestParam(required = false) Long categoryId,
            @RequestParam(required = false) String status,
            @RequestParam(required = false) String method) {
        return reportService.expenseReport(from, to, categoryId, status, method);
    }

    /**
     * Profit &amp; Loss: sales revenue (tax excluded, net of refunds) + other income, minus COGS
     * (historical cost snapshots), minus operating expenses. Purchases are not in it — see
     * {@code /purchase-cost}. [includeDailyPurchases] (default true) expenses daily purchases.
     */
    @GetMapping("/profit-loss")
    @PreAuthorize(PROFIT)
    public FinancialReportDtos.ProfitLossResponse profitLossReport(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
            @RequestParam(defaultValue = "true") boolean includeDailyPurchases,
            @RequestParam(required = false) String profitMode) {
        return financialReportService.profitLoss(from, to, includeDailyPurchases, profitMode);
    }

    /** Cost of goods sold per sale line, from the cost frozen when the sale was made. */
    @GetMapping("/cogs")
    @PreAuthorize(PROFIT)
    public FinancialReportDtos.CogsReportResponse cogsReport(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
            @RequestParam(required = false) Long productId,
            @RequestParam(required = false) Long categoryId,
            @RequestParam(required = false) Long storeId,
            @RequestParam(required = false) String channel) {
        return financialReportService.cogs(from, to, productId, categoryId, storeId, channel);
    }

    /** Sales revenue and other income, kept apart, with channel (POS / QR / WAITER) and cash-vs-owed. */
    @GetMapping("/income")
    @PreAuthorize(FINANCE)
    public FinancialReportDtos.IncomeReportResponse incomeReport(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
            @RequestParam(required = false) String channel) {
        return financialReportService.income(from, to, channel);
    }

    /** Revenue, COGS, gross profit and margin by day, product, category, channel and store. */
    @GetMapping("/gross-profit")
    @PreAuthorize(PROFIT)
    public FinancialReportDtos.GrossProfitResponse grossProfitReport(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to) {
        return financialReportService.grossProfit(from, to);
    }

    /**
     * What purchasing cost: per supplier (ordered, received, billed, paid,
     * outstanding), per day, and in total, with the day-to-day purchases (no
     * supplier) added in. [costBasis] is BILLED (default) or RECEIVED.
     */
    @GetMapping("/purchase-cost")
    @PreAuthorize(PROFIT)
    public ReportDtos.PurchaseCostReportResponse purchaseCost(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
            @RequestParam(defaultValue = "RECEIVED") String costBasis) {
        return purchaseCostReportService.purchaseCost(from, to, CostBasis.parse(costBasis));
    }

    @GetMapping(value = "/daily.csv", produces = "text/csv")
    @PreAuthorize(DAILY_EXPORT)
    public String dailyCsv(@RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date) {
        ReportDtos.DailyReportResponse report = reportService.dailyReport(date);
        StringBuilder sb = new StringBuilder();
        sb.append("date,gross_sales,net_sales,sales_count\n");
        sb.append(report.getSummary().getDate()).append(",")
                .append(report.getSummary().getGrossSales()).append(",")
                .append(report.getSummary().getNetSales()).append(",")
                .append(report.getSummary().getSalesCount()).append("\n");
        return sb.toString();
    }

    @GetMapping(value = "/top-products.csv", produces = "text/csv")
    @PreAuthorize(SALES_EXPORT)
    public String topProductsCsv(@RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date) {
        ReportDtos.DailyReportResponse report = reportService.dailyReport(date);
        StringBuilder sb = new StringBuilder();
        sb.append("product_id,name_en,name_km,quantity,total\n");
        for (ReportDtos.TopProduct p : report.getTopProducts()) {
            sb.append(p.getProductId()).append(",")
                    .append(p.getNameEn()).append(",")
                    .append(p.getNameKm()).append(",")
                    .append(p.getQuantity()).append(",")
                    .append(p.getTotal()).append("\n");
        }
        return sb.toString();
    }

    @GetMapping(value = "/cashiers.csv", produces = "text/csv")
    @PreAuthorize(SALES_EXPORT)
    public String cashiersCsv(@RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date) {
        ReportDtos.DailyReportResponse report = reportService.dailyReport(date);
        StringBuilder sb = new StringBuilder();
        sb.append("cashier_id,cashier_name,sales_total,sales_count\n");
        for (ReportDtos.CashierPerformance c : report.getCashiers()) {
            sb.append(c.getCashierId()).append(",")
                    .append(c.getCashierName()).append(",")
                    .append(c.getSalesTotal()).append(",")
                    .append(c.getSalesCount()).append("\n");
        }
        return sb.toString();
    }

    @GetMapping("/tax")
    @PreAuthorize(TAXES)
    public ReportDtos.TaxReport tax(@RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date) {
        return reportService.taxReport(date);
    }

    @GetMapping("/payables")
    @PreAuthorize(FINANCE)
    public java.util.List<ReportDtos.PayableSummary> payables() {
        return reportService.payables();
    }

    @GetMapping("/monthly")
    @PreAuthorize(SALES)
    public java.util.List<ReportDtos.MonthlySales> monthly(@RequestParam int year) {
        return reportService.monthlySales(year);
    }

    @GetMapping("/top-products")
    @PreAuthorize(SALES)
    public java.util.List<ReportDtos.TopProduct> topProducts(
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to) {
        if (from != null && to != null) {
            return reportService.topProductsByRange(from, to);
        }
        return reportService.dailyReport(date).getTopProducts();
    }

    @GetMapping("/payment-mix")
    @PreAuthorize(SALES)
    public Page<ReportDtos.PaymentBreakdown> paymentMix(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
            @RequestParam(required = false) Integer fromHour,
            @RequestParam(required = false) Integer toHour,
            @RequestParam(required = false) Long employeeId,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return reportService.paymentMixByRange(from, to, fromHour, toHour, employeeId, page, size);
    }

    @GetMapping("/cashier-performance")
    @PreAuthorize(STAFF)
    public Page<ReportDtos.CashierPerformance> cashierPerformance(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
            @RequestParam(required = false) Integer fromHour,
            @RequestParam(required = false) Integer toHour,
            @RequestParam(required = false) Long employeeId,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return reportService.cashierPerformance(from, to, fromHour, toHour, employeeId, page, size);
    }

    @GetMapping("/inventory-valuation")
    @PreAuthorize(INVENTORY_COST)
    public com.kaknnea.pos.dto.InventoryDtos.StockValuationResponse inventoryValuation(
            @RequestParam(required = false) Long storeId) {
        // Only the stores the caller may see: every store for an owner / all-stores caller, else their own stores; a store id the
        // caller may not use is a 403 (StoreAccessService#resolveReadScope).
        var scope = storeAccess.resolveReadScope(storeId);
        return scope.allStores() ? inventoryService.valuation((Long) null) : inventoryService.valuationForStores(scope.storeIds());
    }

    @GetMapping("/category-performance")
    @PreAuthorize(SALES)
    public Page<ReportDtos.CategoryPerformance> categoryPerformance(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
            @RequestParam(required = false) Integer fromHour,
            @RequestParam(required = false) Integer toHour,
            @RequestParam(required = false) Long employeeId,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return reportService.categoryPerformance(from, to, fromHour, toHour, employeeId, page, size);
    }

    @GetMapping("/stock-movements")
    @PreAuthorize(INVENTORY)
    public java.util.List<ReportDtos.StockMovementRow> stockMovements(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to) {
        return reportService.stockMovements(from, to);
    }

    @GetMapping("/audit-trail")
    @PreAuthorize(AUDIT)
    public java.util.List<ReportDtos.AuditTrailRow> auditTrail(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to) {
        return reportService.auditTrailReport(from, to);
    }

    @GetMapping("/audit-category")
    @PreAuthorize(AUDIT)
    public java.util.List<ReportDtos.AuditTrailRow> auditCategory(
            @RequestParam String category,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to) {
        return reportService.auditCategoryReport(category, from, to);
    }

    @GetMapping("/login-history")
    @PreAuthorize(AUDIT)
    public java.util.List<ReportDtos.LoginHistoryRow> loginHistory(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to) {
        return reportService.loginHistoryReport(from, to);
    }

    @GetMapping("/stock-adjustments-audit")
    @PreAuthorize(INVENTORY_STRICT)
    public java.util.List<ReportDtos.StockAdjustmentAuditRow> stockAdjustmentsAudit(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to) {
        return reportService.stockAdjustmentAuditReport(from, to);
    }

    @GetMapping("/stock-count-variance")
    @PreAuthorize(INVENTORY_STRICT)
    public java.util.List<ReportDtos.StockCountVarianceRow> stockCountVariance(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to) {
        return reportService.stockCountVarianceReport(from, to);
    }

    @GetMapping("/cash-adjustments")
    @PreAuthorize(FINANCE)
    public java.util.List<ReportDtos.CashAdjustmentRow> cashAdjustments(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to) {
        return reportService.cashAdjustmentReport(from, to);
    }

    @GetMapping(value = "/stock-movements.csv", produces = "text/csv")
    @PreAuthorize(INVENTORY_EXPORT)
    public String stockMovementsCsv(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to) {
        var movements = reportService.stockMovements(from, to);
        StringBuilder sb = new StringBuilder();
        sb.append(
                "date,product_id,product_name_en,product_name_km,movement_type,quantity,balance,reference,created_at\n");
        for (ReportDtos.StockMovementRow m : movements) {
            sb.append(m.getCreatedAt()).append(",")
                    .append(m.getProductId()).append(",")
                    .append("\"").append(m.getProductNameEn().replace("\"", "\"\"")).append("\",")
                    .append("\"").append(m.getProductNameEn().replace("\"", "\"\"")).append("\",")
                    .append(m.getMovementType()).append(",")
                    .append(m.getQuantity()).append(",")
                    .append("0").append(",")
                    .append("\"").append("").append("\",")
                    .append(m.getCreatedAt()).append("\n");
        }
        return sb.toString();
    }

    @GetMapping("/shift-summary")
    @PreAuthorize(DAILY)
    public Map<String, Object> shiftSummary(@RequestParam Long shiftId) {
        return reportService.getShiftSummary(shiftId);
    }
}
