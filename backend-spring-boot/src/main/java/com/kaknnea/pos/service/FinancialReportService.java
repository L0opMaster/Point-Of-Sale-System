package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Expense;
import com.kaknnea.pos.domain.EmployeeExpense;
import com.kaknnea.pos.domain.GoodsReceipt;
import com.kaknnea.pos.domain.OtherIncome;
import com.kaknnea.pos.domain.PayrollRun;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.PurchaseOrder;
import com.kaknnea.pos.domain.PurchaseReturn;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.SupplierInvoice;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.GoodsReceiptRepository;
import com.kaknnea.pos.repository.PurchaseOrderRepository;
import com.kaknnea.pos.repository.PurchaseReturnRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.SupplierInvoiceRepository;
import com.kaknnea.pos.dto.FinancialReportDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.domain.Payment;
import com.kaknnea.pos.repository.CustomerCreditAllocationRepository;
import com.kaknnea.pos.repository.DailyPurchaseRepository;
import com.kaknnea.pos.repository.EmployeeExpenseRepository;
import com.kaknnea.pos.repository.ExpenseRepository;
import com.kaknnea.pos.repository.OtherIncomeRepository;
import com.kaknnea.pos.repository.PaymentRepository;
import com.kaknnea.pos.repository.PayrollRunRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.util.BusinessTime;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;
import org.springframework.data.domain.Sort;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * The financial reports: Profit &amp; Loss, COGS, Income and Gross Profit.
 *
 * <h3>Definitions</h3>
 * <pre>
 *   Sales revenue    = finalized sales (PAID, CREDIT, and refunded ones netted), tax excluded,
 *                      recognized when the sale is finalized — NOT when cash arrives.
 *   Other income     = APPROVED other_incomes rows. Shown separately, never mixed into sales.
 *   COGS             = sale_lines.cost_price_at_sale x (quantity - refundedQuantity)
 *   Gross profit     = sales revenue - COGS
 *   Operating exp.   = APPROVED expenses + payroll runs (APPROVED/PAID, gross) + employee
 *                      expense claims (APPROVED/PAID) + daily purchases (optional)
 *   Net profit       = gross profit + other income - operating expenses
 *   Gross margin %   = gross profit / sales revenue
 *   Net margin %     = net profit / total income (sales revenue + other income)
 * </pre>
 *
 * <p>Purchases (supplier bills, goods receipts) and supplier payments are NOT part of
 * profit: stock bought is an asset until it is sold, and it reaches profit through
 * COGS. Customer repayments of credit sales are cash, never revenue. See
 * {@link PurchaseCostReportService} for what purchasing cost.
 *
 * <p>Cost method: the system keeps one weighted-average {@code products.cost} per
 * product (global across stores), and each sale line freezes that figure when its stock
 * is deducted. This is a weighted-average snapshot, not FIFO and not per-store cost.
 *
 * <p>Currency: sales, expenses, income and payroll are all stored as plain amounts in
 * the shop's base currency (the exchange rate stored on a sale is only for printing the
 * KHR equivalent on receipts), so nothing here converts currencies.
 *
 * <p>Dates are business dates in {@link BusinessTime#ZONE}.
 */
@Service
@Transactional(readOnly = true)
public class FinancialReportService {

    public static final String COST_METHOD = "WEIGHTED_AVERAGE_SNAPSHOT";
    private static final Set<String> COUNTED_STATUSES = Set.of("APPROVED", "PAID");

    private final SaleRepository saleRepository;
    private final ExpenseRepository expenseRepository;
    private final OtherIncomeRepository otherIncomeRepository;
    private final PayrollRunRepository payrollRunRepository;
    private final EmployeeExpenseRepository employeeExpenseRepository;
    private final DailyPurchaseRepository dailyPurchaseRepository;
    private final PaymentRepository paymentRepository;
    private final CustomerCreditAllocationRepository allocationRepository;

    public FinancialReportService(
            SaleRepository saleRepository,
            ExpenseRepository expenseRepository,
            OtherIncomeRepository otherIncomeRepository,
            PayrollRunRepository payrollRunRepository,
            EmployeeExpenseRepository employeeExpenseRepository,
            DailyPurchaseRepository dailyPurchaseRepository,
            PaymentRepository paymentRepository,
            CustomerCreditAllocationRepository allocationRepository) {
        this.saleRepository = saleRepository;
        this.expenseRepository = expenseRepository;
        this.otherIncomeRepository = otherIncomeRepository;
        this.payrollRunRepository = payrollRunRepository;
        this.employeeExpenseRepository = employeeExpenseRepository;
        this.dailyPurchaseRepository = dailyPurchaseRepository;
        this.paymentRepository = paymentRepository;
        this.allocationRepository = allocationRepository;
    }

    // ── Profit & Loss ────────────────────────────────────────────────────

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private BusinessSettingsRepository businessSettingsRepository;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private PurchaseOrderRepository purchaseOrderRepository;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private GoodsReceiptRepository goodsReceiptRepository;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private SupplierInvoiceRepository supplierInvoiceRepository;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private PurchaseReturnRepository purchaseReturnRepository;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private StockItemRepository stockItemRepository;

    public FinancialReportDtos.ProfitLossResponse profitLoss(LocalDate from, LocalDate to, boolean includeDailyPurchases) {
        return profitLoss(from, to, includeDailyPurchases, null);
    }

    public FinancialReportDtos.ProfitLossResponse profitLoss(
            LocalDate from, LocalDate to, boolean includeDailyPurchases, String profitModeArg) {
        validate(from, to);
        String profitMode = resolveProfitMode(profitModeArg);
        boolean purchasesMode = "PURCHASES".equals(profitMode);
        List<SaleFinancials.SaleFigures> sales = salesIn(from, to);

        Map<LocalDate, BigDecimal> otherIncomeByDay = new TreeMap<>();
        BigDecimal otherIncome = BigDecimal.ZERO;
        for (OtherIncome income : otherIncomeRepository.findAllByActiveTrueAndIncomeDateBetween(
                from, to, Sort.by("incomeDate", "id"))) {
            if (isApproved(income.getStatus()) && inScope(income.getStore())) {
                otherIncomeByDay.merge(income.getIncomeDate(), nz(income.getAmount()), BigDecimal::add);
                otherIncome = otherIncome.add(nz(income.getAmount()));
            }
        }

        Map<LocalDate, BigDecimal> opexByDay = new TreeMap<>();
        Map<String, FinancialReportDtos.AmountBucket> expenseBuckets = new LinkedHashMap<>();
        BigDecimal expenses = BigDecimal.ZERO;
        for (Expense expense : expenseRepository.findAllByActiveTrueAndExpenseDateBetween(
                from, to, Sort.by("expenseDate", "id"))) {
            if (!isApproved(expense.getStatus()) || !inScope(expense.getStore())) {
                continue;
            }
            BigDecimal amount = nz(expense.getAmount());
            expenses = expenses.add(amount);
            opexByDay.merge(expense.getExpenseDate(), amount, BigDecimal::add);
            String key = expense.getCategory() == null ? "uncategorized" : "category-" + expense.getCategory().getId();
            addBucket(expenseBuckets, key,
                    expense.getCategory() == null ? "Uncategorized" : expense.getCategory().getNameEn(),
                    expense.getCategory() == null ? "គ្មានប្រភេទ" : expense.getCategory().getNameKm(),
                    amount);
        }

        BigDecimal payroll = BigDecimal.ZERO;
        for (PayrollRun run : payrollRunRepository.findAllByActiveTrue(Sort.by("payDate", "id"))) {
            if (inRange(run.getPayDate(), from, to) && COUNTED_STATUSES.contains(upper(run.getStatus())) && inScope(run.getStore())) {
                BigDecimal amount = nz(run.getTotalGross());
                payroll = payroll.add(amount);
                opexByDay.merge(run.getPayDate(), amount, BigDecimal::add);
                addBucket(expenseBuckets, "payroll", "Payroll", "ប្រាក់ខែបុគ្គលិក", amount);
            }
        }

        BigDecimal employeeExpenses = BigDecimal.ZERO;
        for (EmployeeExpense claim : employeeExpenseRepository.findAllByActiveTrue(Sort.by("expenseDate", "id"))) {
            if (inRange(claim.getExpenseDate(), from, to) && COUNTED_STATUSES.contains(upper(claim.getStatus())) && inScope(claim.getStore())) {
                BigDecimal amount = nz(claim.getAmount());
                employeeExpenses = employeeExpenses.add(amount);
                opexByDay.merge(claim.getExpenseDate(), amount, BigDecimal::add);
                addBucket(expenseBuckets, "employee-expenses", "Employee expenses", "ចំណាយបុគ្គលិក", amount);
            }
        }

        BigDecimal dailyPurchases = BigDecimal.ZERO;
        if (includeDailyPurchases) {
            for (var purchase : dailyPurchaseRepository
                    .findByActiveTrueAndPurchaseDateBetweenOrderByPurchaseDateDescIdDesc(from, to)) {
                if (!inScope(purchase.getStore())) {
                    continue;
                }
                BigDecimal amount = nz(purchase.getTotalPrice());
                dailyPurchases = dailyPurchases.add(amount);
                opexByDay.merge(purchase.getPurchaseDate(), amount, BigDecimal::add);
                addBucket(expenseBuckets, "daily-purchases", "Daily purchases", "ការទិញប្រចាំថ្ងៃ", amount);
            }
        }

        BigDecimal supplierPurchases = BigDecimal.ZERO;
        Map<LocalDate, BigDecimal> supplierPurchasesByDay = new TreeMap<>();
        Map<Long, BigDecimal> supplierPurchasesByStore = new LinkedHashMap<>();
        if (purchasesMode) {
            for (GoodsReceipt receipt : receivedIn(from, to)) {
                BigDecimal amount = nz(receipt.getTotalAmount());
                LocalDate day = receipt.getReceivedAt() != null
                        ? BusinessTime.dateOf(receipt.getReceivedAt())
                        : (receipt.getCreatedAt() != null ? BusinessTime.dateOf(receipt.getCreatedAt()) : from);
                Long stId = receipt.getStore() == null ? -1L : receipt.getStore().getId();
                supplierPurchasesByStore.merge(stId, amount, BigDecimal::add);
                if (inScope(receipt.getStore())) {
                    supplierPurchases = supplierPurchases.add(amount);
                    supplierPurchasesByDay.merge(day, amount, BigDecimal::add);
                    opexByDay.merge(day, amount, BigDecimal::add);
                }
            }
            for (PurchaseReturn ret : returnsIn(from, to)) {
                BigDecimal amount = nz(ret.getTotalAmount());
                LocalDate day = ret.getReturnDate() != null ? ret.getReturnDate() : from;
                Long stId = ret.getStore() == null ? -1L : ret.getStore().getId();
                supplierPurchasesByStore.merge(stId, amount.negate(), BigDecimal::add);
                if (inScope(ret.getStore())) {
                    supplierPurchases = supplierPurchases.subtract(amount);
                    supplierPurchasesByDay.merge(day, amount.negate(), BigDecimal::add);
                    opexByDay.merge(day, amount.negate(), BigDecimal::add);
                }
            }
            if (supplierPurchases.signum() != 0) {
                addBucket(expenseBuckets, "supplier-purchases", "Supplier purchases", "ការទិញពីអ្នកផ្គត់ផ្គង់",
                        supplierPurchases);
            }
        }

        Totals t = totalsOf(sales);
        BigDecimal effectiveCogs = purchasesMode ? BigDecimal.ZERO : t.cogs;
        BigDecimal operatingExpenses = expenses.add(payroll).add(employeeExpenses).add(dailyPurchases)
                .add(supplierPurchases);
        BigDecimal grossProfit = t.revenue.subtract(effectiveCogs);
        BigDecimal totalIncome = t.revenue.add(otherIncome);
        BigDecimal netProfit = grossProfit.add(otherIncome).subtract(operatingExpenses);

        FinancialReportDtos.ProfitLossTotals totals = new FinancialReportDtos.ProfitLossTotals();
        totals.setSaleCount(sales.size());
        totals.setRevenueBeforeRefunds(t.revenueBeforeRefund);
        totals.setRefundedRevenue(t.refunded);
        totals.setSalesRevenue(t.revenue);
        totals.setTaxCollected(t.tax);
        totals.setOtherIncome(otherIncome);
        totals.setTotalIncome(totalIncome);
        totals.setCogs(effectiveCogs);
        totals.setGrossProfit(grossProfit);
        totals.setGrossMarginPercent(PurchaseCostMath.percent(grossProfit, t.revenue));
        totals.setExpenses(expenses);
        totals.setPayroll(payroll);
        totals.setEmployeeExpenses(employeeExpenses);
        totals.setDailyPurchases(dailyPurchases);
        totals.setDailyPurchasesIncluded(includeDailyPurchases);
        totals.setSupplierPurchases(supplierPurchases);
        totals.setOperatingExpenses(operatingExpenses);
        totals.setNetProfit(netProfit);
        totals.setNetMarginPercent(PurchaseCostMath.percent(netProfit, totalIncome));
        totals.setUncostedLines(purchasesMode ? 0 : t.uncostedLines);
        totals.setUncostedRevenue(purchasesMode ? BigDecimal.ZERO : t.uncostedRevenue);
        totals.setCostComplete(purchasesMode || t.uncostedLines == 0);

        Map<LocalDate, List<SaleFinancials.SaleFigures>> salesByDay = new TreeMap<>();
        for (SaleFinancials.SaleFigures figures : sales) {
            salesByDay.computeIfAbsent(dateOf(figures.sale()), d -> new ArrayList<>()).add(figures);
        }
        List<FinancialReportDtos.ProfitLossDayRow> daily = new ArrayList<>();
        for (LocalDate day = from; !day.isAfter(to); day = day.plusDays(1)) {
            List<SaleFinancials.SaleFigures> daySales = salesByDay.getOrDefault(day, List.of());
            Totals dt = totalsOf(daySales);
            BigDecimal dayCogs = purchasesMode ? BigDecimal.ZERO : dt.cogs;
            BigDecimal dayOther = otherIncomeByDay.getOrDefault(day, BigDecimal.ZERO);
            BigDecimal dayOpex = opexByDay.getOrDefault(day, BigDecimal.ZERO);
            FinancialReportDtos.ProfitLossDayRow row = new FinancialReportDtos.ProfitLossDayRow();
            row.setDate(day);
            row.setSaleCount(daySales.size());
            row.setSalesRevenue(dt.revenue);
            row.setOtherIncome(dayOther);
            row.setCogs(dayCogs);
            row.setGrossProfit(dt.revenue.subtract(dayCogs));
            row.setSupplierPurchases(supplierPurchasesByDay.getOrDefault(day, BigDecimal.ZERO));
            row.setOperatingExpenses(dayOpex);
            row.setNetProfit(dt.revenue.subtract(dayCogs).add(dayOther).subtract(dayOpex));
            daily.add(row);
        }

        FinancialReportDtos.ProfitLossResponse response = new FinancialReportDtos.ProfitLossResponse();
        response.setFromDate(from);
        response.setToDate(to);
        response.setTimezone(BusinessTime.ZONE.getId());
        response.setCostMethod(COST_METHOD);
        response.setProfitMode(profitMode);
        response.setTotals(totals);
        response.setInventoryContext(buildInventoryContext(from, to));
        response.setDaily(daily);
        response.setExpenseByCategory(expenseBuckets.values().stream()
                .sorted(Comparator.comparing(FinancialReportDtos.AmountBucket::getAmount).reversed())
                .toList());
        addStoreSections(response, from, to, includeDailyPurchases, purchasesMode, supplierPurchasesByStore);
        return response;
    }

    // ── per store: the store's own figures, the company-wide rows apart, and the combined breakdown ──

    /** The figures of every store and of the rows with no store, over the whole period (the parts a combined report is the sum of). */
    private Map<Long, FinancialReportDtos.StoreSection> sectionsByStore(
            LocalDate from,
            LocalDate to,
            boolean includeDailyPurchases,
            boolean purchasesMode,
            Map<Long, BigDecimal> supplierPurchasesByStore) {
        Map<Long, FinancialReportDtos.StoreSection> sections = new LinkedHashMap<>();
        java.util.function.Function<Long, FinancialReportDtos.StoreSection> section = id -> sections.computeIfAbsent(id == null ? -1L : id, k -> {
            FinancialReportDtos.StoreSection sec = new FinancialReportDtos.StoreSection();
            sec.setStoreId(id);
            return sec;
        });
        Map<Long, List<SaleFinancials.SaleFigures>> salesByStore = new LinkedHashMap<>();
        for (SaleFinancials.SaleFigures f : allSalesIn(from, to)) {
            salesByStore.computeIfAbsent(storeIdOf(f.sale()) == null ? -1L : storeIdOf(f.sale()), k -> new ArrayList<>()).add(f);
        }
        salesByStore.forEach((key, list) -> {
            Totals t = totalsOf(list);
            FinancialReportDtos.StoreSection sec = section.apply(key == -1L ? null : key);
            sec.setSaleCount(list.size());
            sec.setSalesRevenue(t.revenue);
            sec.setCogs(purchasesMode ? BigDecimal.ZERO : t.cogs);
        });
        for (OtherIncome income : otherIncomeRepository.findAllByActiveTrueAndIncomeDateBetween(from, to, Sort.by("incomeDate", "id"))) {
            if (isApproved(income.getStatus())) {
                FinancialReportDtos.StoreSection sec = section.apply(income.getStore() == null ? null : income.getStore().getId());
                sec.setOtherIncome(sec.getOtherIncome().add(nz(income.getAmount())));
            }
        }
        for (Expense expense : expenseRepository.findAllByActiveTrueAndExpenseDateBetween(from, to, Sort.by("expenseDate", "id"))) {
            if (isApproved(expense.getStatus())) {
                FinancialReportDtos.StoreSection sec = section.apply(expense.getStore() == null ? null : expense.getStore().getId());
                sec.setExpenses(sec.getExpenses().add(nz(expense.getAmount())));
            }
        }
        for (PayrollRun run : payrollRunRepository.findAllByActiveTrue(Sort.by("payDate", "id"))) {
            if (inRange(run.getPayDate(), from, to) && COUNTED_STATUSES.contains(upper(run.getStatus()))) {
                FinancialReportDtos.StoreSection sec = section.apply(run.getStore() == null ? null : run.getStore().getId());
                sec.setPayroll(sec.getPayroll().add(nz(run.getTotalGross())));
            }
        }
        for (EmployeeExpense claim : employeeExpenseRepository.findAllByActiveTrue(Sort.by("expenseDate", "id"))) {
            if (inRange(claim.getExpenseDate(), from, to) && COUNTED_STATUSES.contains(upper(claim.getStatus()))) {
                FinancialReportDtos.StoreSection sec = section.apply(claim.getStore() == null ? null : claim.getStore().getId());
                sec.setEmployeeExpenses(sec.getEmployeeExpenses().add(nz(claim.getAmount())));
            }
        }
        if (includeDailyPurchases) {
            for (var purchase : dailyPurchaseRepository.findByActiveTrueAndPurchaseDateBetweenOrderByPurchaseDateDescIdDesc(from, to)) {
                FinancialReportDtos.StoreSection sec = section.apply(purchase.getStore() == null ? null : purchase.getStore().getId());
                sec.setDailyPurchases(sec.getDailyPurchases().add(nz(purchase.getTotalPrice())));
            }
        }
        if (purchasesMode) {
            supplierPurchasesByStore.forEach((key, amount) -> {
                FinancialReportDtos.StoreSection sec = section.apply(key == -1L ? null : key);
                sec.setSupplierPurchases(sec.getSupplierPurchases().add(amount));
            });
        }
        sections.values().forEach(sec -> {
            sec.setGrossProfit(sec.getSalesRevenue().subtract(sec.getCogs()));
            sec.setOperatingExpenses(sec.getExpenses().add(sec.getPayroll()).add(sec.getEmployeeExpenses())
                    .add(sec.getDailyPurchases()).add(sec.getSupplierPurchases()));
            sec.setNetProfit(sec.getGrossProfit().add(sec.getOtherIncome()).subtract(sec.getOperatingExpenses()));
        });
        return sections;
    }

    private void addStoreSections(
            FinancialReportDtos.ProfitLossResponse response,
            LocalDate from,
            LocalDate to,
            boolean includeDailyPurchases,
            boolean purchasesMode,
            Map<Long, BigDecimal> supplierPurchasesByStore) {
        Long scope = scopeStore();
        if (scope == null && !severalStores()) {
            return; // a one-store shop: the report is exactly what it always was
        }
        Map<Long, FinancialReportDtos.StoreSection> sections =
                sectionsByStore(from, to, includeDailyPurchases, purchasesMode, supplierPurchasesByStore);
        FinancialReportDtos.StoreSection companyWide = sections.getOrDefault(-1L, new FinancialReportDtos.StoreSection());
        companyWide.setStoreName("Company-wide (not allocated)");
        response.setCompanyWide(companyWide);
        if (scope != null) {
            Store store = storeRepository == null ? null : storeRepository.findById(scope).orElse(null);
            response.setStoreId(scope);
            response.setStoreName(store == null ? null : store.getName());
            return;
        }
        List<FinancialReportDtos.StoreSection> byStore = new ArrayList<>();
        for (Store store : storeRepository.findAll()) {
            FinancialReportDtos.StoreSection sec = sections.getOrDefault(store.getId(), new FinancialReportDtos.StoreSection());
            sec.setStoreId(store.getId());
            sec.setStoreName(store.getName());
            byStore.add(sec);
        }
        response.setByStore(byStore);
    }

    private String resolveProfitMode(String requested) {
        if (requested != null && !requested.isBlank()) {
            String upperMode = requested.trim().toUpperCase(Locale.ROOT);
            if (!"COGS".equals(upperMode) && !"PURCHASES".equals(upperMode)) {
                throw new ApiException("profitMode must be COGS or PURCHASES");
            }
            return upperMode;
        }
        if (businessSettingsRepository != null) {
            String stored = businessSettingsRepository.findAll().stream()
                    .findFirst()
                    .map(BusinessSettings::getProfitCalculationMode)
                    .orElse("COGS");
            return "PURCHASES".equalsIgnoreCase(stored) ? "PURCHASES" : "COGS";
        }
        return "COGS";
    }

    private List<GoodsReceipt> receivedIn(LocalDate from, LocalDate to) {
        if (goodsReceiptRepository == null) {
            return List.of();
        }
        java.time.Instant start = BusinessTime.startOfDay(from);
        java.time.Instant end = BusinessTime.endExclusive(to);
        return goodsReceiptRepository.findReportReceipts(start, end).stream()
                .filter(r -> r.getStatus() == null || !Set.of("VOID", "CANCELLED").contains(upper(r.getStatus())))
                .toList();
    }

    private List<PurchaseReturn> returnsIn(LocalDate from, LocalDate to) {
        if (purchaseReturnRepository == null) {
            return List.of();
        }
        return purchaseReturnRepository.findAllByReturnDateBetween(from, to).stream()
                .filter(pr -> pr.getStatus() == null || "POSTED".equalsIgnoreCase(pr.getStatus()))
                .toList();
    }

    private FinancialReportDtos.InventoryContext buildInventoryContext(LocalDate from, LocalDate to) {
        FinancialReportDtos.InventoryContext ctx = new FinancialReportDtos.InventoryContext();
        java.time.Instant start = BusinessTime.startOfDay(from);
        java.time.Instant end = BusinessTime.endExclusive(to);
        if (purchaseOrderRepository != null) {
            BigDecimal ordered = purchaseOrderRepository.findReportOrders(start, end).stream()
                    .filter(o -> !"CANCELLED".equalsIgnoreCase(o.getStatus()) && inScope(o.getStore()))
                    .map(o -> nz(o.getTotalAmount()))
                    .reduce(BigDecimal.ZERO, BigDecimal::add);
            ctx.setOrderedValue(ordered);
        }
        BigDecimal received = receivedIn(from, to).stream()
                .filter(r -> inScope(r.getStore()))
                .map(r -> nz(r.getTotalAmount()))
                .reduce(BigDecimal.ZERO, BigDecimal::add);
        BigDecimal returned = returnsIn(from, to).stream()
                .filter(r -> inScope(r.getStore()))
                .map(r -> nz(r.getTotalAmount()))
                .reduce(BigDecimal.ZERO, BigDecimal::add);
        ctx.setReceivedValue(received.subtract(returned));
        if (supplierInvoiceRepository != null) {
            Set<String> skipped = Set.of("DRAFT", "VOID", "CANCELLED");
            List<SupplierInvoice> bills = supplierInvoiceRepository.findReportInvoices(from, to).stream()
                    .filter(i -> (i.getStatus() == null || !skipped.contains(upper(i.getStatus()))) && inScope(i.getStore()))
                    .toList();
            ctx.setBilledValue(bills.stream().map(i -> nz(i.getTotalAmount())).reduce(BigDecimal.ZERO, BigDecimal::add));
            ctx.setPaidValue(bills.stream().map(i -> nz(i.getPaidAmount())).reduce(BigDecimal.ZERO, BigDecimal::add));
            ctx.setOutstandingValue(bills.stream().map(i -> nz(i.getOutstandingAmount())).reduce(BigDecimal.ZERO, BigDecimal::add));
        }
        if (stockItemRepository != null) {
            Long scope = scopeStore();
            List<StockItem> stockItems = scope != null
                    ? stockItemRepository.findAllByStoreId(scope)
                    : stockItemRepository.findAll();
            BigDecimal stockVal = stockItems.stream()
                    .filter(si -> inScope(si.getStore()) && si.getProduct() != null && si.getProduct().getCost() != null)
                    .map(si -> si.getProduct().getCost().multiply(nz(si.getQuantity())))
                    .reduce(BigDecimal.ZERO, BigDecimal::add);
            ctx.setStockValuation(stockVal);
        }
        return ctx;
    }

    /** The store this request's report is limited to (null outside a store-scoped report request). */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private ReportStoreScope reportStoreScope;

    // ── COGS ─────────────────────────────────────────────────────────────

    public FinancialReportDtos.CogsReportResponse cogs(
            LocalDate from, LocalDate to, Long productId, Long categoryId, Long storeIdArg, String channel) {
        final Long storeId = reportStoreScope == null ? storeIdArg : reportStoreScope.effective(storeIdArg);
        validate(from, to);
        String wantedChannel = normalizeChannelFilter(channel);
        List<FinancialReportDtos.CogsRow> rows = new ArrayList<>();
        List<SaleFinancials.SaleFigures> kept = new ArrayList<>();
        for (SaleFinancials.SaleFigures figures : salesIn(from, to)) {
            Sale sale = figures.sale();
            if (!matchesStore(sale, storeId) || !matchesChannel(sale, wantedChannel)) {
                continue;
            }
            for (SaleFinancials.LineFigures line : figures.lines()) {
                Product product = line.line().getProduct();
                if (productId != null && !productId.equals(product.getId())) {
                    continue;
                }
                if (categoryId != null && (product.getCategory() == null
                        || !categoryId.equals(product.getCategory().getId()))) {
                    continue;
                }
                rows.add(cogsRow(sale, line));
            }
            kept.add(figures);
        }
        rows.sort(Comparator.comparing(FinancialReportDtos.CogsRow::getDate)
                .thenComparing(FinancialReportDtos.CogsRow::getSaleId, Comparator.nullsLast(Comparator.naturalOrder()))
                .reversed());

        FinancialReportDtos.CogsTotals totals = new FinancialReportDtos.CogsTotals();
        BigDecimal revenue = BigDecimal.ZERO;
        BigDecimal cogs = BigDecimal.ZERO;
        BigDecimal uncostedRevenue = BigDecimal.ZERO;
        int uncosted = 0;
        for (FinancialReportDtos.CogsRow row : rows) {
            revenue = revenue.add(row.getRevenue());
            cogs = cogs.add(row.getCogs());
            if (!row.isCostKnown()) {
                uncosted++;
                uncostedRevenue = uncostedRevenue.add(row.getRevenue());
            }
        }
        fillCogsTotals(totals, rows.size(), revenue, cogs, uncosted, uncostedRevenue);

        FinancialReportDtos.CogsReportResponse response = new FinancialReportDtos.CogsReportResponse();
        response.setFromDate(from);
        response.setToDate(to);
        response.setCostMethod(COST_METHOD);
        response.setRows(rows);
        response.setTotals(totals);
        return response;
    }

    // ── Income ───────────────────────────────────────────────────────────

    public FinancialReportDtos.IncomeReportResponse income(LocalDate from, LocalDate to, String channel) {
        validate(from, to);
        String wantedChannel = normalizeChannelFilter(channel);
        List<FinancialReportDtos.IncomeRow> rows = new ArrayList<>();
        Map<String, FinancialReportDtos.AmountBucket> byChannel = new LinkedHashMap<>();
        BigDecimal salesRevenue = BigDecimal.ZERO;
        BigDecimal tax = BigDecimal.ZERO;
        BigDecimal cash = BigDecimal.ZERO;
        BigDecimal outstanding = BigDecimal.ZERO;

        for (SaleFinancials.SaleFigures figures : salesIn(from, to)) {
            Sale sale = figures.sale();
            if (!matchesChannel(sale, wantedChannel)) {
                continue;
            }
            BigDecimal paid = nz(sale.getPaidAmount()).max(BigDecimal.ZERO);
            BigDecimal owed = "CREDIT".equalsIgnoreCase(sale.getStatus())
                    ? nz(sale.getGrandTotal()).subtract(paid).max(BigDecimal.ZERO)
                    : BigDecimal.ZERO;
            FinancialReportDtos.IncomeRow row = new FinancialReportDtos.IncomeRow();
            row.setDate(dateOf(sale));
            row.setSource("SALE");
            row.setDocumentId(sale.getId());
            row.setDocumentNumber(sale.getSaleNumber() != null ? sale.getSaleNumber() : "SALE-" + sale.getId());
            row.setChannel(channelOf(sale));
            row.setCounterparty(sale.getCustomer() == null ? "Walk-in" : sale.getCustomer().getNameEn());
            row.setStatus(sale.getStatus());
            row.setPaymentMethod(summarizeMethods(sale));
            row.setAmount(figures.netRevenue());
            row.setCashReceived(paid);
            row.setOutstanding(owed);
            row.setTax(figures.taxCollected());
            rows.add(row);
            salesRevenue = salesRevenue.add(figures.netRevenue());
            tax = tax.add(figures.taxCollected());
            cash = cash.add(paid);
            outstanding = outstanding.add(owed);
            addBucket(byChannel, channelOf(sale), channelOf(sale), channelOf(sale), figures.netRevenue());
        }

        BigDecimal otherIncome = BigDecimal.ZERO;
        if (wantedChannel == null) {
            for (OtherIncome income : otherIncomeRepository.findAllByActiveTrueAndIncomeDateBetween(
                    from, to, Sort.by("incomeDate", "id"))) {
                if (!inScope(income.getStore())) {
                    continue;
                }
                FinancialReportDtos.IncomeRow row = new FinancialReportDtos.IncomeRow();
                row.setDate(income.getIncomeDate());
                row.setSource("OTHER");
                row.setDocumentId(income.getId());
                row.setDocumentNumber(income.getIncomeNumber());
                row.setCounterparty(income.getPayerName());
                row.setCategory(income.getCategory() == null ? null : income.getCategory().getNameEn());
                row.setStatus(income.getStatus());
                row.setPaymentMethod(income.getPaymentMethod());
                row.setAmount(nz(income.getAmount()));
                rows.add(row);
                if (isApproved(income.getStatus())) {
                    otherIncome = otherIncome.add(nz(income.getAmount()));
                }
            }
            if (otherIncome.signum() != 0) {
                addBucket(byChannel, "OTHER", "Other income", "ចំណូលផ្សេងៗ", otherIncome);
            }
        }
        rows.sort(Comparator.comparing(FinancialReportDtos.IncomeRow::getDate).reversed()
                .thenComparing(FinancialReportDtos.IncomeRow::getDocumentNumber,
                        Comparator.nullsLast(Comparator.reverseOrder())));

        FinancialReportDtos.IncomeTotals totals = new FinancialReportDtos.IncomeTotals();
        totals.setSalesRevenue(salesRevenue);
        totals.setOtherIncome(otherIncome);
        totals.setTotalIncome(salesRevenue.add(otherIncome));
        totals.setTaxCollected(tax);
        totals.setCashReceivedOnSales(cash);
        totals.setReceivableOutstanding(outstanding);

        FinancialReportDtos.IncomeReportResponse response = new FinancialReportDtos.IncomeReportResponse();
        response.setFromDate(from);
        response.setToDate(to);
        response.setRows(rows);
        response.setByChannel(new ArrayList<>(byChannel.values()));
        response.setTotals(totals);
        if (wantedChannel == null) {
            fillCollections(response, from, to, creditRevenue(from, to));
        }
        Long scope = scopeStore();
        if (scope != null || severalStores()) {
            if (scope != null) {
                response.setStoreId(scope);
                response.setStoreName(storeRepository == null ? null : storeRepository.findById(scope).map(Store::getName).orElse(null));
            }
            if (scope != null) {
                FinancialReportDtos.StoreSection companyWide = new FinancialReportDtos.StoreSection();
                companyWide.setStoreName("Company-wide (not allocated)");
                for (OtherIncome income : otherIncomeRepository.findAllByActiveTrueAndIncomeDateBetween(from, to, Sort.by("incomeDate", "id"))) {
                    if (income.getStore() == null && isApproved(income.getStatus())) {
                        companyWide.setOtherIncome(companyWide.getOtherIncome().add(nz(income.getAmount())));
                    }
                }
                response.setCompanyWide(companyWide);
            }
        }
        return response;
    }

    /** Revenue of the credit sales made in the period (already part of sales revenue). */
    private BigDecimal creditRevenue(LocalDate from, LocalDate to) {
        BigDecimal total = BigDecimal.ZERO;
        for (SaleFinancials.SaleFigures figures : salesIn(from, to)) {
            if (figures.sale().getCreditIssuedAt() != null || "CREDIT".equalsIgnoreCase(figures.sale().getStatus())) {
                total = total.add(figures.netRevenue());
            }
        }
        return total;
    }

    /**
     * Customer cash by payment date, kept out of income: a customer paying a credit sale later is
     * cash received and debt reduced — the revenue was recognized on the sale date.
     */
    private void fillCollections(FinancialReportDtos.IncomeReportResponse response, LocalDate from, LocalDate to,
            BigDecimal creditSalesRevenue) {
        LocalDateTime start = BusinessTime.startOfDayStored(from);
        LocalDateTime end = BusinessTime.endExclusiveStored(to);
        List<Payment> completed = paymentRepository.findReportPayments(Payment.PaymentStatus.COMPLETED, start, end).stream()
                .filter(p -> inScope(p.getStore())).toList();
        List<Payment> refunded = paymentRepository.findReportPayments(Payment.PaymentStatus.REFUNDED, start, end).stream()
                .filter(p -> inScope(p.getStore())).toList();

        java.util.Set<Long> settlingDebt = completed.isEmpty() ? java.util.Set.of()
                : new java.util.HashSet<>(allocationRepository.findPaymentIdsWithAllocations(
                        completed.stream().map(Payment::getId).toList()));

        // Net cash change per sale using completed payments already fetched in memory (no N+1 lazy loads).
        // Payment.amount stores customer cash handed over before change; netting ensures cashPayments,
        // netPhysicalCash, immediatePayments and byMethod reflect kept cash rather than tendered cash.
        Map<Sale, List<Payment>> immediatePaymentsBySale = new java.util.IdentityHashMap<>();
        for (Payment payment : completed) {
            if (!settlingDebt.contains(payment.getId()) && payment.getSale() != null) {
                immediatePaymentsBySale.computeIfAbsent(payment.getSale(), k -> new ArrayList<>()).add(payment);
            }
        }
        Map<Payment, BigDecimal> keptByPayment = new java.util.IdentityHashMap<>();
        for (Map.Entry<Sale, List<Payment>> entry : immediatePaymentsBySale.entrySet()) {
            Sale sale = entry.getKey();
            List<Payment> salePayments = entry.getValue();
            BigDecimal handedOver = salePayments.stream().map(p -> nz(p.getAmount())).reduce(BigDecimal.ZERO, BigDecimal::add);
            BigDecimal change = nz(sale.getChangeAmount());
            if (sale.getGrandTotal() != null) {
                BigDecimal overGrandTotal = handedOver.subtract(sale.getGrandTotal());
                if (overGrandTotal.compareTo(change) > 0) {
                    change = overGrandTotal;
                }
            }
            BigDecimal targetKept = change.signum() > 0 ? handedOver.subtract(change).max(BigDecimal.ZERO) : null;
            List<BigDecimal> kept = targetKept == null
                    ? salePayments.stream().map(p -> nz(p.getAmount())).toList()
                    : PaymentNetting.keptAmounts(salePayments, targetKept);
            for (int i = 0; i < salePayments.size(); i++) {
                keptByPayment.put(salePayments.get(i), kept.get(i));
            }
        }

        BigDecimal immediate = BigDecimal.ZERO;
        BigDecimal repayments = BigDecimal.ZERO;
        BigDecimal cashPayments = BigDecimal.ZERO;
        BigDecimal nonCashPayments = BigDecimal.ZERO;
        Map<String, FinancialReportDtos.AmountBucket> byMethod = new LinkedHashMap<>();
        List<FinancialReportDtos.CollectionRow> rows = new ArrayList<>();
        for (Payment payment : completed) {
            boolean isRepayment = settlingDebt.contains(payment.getId());
            if (!isRepayment && payment.getSale() == null) {
                continue;
            }
            BigDecimal amount = isRepayment
                    ? nz(payment.getAmount())
                    : keptByPayment.getOrDefault(payment, nz(payment.getAmount()));
            String method = normalizeMethod(payment.getMethod());
            if (isCashMethod(method)) {
                cashPayments = cashPayments.add(amount);
            } else {
                nonCashPayments = nonCashPayments.add(amount);
            }
            addBucket(byMethod, method, methodLabel(method), methodLabelKm(method), amount);
            if (isRepayment) {
                repayments = repayments.add(amount);
                FinancialReportDtos.CollectionRow row = new FinancialReportDtos.CollectionRow();
                row.setDate(BusinessTime.dateOf(payment.getCreatedAt()));
                row.setReference(payment.getReferenceNumber());
                row.setCustomerName(payment.getCustomer() != null ? payment.getCustomer().getNameEn()
                        : payment.getSale() != null && payment.getSale().getCustomer() != null
                                ? payment.getSale().getCustomer().getNameEn() : null);
                row.setPaymentMethod(payment.getMethod());
                row.setAmount(amount);
                rows.add(row);
            } else {
                immediate = immediate.add(amount);
            }
        }
        BigDecimal refunds = BigDecimal.ZERO;
        BigDecimal cashRefunds = BigDecimal.ZERO;
        BigDecimal nonCashRefunds = BigDecimal.ZERO;
        for (Payment payment : refunded) {
            // Refund payouts are stored as negative REFUNDED rows; skip positive legacy cart rows marked REFUNDED.
            if (nz(payment.getAmount()).signum() >= 0) {
                continue;
            }
            BigDecimal amount = nz(payment.getAmount()).abs();
            refunds = refunds.add(amount);
            String method = normalizeMethod(payment.getMethod());
            if (isCashMethod(method)) {
                cashRefunds = cashRefunds.add(amount);
            } else {
                nonCashRefunds = nonCashRefunds.add(amount);
            }
            addBucket(byMethod, method, methodLabel(method), methodLabelKm(method), amount.negate());
        }

        FinancialReportDtos.CollectionTotals totals = new FinancialReportDtos.CollectionTotals();
        totals.setImmediatePayments(immediate);
        totals.setCreditRepayments(repayments);
        totals.setRefundsPaid(refunds);
        totals.setNetCashFromCustomers(immediate.add(repayments).subtract(refunds));
        totals.setCashPayments(cashPayments);
        totals.setNonCashPayments(nonCashPayments);
        totals.setCashRefunds(cashRefunds);
        totals.setNonCashRefunds(nonCashRefunds);
        totals.setNetPhysicalCash(cashPayments.subtract(cashRefunds));
        totals.setNetNonCash(nonCashPayments.subtract(nonCashRefunds));
        totals.setByMethod(byMethod.values().stream()
                .sorted(Comparator.comparing(FinancialReportDtos.AmountBucket::getAmount).reversed())
                .toList());
        Long scope = scopeStore();
        BigDecimal openReceivables = BigDecimal.ZERO;
        if (scope == null) {
            openReceivables = nz(saleRepository.sumOpenReceivableOutstanding());
        } else {
            for (Object[] r : saleRepository.summarizeOpenReceivablesByStore()) {
                if (r[0] != null && scope.equals(((Number) r[0]).longValue())) {
                    openReceivables = (BigDecimal) r[4];
                    break;
                }
            }
        }
        totals.setReceivableOutstandingNow(openReceivables);
        totals.setCreditSalesRevenue(creditSalesRevenue);
        response.setCollectionTotals(totals);
        response.setCollections(rows);
    }

    // ── Gross profit ─────────────────────────────────────────────────────

    public FinancialReportDtos.GrossProfitResponse grossProfit(LocalDate from, LocalDate to) {
        validate(from, to);
        Map<String, Acc> byDay = new TreeMap<>();
        Map<String, Acc> byProduct = new LinkedHashMap<>();
        Map<String, Acc> byCategory = new LinkedHashMap<>();
        Map<String, Acc> byChannel = new LinkedHashMap<>();
        Map<String, Acc> byStore = new LinkedHashMap<>();
        Acc total = new Acc("total", "total", "total");

        for (SaleFinancials.SaleFigures figures : salesIn(from, to)) {
            Sale sale = figures.sale();
            String day = dateOf(sale).toString();
            String channel = channelOf(sale);
            String store = storeName(sale);
            for (SaleFinancials.LineFigures line : figures.lines()) {
                Product product = line.line().getProduct();
                Category category = product.getCategory();
                Acc[] targets = {
                    acc(byDay, day, day, day),
                    acc(byProduct, "p" + product.getId(), product.getNameEn(), product.getNameKm()),
                    acc(byCategory, category == null ? "none" : "c" + category.getId(),
                            category == null ? "Uncategorized" : category.getNameEn(),
                            category == null ? "គ្មានប្រភេទ" : category.getNameKm()),
                    acc(byChannel, channel, channel, channel),
                    acc(byStore, store, store, store),
                    total
                };
                for (Acc acc : targets) {
                    acc.addLine(line);
                }
            }
            // Revenue that belongs to the sale, not to a product: delivery/other charges,
            // and refunds that named no items. Kept so every breakdown adds up to the total.
            BigDecimal saleLevel = figures.chargesRevenue().subtract(figures.refundNotTiedToItems());
            if (saleLevel.signum() != 0) {
                for (Acc acc : new Acc[] {
                    acc(byDay, day, day, day),
                    acc(byProduct, "other", "Delivery, charges & item-less refunds", "សេវាដឹក និងផ្សេងៗ"),
                    acc(byCategory, "other", "Delivery, charges & item-less refunds", "សេវាដឹក និងផ្សេងៗ"),
                    acc(byChannel, channel, channel, channel),
                    acc(byStore, store, store, store),
                    total
                }) {
                    acc.addRevenue(saleLevel);
                }
            }
        }

        FinancialReportDtos.GrossProfitResponse response = new FinancialReportDtos.GrossProfitResponse();
        response.setFromDate(from);
        response.setToDate(to);
        response.setCostMethod(COST_METHOD);
        FinancialReportDtos.CogsTotals totals = new FinancialReportDtos.CogsTotals();
        fillCogsTotals(totals, 0, total.revenue, total.cogs, total.uncostedLines, total.uncostedRevenue);
        response.setTotals(totals);
        response.setByDay(buckets(byDay, false));
        response.setByProduct(buckets(byProduct, true));
        response.setByCategory(buckets(byCategory, true));
        response.setByChannel(buckets(byChannel, true));
        response.setByStore(buckets(byStore, true));
        return response;
    }

    // ── helpers ──────────────────────────────────────────────────────────

    /** Every finalized sale of the period, whatever its store. */
    private List<SaleFinancials.SaleFigures> allSalesIn(LocalDate from, LocalDate to) {
        return saleRepository.findReportSalesByInvoiceDate(
                        from, to, BusinessTime.startOfDay(from), BusinessTime.endExclusive(to),
                        SaleFinancials.FINANCIAL_STATUSES)
                .stream()
                .map(SaleFinancials::of)
                .toList();
    }

    /** The sales of the period inside this request's store scope (all of them when the report is not limited to a store). */
    private List<SaleFinancials.SaleFigures> salesIn(LocalDate from, LocalDate to) {
        Long scope = scopeStore();
        if (scope == null) {
            return allSalesIn(from, to);
        }
        return allSalesIn(from, to).stream().filter(f -> scope.equals(storeIdOf(f.sale()))).toList();
    }

    // ── the store of a row ───────────────────────────────────────────────

    /** The store this request's report is limited to; null = every store (a one-store shop, an all-stores caller, or a job). */
    private Long scopeStore() {
        return reportStoreScope == null ? null : reportStoreScope.current();
    }

    private boolean inScope(Store rowStore) {
        Long scope = scopeStore();
        return scope == null || (rowStore != null && scope.equals(rowStore.getId()));
    }

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private StoreRepository storeRepository;

    private boolean severalStores() {
        return storeRepository != null && storeRepository.count() > 1;
    }

    /** The store a sale belongs to for reporting: its shift's store (or that shift's register's), else the store on the ticket / its table. */
    static Long storeIdOf(Sale sale) {
        if (sale.getShift() != null) {
            if (sale.getShift().getStore() != null) {
                return sale.getShift().getStore().getId();
            }
            if (sale.getShift().getRegister() != null && sale.getShift().getRegister().getStore() != null) {
                return sale.getShift().getRegister().getStore().getId();
            }
        }
        if (sale.getStore() != null) {
            return sale.getStore().getId();
        }
        return sale.getTable() != null && sale.getTable().getStore() != null ? sale.getTable().getStore().getId() : null;
    }

    /** Same rule as the sales reports: the invoice's order date, else the day it was created. */
    static LocalDate dateOf(Sale sale) {
        if (sale.getOrderDate() != null) {
            return sale.getOrderDate();
        }
        if (sale.getCreatedAt() != null) {
            return BusinessTime.dateOf(sale.getCreatedAt());
        }
        return BusinessTime.today();
    }

    /** POS, QR (customer self-order) or WAITER. */
    static String channelOf(Sale sale) {
        String source = sale.getOrderSource() == null ? "POS" : sale.getOrderSource().trim().toUpperCase(Locale.ROOT);
        return switch (source) {
            case "CUSTOMER", "QR", "QR_SELF_ORDER" -> "QR";
            case "" -> "POS";
            default -> source;
        };
    }

    private static String normalizeChannelFilter(String channel) {
        if (channel == null || channel.isBlank() || "ALL".equalsIgnoreCase(channel)) {
            return null;
        }
        String value = channel.trim().toUpperCase(Locale.ROOT);
        return "CUSTOMER".equals(value) ? "QR" : value;
    }

    private static boolean matchesChannel(Sale sale, String wanted) {
        return wanted == null || wanted.equals(channelOf(sale));
    }

    private static boolean matchesStore(Sale sale, Long storeId) {
        return storeId == null || storeId.equals(storeIdOf(sale));
    }

    private static String storeName(Sale sale) {
        if (sale.getShift() != null) {
            if (sale.getShift().getStore() != null) {
                return sale.getShift().getStore().getName();
            }
            if (sale.getShift().getRegister() != null && sale.getShift().getRegister().getStore() != null) {
                return sale.getShift().getRegister().getStore().getName();
            }
        }
        if (sale.getStore() != null) {
            return sale.getStore().getName();
        }
        if (sale.getTable() != null && sale.getTable().getStore() != null) {
            return sale.getTable().getStore().getName();
        }
        return "Unassigned";
    }

    private FinancialReportDtos.CogsRow cogsRow(Sale sale, SaleFinancials.LineFigures line) {
        Product product = line.line().getProduct();
        FinancialReportDtos.CogsRow row = new FinancialReportDtos.CogsRow();
        row.setDate(dateOf(sale));
        row.setSaleId(sale.getId());
        row.setSaleNumber(sale.getSaleNumber() != null ? sale.getSaleNumber() : "SALE-" + sale.getId());
        row.setChannel(channelOf(sale));
        row.setStoreName(storeName(sale));
        row.setProductId(product.getId());
        row.setProductNameEn(product.getNameEn());
        row.setProductNameKm(product.getNameKm());
        row.setSku(product.getSku());
        row.setCategoryNameEn(product.getCategory() == null ? null : product.getCategory().getNameEn());
        row.setQuantitySold(line.soldQty());
        row.setQuantityReturned(line.returnedQty());
        row.setUnitCost(line.unitCost());
        row.setCostKnown(line.costKnown());
        row.setRevenue(line.netRevenue());
        row.setCogs(line.cogs());
        row.setGrossProfit(line.costKnown() ? line.netRevenue().subtract(line.cogs()) : null);
        return row;
    }

    private static void fillCogsTotals(FinancialReportDtos.CogsTotals totals, long lines, BigDecimal revenue,
            BigDecimal cogs, int uncosted, BigDecimal uncostedRevenue) {
        totals.setLineCount(lines);
        totals.setRevenue(revenue);
        totals.setCogs(cogs);
        totals.setGrossProfit(revenue.subtract(cogs));
        totals.setGrossMarginPercent(PurchaseCostMath.percent(revenue.subtract(cogs), revenue));
        totals.setUncostedLines(uncosted);
        totals.setUncostedRevenue(uncostedRevenue);
        totals.setCostComplete(uncosted == 0);
    }

    private static final class Totals {
        BigDecimal revenueBeforeRefund = BigDecimal.ZERO;
        BigDecimal refunded = BigDecimal.ZERO;
        BigDecimal revenue = BigDecimal.ZERO;
        BigDecimal tax = BigDecimal.ZERO;
        BigDecimal cogs = BigDecimal.ZERO;
        BigDecimal uncostedRevenue = BigDecimal.ZERO;
        int uncostedLines;
    }

    private static Totals totalsOf(List<SaleFinancials.SaleFigures> sales) {
        Totals t = new Totals();
        for (SaleFinancials.SaleFigures s : sales) {
            t.revenueBeforeRefund = t.revenueBeforeRefund.add(s.revenueBeforeRefund());
            t.refunded = t.refunded.add(s.refundedRevenue());
            t.revenue = t.revenue.add(s.netRevenue());
            t.tax = t.tax.add(s.taxCollected());
            t.cogs = t.cogs.add(s.cogs());
            t.uncostedRevenue = t.uncostedRevenue.add(s.uncostedRevenue());
            t.uncostedLines += s.uncostedLines();
        }
        return t;
    }

    private static final class Acc {
        final String key;
        final String label;
        final String labelKm;
        BigDecimal quantity = BigDecimal.ZERO;
        BigDecimal revenue = BigDecimal.ZERO;
        BigDecimal cogs = BigDecimal.ZERO;
        BigDecimal uncostedRevenue = BigDecimal.ZERO;
        int uncostedLines;

        Acc(String key, String label, String labelKm) {
            this.key = key;
            this.label = label;
            this.labelKm = labelKm;
        }

        void addLine(SaleFinancials.LineFigures line) {
            quantity = quantity.add(line.netQty());
            revenue = revenue.add(line.netRevenue());
            cogs = cogs.add(line.cogs());
            if (!line.costKnown()) {
                uncostedLines++;
                uncostedRevenue = uncostedRevenue.add(line.netRevenue());
            }
        }

        void addRevenue(BigDecimal amount) {
            revenue = revenue.add(amount);
        }
    }

    private static Acc acc(Map<String, Acc> map, String key, String label, String labelKm) {
        return map.computeIfAbsent(key, k -> new Acc(k, label, labelKm));
    }

    private static List<FinancialReportDtos.ProfitBucket> buckets(Map<String, Acc> map, boolean byProfitDesc) {
        List<FinancialReportDtos.ProfitBucket> out = new ArrayList<>();
        for (Acc acc : map.values()) {
            FinancialReportDtos.ProfitBucket b = new FinancialReportDtos.ProfitBucket();
            b.setKey(acc.key);
            b.setLabel(acc.label);
            b.setLabelKm(acc.labelKm);
            b.setQuantity(acc.quantity);
            b.setRevenue(acc.revenue);
            b.setCogs(acc.cogs);
            b.setGrossProfit(acc.revenue.subtract(acc.cogs));
            b.setGrossMarginPercent(PurchaseCostMath.percent(b.getGrossProfit(), acc.revenue));
            b.setUncostedRevenue(acc.uncostedRevenue);
            out.add(b);
        }
        if (byProfitDesc) {
            out.sort(Comparator.comparing(FinancialReportDtos.ProfitBucket::getGrossProfit).reversed());
        }
        return out;
    }

    private static void addBucket(Map<String, FinancialReportDtos.AmountBucket> map, String key, String nameEn,
            String nameKm, BigDecimal amount) {
        FinancialReportDtos.AmountBucket bucket = map.computeIfAbsent(key, k -> {
            FinancialReportDtos.AmountBucket b = new FinancialReportDtos.AmountBucket();
            b.setKey(k);
            b.setNameEn(nameEn);
            b.setNameKm(nameKm);
            b.setAmount(BigDecimal.ZERO);
            return b;
        });
        bucket.setAmount(bucket.getAmount().add(amount));
        bucket.setCount(bucket.getCount() + 1);
    }

    private static void validate(LocalDate from, LocalDate to) {
        if (from == null || to == null) {
            throw new ApiException("From and to dates are required");
        }
        if (to.isBefore(from)) {
            throw new ApiException("Date To cannot be earlier than Date From");
        }
    }

    private static boolean isApproved(String status) {
        return "APPROVED".equalsIgnoreCase(status);
    }

    private static boolean inRange(LocalDate date, LocalDate from, LocalDate to) {
        return date != null && !date.isBefore(from) && !date.isAfter(to);
    }

    private static String upper(String value) {
        return value == null ? "" : value.toUpperCase(Locale.ROOT);
    }

    private static String normalizeMethod(String raw) {
        if (raw == null || raw.isBlank()) {
            return "CASH";
        }
        return raw.trim().toUpperCase(Locale.ROOT);
    }

    private static boolean isCashMethod(String method) {
        return "CASH".equalsIgnoreCase(method);
    }

    private static String methodLabel(String method) {
        return "CASH".equals(method) ? "Cash" : method.replace('_', ' ');
    }

    private static String methodLabelKm(String method) {
        return "CASH".equals(method) ? "សាច់ប្រាក់" : method.replace('_', ' ');
    }

    private static String summarizeMethods(Sale sale) {
        if (sale.getPayments() == null || sale.getPayments().isEmpty()) {
            return null;
        }
        List<String> distinct = sale.getPayments().stream()
                .filter(p -> p.getStatus() != Payment.PaymentStatus.REFUNDED)
                .map(p -> normalizeMethod(p.getMethod()))
                .distinct()
                .toList();
        if (distinct.isEmpty()) {
            return normalizeMethod(sale.getPayments().get(0).getMethod());
        }
        return String.join(" + ", distinct);
    }

    private static BigDecimal nz(BigDecimal v) {
        return v == null ? BigDecimal.ZERO : v;
    }
}
