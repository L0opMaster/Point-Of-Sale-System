package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.domain.Payment;
import com.kaknnea.pos.domain.SaleLine;
import com.kaknnea.pos.domain.SaleDiscount;
import com.kaknnea.pos.domain.Customer;
import com.kaknnea.pos.domain.Expense;
import com.kaknnea.pos.domain.ExpenseCategory;
import com.kaknnea.pos.domain.OtherIncome;
import com.kaknnea.pos.domain.PayrollRun;
import com.kaknnea.pos.domain.EodSnapshot;
import com.kaknnea.pos.domain.EodInvoiceSnapshot;
import com.kaknnea.pos.domain.EodCollectionSummary;
import com.kaknnea.pos.domain.EodAgingSummary;
import com.kaknnea.pos.domain.EodCustomerCredit;
import com.kaknnea.pos.domain.GoodsReceipt;
import com.kaknnea.pos.domain.AuditLog;
import com.kaknnea.pos.domain.InventorySnapshot;
import com.kaknnea.pos.domain.LoginAudit;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.StockMovement;
import com.kaknnea.pos.repository.EodSnapshotRepository;
import com.kaknnea.pos.dto.ReportDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.AuditLogRepository;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.ExpenseCategoryRepository;
import com.kaknnea.pos.repository.ExpenseRepository;
import com.kaknnea.pos.repository.GoodsReceiptRepository;
import com.kaknnea.pos.repository.InventorySnapshotRepository;
import com.kaknnea.pos.repository.LoginAuditRepository;
import com.kaknnea.pos.repository.PaymentRepository;
import com.kaknnea.pos.repository.OtherIncomeRepository;
import com.kaknnea.pos.repository.PayrollRunRepository;
import com.kaknnea.pos.repository.PurchaseOrderRepository;
import com.kaknnea.pos.repository.SupplierPaymentRepository;
import com.kaknnea.pos.repository.SupplierInvoiceRepository;
import com.kaknnea.pos.util.DocumentNumberUtil;
import com.kaknnea.pos.repository.PurchaseRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StockMovementRepository;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import jakarta.persistence.EntityNotFoundException;
import com.fasterxml.jackson.databind.DeserializationFeature;
import com.fasterxml.jackson.databind.ObjectMapper;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.ZoneId;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.YearMonth;
import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.function.Supplier;
import java.util.stream.Collectors;

@Service
@Transactional(readOnly = true)
public class ReportService {
        // Include the key invoice statuses so reports show the same invoices visible in the UI
        private static final java.util.Set<String> REPORT_STATUSES = java.util.Set.of("PAID", "CREDIT");
                private static final ZoneId REPORT_ZONE = com.kaknnea.pos.util.BusinessTime.ZONE;
        private static final ObjectMapper MODIFIER_JSON_MAPPER = new ObjectMapper()
                        .configure(DeserializationFeature.FAIL_ON_UNKNOWN_PROPERTIES, false);
        private final ShiftCashService shiftCashService;

        /** Field-injected so the long constructor (and the tests that call it) stays as it is. */
        @org.springframework.beans.factory.annotation.Autowired
        private DailyFinancialReportService dailyFinancialReportService;

        private final SaleRepository saleRepository;
        private final PurchaseRepository purchaseRepository;
        private final PurchaseOrderRepository purchaseOrderRepository;
        private final GoodsReceiptRepository goodsReceiptRepository;
        private final SupplierInvoiceRepository supplierInvoiceRepository;
        private final ExpenseRepository expenseRepository;
        private final ExpenseCategoryRepository expenseCategoryRepository;
        private final OtherIncomeRepository otherIncomeRepository;
        private final PaymentRepository paymentRepository;
        private final SupplierPaymentRepository supplierPaymentRepository;
        private final StockMovementRepository stockMovementRepository;
        private final ShiftRepository shiftRepository;
        private final BusinessSettingsRepository businessSettingsRepository;
        private final PdfService pdfService;
        private final EodSnapshotRepository eodSnapshotRepository;
        private final AuditLogRepository auditLogRepository;
        private final LoginAuditRepository loginAuditRepository;
        private final InventorySnapshotRepository inventorySnapshotRepository;
        private final StockItemRepository stockItemRepository;
        private final PayrollRunRepository payrollRunRepository;
        private final com.kaknnea.pos.repository.DailyPurchaseRepository dailyPurchaseRepository;

        /** Optional (field-injected): tells credit repayments apart from sale payments in the cash view. */
        @org.springframework.beans.factory.annotation.Autowired(required = false)
        private com.kaknnea.pos.repository.CustomerCreditAllocationRepository creditAllocationRepository;

        /** The store this request's report is limited to (resolved per request, see ReportStoreScope). */
        @org.springframework.beans.factory.annotation.Autowired
        private ReportStoreScope reportStoreScope;
        @org.springframework.beans.factory.annotation.Autowired(required = false)
        private com.kaknnea.pos.repository.StoreRepository storeRepository;

        @org.springframework.beans.factory.annotation.Autowired
        private StoreScopeGuard storeScope;
        @org.springframework.beans.factory.annotation.Autowired
        private com.kaknnea.pos.security.StoreAccessService storeAccess;
        @org.springframework.beans.factory.annotation.Autowired(required = false)
        private FeatureModuleService featureModuleService;

        public ReportService(SaleRepository saleRepository, PurchaseRepository purchaseRepository,
                        PurchaseOrderRepository purchaseOrderRepository,
                        GoodsReceiptRepository goodsReceiptRepository,
                        SupplierInvoiceRepository supplierInvoiceRepository,
                        ExpenseRepository expenseRepository,
                        ExpenseCategoryRepository expenseCategoryRepository,
                        OtherIncomeRepository otherIncomeRepository,
                        PaymentRepository paymentRepository,
                        SupplierPaymentRepository supplierPaymentRepository,
                        StockMovementRepository stockMovementRepository, ShiftRepository shiftRepository,
                        BusinessSettingsRepository businessSettingsRepository, PdfService pdfService,
                        EodSnapshotRepository eodSnapshotRepository,
                        AuditLogRepository auditLogRepository,
                        LoginAuditRepository loginAuditRepository,
                        InventorySnapshotRepository inventorySnapshotRepository,
                        StockItemRepository stockItemRepository,
                        PayrollRunRepository payrollRunRepository,
                        com.kaknnea.pos.repository.DailyPurchaseRepository dailyPurchaseRepository,
                        ShiftCashService shiftCashService) {
                this.saleRepository = saleRepository;
                this.purchaseRepository = purchaseRepository;
                this.purchaseOrderRepository = purchaseOrderRepository;
                this.goodsReceiptRepository = goodsReceiptRepository;
                this.supplierInvoiceRepository = supplierInvoiceRepository;
                this.expenseRepository = expenseRepository;
                this.expenseCategoryRepository = expenseCategoryRepository;
                this.otherIncomeRepository = otherIncomeRepository;
                this.paymentRepository = paymentRepository;
                this.supplierPaymentRepository = supplierPaymentRepository;
                this.stockMovementRepository = stockMovementRepository;
                this.shiftRepository = shiftRepository;
                this.businessSettingsRepository = businessSettingsRepository;
                this.pdfService = pdfService;
                this.dailyPurchaseRepository = dailyPurchaseRepository;
                this.shiftCashService = shiftCashService;
                this.eodSnapshotRepository = eodSnapshotRepository;
                this.auditLogRepository = auditLogRepository;
                this.loginAuditRepository = loginAuditRepository;
                this.inventorySnapshotRepository = inventorySnapshotRepository;
                this.stockItemRepository = stockItemRepository;
                this.payrollRunRepository = payrollRunRepository;
        }

        /**
         * The Daily Report for one business date (Asia/Phnom_Penh). Sales, money received, refunds, credit returns,
         * repayments and cash movement are separate ledgers, each dated by its own event and owned by its own shift - see
         * {@link DailyFinancialReportService}. The legacy top-level fields are filled from the same figures so existing
         * consumers keep working: {@code summary.netSales} is the total INCLUDING tax, {@code payments} is money received.
         */
        public ReportDtos.DailyReportResponse dailyReport(LocalDate date) {
                return dailyReport(date, DailyFinancialReportService.Filter.NONE);
        }

        /**
         * The same report narrowed by store / register / shift / payment method. A store, register or shift filter selects
         * by the shift that OWNS each ledger entry; a payment-method filter applies to the money sections only (the response
         * says so in {@code filterSemantics}). Unknown ids are a 404, inconsistent combinations and unknown methods a 400.
         */
        public ReportDtos.DailyReportResponse dailyReport(LocalDate date, DailyFinancialReportService.Filter filter) {
                if (reportStoreScope != null && reportStoreScope.effective(filter.storeId()) != filter.storeId()) {
                        filter = new DailyFinancialReportService.Filter(reportStoreScope.effective(filter.storeId()), filter.registerId(),
                                        filter.shiftId(), filter.paymentMethod());
                }
                ReportDtos.DailyFinancials fin = dailyFinancialReportService.build(date, filter);
                ReportDtos.DailySales sales = fin.getTotals().getSales();

                ReportDtos.DailySalesSummary summary = new ReportDtos.DailySalesSummary();
                summary.setDate(date.toString());
                summary.setGrossSales(sales.getSubtotal());
                summary.setNetSales(sales.getTotalSales());
                summary.setSalesCount(sales.getSalesCount());
                summary.setDiscounts(sales.getDiscounts());
                summary.setTax(sales.getTax());
                summary.setTotalSales(sales.getTotalSales());
                summary.setSalesBeforeTax(sales.getSalesBeforeTax());

                List<ReportDtos.PaymentBreakdown> payments = fin.getTotals().getPayments().getByMethod().stream().map(m -> {
                        ReportDtos.PaymentBreakdown row = new ReportDtos.PaymentBreakdown();
                        row.setMethod(m.getMethod());
                        row.setTotal(m.getTotal());
                        row.setCount(m.getCount());
                        return row;
                }).collect(Collectors.toList());

                ReportDtos.DailyReportResponse resp = new ReportDtos.DailyReportResponse();
                resp.setSummary(summary);
                resp.setTopProducts(dailyFinancialReportService.topProducts(date, fin));
                resp.setCashiers(dailyFinancialReportService.cashiers(date, fin));
                resp.setPayments(payments);
                resp.setShifts(dailyFinancialReportService.shiftSummaries(fin));
                resp.setFinancials(fin);
                resp.setFilters(fin.getFilters());
                resp.setFilterSemantics(fin.getFilterSemantics());
                return resp;
        }

        public List<ReportDtos.TopProduct> topProductsByRange(LocalDate from, LocalDate to) {
                List<Sale> rangeSales = filterSalesByInvoiceDateRange(from, to);
                Map<Long, List<SaleLine>> byProduct = rangeSales.stream()
                                .flatMap(s -> s.getLines().stream())
                                .collect(Collectors.groupingBy(sl -> sl.getProduct().getId()));
                return byProduct.entrySet().stream().map(entry -> {
                        var lineList = entry.getValue();
                        var product = lineList.get(0).getProduct();
                        BigDecimal qty = lineList.stream().map(SaleLine::getQuantity)
                                        .reduce(BigDecimal.ZERO, BigDecimal::add);
                        BigDecimal total = lineList.stream().map(SaleLine::getLineTotal)
                                        .reduce(BigDecimal.ZERO, BigDecimal::add);
                        ReportDtos.TopProduct tp = new ReportDtos.TopProduct();
                        tp.setProductId(product.getId());
                        tp.setNameEn(product.getNameEn());
                        tp.setNameKm(product.getNameKm());
                        tp.setQuantity(qty);
                        tp.setTotal(total);
                        return tp;
                }).sorted(Comparator.comparing(ReportDtos.TopProduct::getTotal).reversed()).limit(10)
                                .collect(Collectors.toList());
        }

        public Page<ReportDtos.PaymentBreakdown> paymentMixByRange(
                        LocalDate from,
                        LocalDate to,
                        Integer fromHour,
                        Integer toHour,
                        Long employeeId,
                        int page,
                        int size) {
                List<Sale> rangeSales = filterSalesByInvoiceDateRange(from, to).stream()
                                .filter(sale -> matchesHourRange(sale, fromHour, toHour))
                                .filter(sale -> matchesEmployee(sale, employeeId))
                                .toList();
                // What each method kept: cash handed over minus the change given back (see PaymentNetting).
                List<ReportDtos.PaymentBreakdown> rows = PaymentNetting.breakdown(rangeSales);
                return paginate(rows, page, size);
        }

        public ReportDtos.TaxReport taxReport(LocalDate date) {
                var start = com.kaknnea.pos.util.BusinessTime.startOfDay(date);
                var end = com.kaknnea.pos.util.BusinessTime.endExclusive(date);
                BigDecimal tax = filterSalesByRange(start, end).stream()
                                .map(Sale::getTaxAmount)
                                .reduce(BigDecimal.ZERO, BigDecimal::add);
                ReportDtos.TaxReport resp = new ReportDtos.TaxReport();
                resp.setDate(date.toString());
                resp.setTaxCollected(tax);
                return resp;
        }

        public List<ReportDtos.PayableSummary> payables() {
                final Long scope = reportStoreScope == null ? null : reportStoreScope.current();
                return (scope == null ? supplierInvoiceRepository.summarizeOpenPayablesBySupplier()
                                : supplierInvoiceRepository.summarizeOpenPayablesBySupplierInStore(scope)).stream()
                                .map(entry -> {
                                        ReportDtos.PayableSummary ps = new ReportDtos.PayableSummary();
                                        ps.setSupplierId((Long) entry[0]);
                                        ps.setTotalPayable((BigDecimal) entry[1]);
                                        return ps;
                                }).collect(Collectors.toList());
        }

        public List<ReportDtos.MonthlySales> monthlySales(int year) {
                Instant start = com.kaknnea.pos.util.BusinessTime.startOfDay(LocalDate.of(year, 1, 1));
                Instant end = com.kaknnea.pos.util.BusinessTime.startOfDay(LocalDate.of(year + 1, 1, 1));
                return inRequestStore(saleRepository.findReportSalesByCreatedAt(start, end, REPORT_STATUSES)).stream()
                                .collect(Collectors.groupingBy(
                                                s -> YearMonth.from(s.getCreatedAt().atZone(REPORT_ZONE))))
                                .entrySet().stream().map(entry -> {
                                        BigDecimal total = entry.getValue().stream().map(Sale::getGrandTotal).reduce(
                                                        BigDecimal.ZERO,
                                                        BigDecimal::add);
                                        ReportDtos.MonthlySales ms = new ReportDtos.MonthlySales();
                                        ms.setMonth(entry.getKey().toString());
                                        ms.setTotal(total);
                                        ms.setCount(entry.getValue().size());
                                        return ms;
                                }).sorted(Comparator.comparing(ReportDtos.MonthlySales::getMonth))
                                .collect(Collectors.toList());
        }

        public ReportDtos.SalesSummaryReportResponse salesSummaryReport(
                        LocalDate from,
                        LocalDate to,
                        Long storeIdArg,
                        Long cashierId,
                        String paymentMethod,
                        Integer fromHour,
                        Integer toHour,
                        int page,
                        int size) {
                final Long storeId = reportStoreScope == null ? storeIdArg : reportStoreScope.effective(storeIdArg);
                if (from == null || to == null) {
                        throw new ApiException("From and to dates are required");
                }
                if (to.isBefore(from)) {
                        throw new ApiException("Date To cannot be earlier than Date From");
                }
                List<Sale> rangeSales = filterSalesByInvoiceDateRange(from, to);

                List<Sale> filtered = rangeSales.stream()
                                .filter(sale -> storeId == null
                                                || (sale.getShift() != null && sale.getShift().getStore() != null
                                                                && storeId.equals(sale.getShift().getStore().getId())))
                                .filter(sale -> cashierId == null || (sale.getCreatedBy() != null
                                                && cashierId.equals(sale.getCreatedBy().getId())))
                                .filter(sale -> paymentMethod == null || paymentMethod.isBlank()
                                                || "ALL".equalsIgnoreCase(paymentMethod)
                                                || sale.getPayments().stream()
                                                                .anyMatch(payment -> paymentMethod
                                                                                .equalsIgnoreCase(payment.getMethod())))
                                .filter(sale -> matchesHourRange(sale, fromHour, toHour))
                                .toList();

                Map<LocalDate, List<Sale>> byDate = filtered.stream()
                                .collect(Collectors.groupingBy(
                                                this::resolveSaleInvoiceDate,
                                                LinkedHashMap::new,
                                                Collectors.toList()));

                List<ReportDtos.SalesSummaryRow> rows = byDate.entrySet().stream()
                                .sorted(Map.Entry.comparingByKey())
                                .map(entry -> {
                                        List<Sale> sales = entry.getValue();
                                        ReportDtos.SalesSummaryRow row = new ReportDtos.SalesSummaryRow();
                                        row.setDate(entry.getKey());
                                        row.setOrders(sales.size());
                                        row.setQuantity(sales.stream()
                                                        .flatMap(sale -> sale.getLines().stream())
                                                        .map(SaleLine::getQuantity)
                                                        .reduce(BigDecimal.ZERO, BigDecimal::add));
                                        row.setGross(sales.stream()
                                                        .map(Sale::getSubtotal)
                                                        .reduce(BigDecimal.ZERO, BigDecimal::add));
                                        row.setDiscount(sales.stream()
                                                        .map(Sale::getDiscountAmount)
                                                        .reduce(BigDecimal.ZERO, BigDecimal::add));
                                        row.setTax(sales.stream()
                                                        .map(Sale::getTaxAmount)
                                                        .reduce(BigDecimal.ZERO, BigDecimal::add));
                                        row.setNet(sales.stream()
                                                        .map(Sale::getGrandTotal)
                                                        .reduce(BigDecimal.ZERO, BigDecimal::add));
                                        return row;
                                })
                                .toList();

                ReportDtos.SalesSummaryTotals totals = new ReportDtos.SalesSummaryTotals();
                totals.setOrders(filtered.size());
                totals.setQuantity(filtered.stream()
                                .flatMap(sale -> sale.getLines().stream())
                                .map(SaleLine::getQuantity)
                                .reduce(BigDecimal.ZERO, BigDecimal::add));
                totals.setGross(filtered.stream()
                                .map(Sale::getSubtotal)
                                .reduce(BigDecimal.ZERO, BigDecimal::add));
                totals.setDiscount(filtered.stream()
                                .map(Sale::getDiscountAmount)
                                .reduce(BigDecimal.ZERO, BigDecimal::add));
                totals.setTax(filtered.stream()
                                .map(Sale::getTaxAmount)
                                .reduce(BigDecimal.ZERO, BigDecimal::add));
                totals.setNet(filtered.stream()
                                .map(Sale::getGrandTotal)
                                .reduce(BigDecimal.ZERO, BigDecimal::add));
                totals.setTotalSales(totals.getNet());

                ReportDtos.SalesSummaryReportResponse response = new ReportDtos.SalesSummaryReportResponse();
                response.setFromDate(from);
                response.setToDate(to);
                response.setSelectedStoreId(storeId);
                response.setSelectedCashierId(cashierId);
                response.setSelectedPayment(paymentMethod == null || paymentMethod.isBlank() ? "ALL" : paymentMethod);
                response.setRows(paginate(rows, page, size));
                response.setTotals(totals);
                response.setStores(rangeSales.stream()
                                .filter(sale -> sale.getShift() != null && sale.getShift().getStore() != null)
                                .map(sale -> sale.getShift().getStore())
                                .collect(Collectors.toMap(
                                                store -> String.valueOf(store.getId()),
                                                store -> store,
                                                (left, right) -> left,
                                                LinkedHashMap::new))
                                .values()
                                .stream()
                                .map(store -> {
                                        ReportDtos.SalesSummaryFilterOption option = new ReportDtos.SalesSummaryFilterOption();
                                        option.setValue(String.valueOf(store.getId()));
                                        option.setLabel(store.getName());
                                        return option;
                                })
                                .toList());
                response.setCashiers(rangeSales.stream()
                                .filter(sale -> sale.getCreatedBy() != null)
                                .map(Sale::getCreatedBy)
                                .collect(Collectors.toMap(
                                                user -> String.valueOf(user.getId()),
                                                user -> user,
                                                (left, right) -> left,
                                                LinkedHashMap::new))
                                .values()
                                .stream()
                                .map(user -> {
                                        ReportDtos.SalesSummaryFilterOption option = new ReportDtos.SalesSummaryFilterOption();
                                        option.setValue(String.valueOf(user.getId()));
                                        option.setLabel(user.getFullName());
                                        return option;
                                })
                                .toList());
                response.setPayments(rangeSales.stream()
                                .flatMap(sale -> sale.getPayments().stream())
                                .map(Payment::getMethod)
                                .filter(method -> method != null && !method.isBlank())
                                .distinct()
                                .sorted()
                                .map(method -> {
                                        ReportDtos.SalesSummaryFilterOption option = new ReportDtos.SalesSummaryFilterOption();
                                        option.setValue(method);
                                        option.setLabel(method.replace('_', ' '));
                                        return option;
                                })
                                .toList());
                response.setCashierBreakdown(filtered.stream()
                                .filter(sale -> sale.getCreatedBy() != null)
                                .collect(Collectors.groupingBy(sale -> sale.getCreatedBy().getId()))
                                .values().stream()
                                .map(cashierSales -> {
                                        User cashier = cashierSales.get(0).getCreatedBy();
                                        ReportDtos.CashierPerformance perf = new ReportDtos.CashierPerformance();
                                        perf.setCashierId(cashier.getId());
                                        perf.setCashierName(cashier.getFullName());
                                        perf.setSalesCount(cashierSales.size());
                                        perf.setSalesTotal(cashierSales.stream()
                                                        .map(Sale::getGrandTotal)
                                                        .reduce(BigDecimal.ZERO, BigDecimal::add));
                                        return perf;
                                })
                                .sorted(Comparator.comparing(ReportDtos.CashierPerformance::getSalesTotal).reversed())
                                .toList());
                return response;
        }

        public ReportDtos.PaymentMovementReportResponse paymentMovementReport(
                        LocalDate from,
                        LocalDate to,
                        Long storeIdArg,
                        String method,
                        Long customerId,
                        Long supplierId,
                        String direction) {
                final Long storeId = reportStoreScope == null ? storeIdArg : reportStoreScope.effective(storeIdArg);
                if (from == null || to == null) {
                        throw new ApiException("From and to dates are required");
                }
                if (to.isBefore(from)) {
                        throw new ApiException("Date To cannot be earlier than Date From");
                }

                String normalizedMethod = normalizeFilter(method);
                String normalizedDirection = normalizeDirection(direction);

                Instant startInstant = com.kaknnea.pos.util.BusinessTime.startOfDay(from);
                Instant endInstant = com.kaknnea.pos.util.BusinessTime.endExclusive(to);
                LocalDateTime startDateTime = com.kaknnea.pos.util.BusinessTime.startOfDayStored(from);
                LocalDateTime endDateTime = com.kaknnea.pos.util.BusinessTime.endExclusiveStored(to);

                List<Payment> incomingPayments = supplierId != null
                                ? List.of()
                                : paymentRepository.findReportPayments(Payment.PaymentStatus.COMPLETED, startDateTime, endDateTime).stream()
                                .filter(payment -> payment.getStatus() == Payment.PaymentStatus.COMPLETED)
                                .filter(payment -> storeId == null || matchesStore(resolvePaymentStore(payment), storeId))
                                .filter(payment -> customerId == null || matchesPaymentCustomer(payment, customerId))
                                .filter(payment -> matchesMethod(resolveCustomerPaymentMethod(payment), normalizedMethod))
                                .toList();
                // A payment that settles earlier credit sales is cash received, not a sale: say so.
                java.util.Set<Long> debtSettlingPayments = incomingPayments.isEmpty() || creditAllocationRepository == null
                                ? java.util.Set.of()
                                : new java.util.HashSet<>(creditAllocationRepository.findPaymentIdsWithAllocations(
                                                incomingPayments.stream().map(Payment::getId).toList()));
                List<ReportDtos.PaymentMovementRow> incomingRows = incomingPayments.stream()
                                .map(payment -> {
                                        ReportDtos.PaymentMovementRow row = toIncomingPaymentRow(payment);
                                        if (debtSettlingPayments.contains(payment.getId())) {
                                                row.setSourceType("CUSTOMER_COLLECTION");
                                        }
                                        return row;
                                })
                                .filter(row -> matchesDirection(row.getDirection(), normalizedDirection))
                                .toList();

                List<ReportDtos.PaymentMovementRow> outgoingRows = customerId != null
                                ? List.of()
                                : supplierPaymentRepository.findReportPayments(startInstant, endInstant).stream()
                                .filter(payment -> supplierId == null || matchesSupplierPaymentSupplier(payment, supplierId))
                                .filter(payment -> payment.getStatus() == null
                                                || payment.getStatus().isBlank()
                                                || "POSTED".equalsIgnoreCase(payment.getStatus()))
                                .filter(payment -> storeId == null || matchesStore(resolveSupplierPaymentStore(payment), storeId))
                                .filter(payment -> matchesMethod(resolveSupplierPaymentMethod(payment), normalizedMethod))
                                .map(this::toOutgoingPaymentRow)
                                .filter(row -> matchesDirection(row.getDirection(), normalizedDirection))
                                .toList();

                List<ReportDtos.PaymentMovementRow> rows = java.util.stream.Stream.concat(
                                incomingRows.stream(),
                                outgoingRows.stream())
                                .sorted(Comparator.comparing(ReportDtos.PaymentMovementRow::getDate).reversed()
                                                .thenComparing(row -> safeText(row.getDocumentNumber()))
                                                .thenComparing(row -> safeText(row.getReferenceNumber())))
                                .toList();

                ReportDtos.PaymentMovementTotals totals = new ReportDtos.PaymentMovementTotals();
                totals.setIncomingAmount(incomingRows.stream()
                                .map(ReportDtos.PaymentMovementRow::getAmount)
                                .map(this::safe)
                                .reduce(BigDecimal.ZERO, BigDecimal::add));
                totals.setOutgoingAmount(outgoingRows.stream()
                                .map(ReportDtos.PaymentMovementRow::getAmount)
                                .map(this::safe)
                                .reduce(BigDecimal.ZERO, BigDecimal::add));
                totals.setNetAmount(totals.getIncomingAmount().subtract(totals.getOutgoingAmount()));
                totals.setIncomingCount(incomingRows.size());
                totals.setOutgoingCount(outgoingRows.size());
                totals.setTotalCount(rows.size());

                ReportDtos.PaymentMovementReportResponse response = new ReportDtos.PaymentMovementReportResponse();
                response.setFromDate(from);
                response.setToDate(to);
                response.setSelectedStoreId(storeId);
                response.setSelectedMethod(normalizedMethod == null ? "ALL" : normalizedMethod);
                response.setSelectedDirection(normalizedDirection);
                response.setRows(rows);
                response.setTotals(totals);
                response.setStores(java.util.stream.Stream.concat(
                                incomingRows.stream(),
                                outgoingRows.stream())
                                .filter(row -> row.getStoreId() != null)
                                .collect(Collectors.toMap(
                                                row -> String.valueOf(row.getStoreId()),
                                                row -> row,
                                                (left, right) -> left,
                                                LinkedHashMap::new))
                                .values()
                                .stream()
                                .map(row -> {
                                        ReportDtos.SalesSummaryFilterOption option = new ReportDtos.SalesSummaryFilterOption();
                                        option.setValue(String.valueOf(row.getStoreId()));
                                        option.setLabel(row.getStoreName());
                                        return option;
                                })
                                .toList());
                response.setMethods(java.util.stream.Stream.concat(
                                incomingRows.stream().map(ReportDtos.PaymentMovementRow::getPaymentMethod),
                                outgoingRows.stream().map(ReportDtos.PaymentMovementRow::getPaymentMethod))
                                .filter(value -> value != null && !value.isBlank())
                                .distinct()
                                .sorted()
                                .map(value -> {
                                        ReportDtos.SalesSummaryFilterOption option = new ReportDtos.SalesSummaryFilterOption();
                                        option.setValue(value);
                                        option.setLabel(value.replace('_', ' '));
                                        return option;
                                })
                                .toList());
                return response;
        }

        public ReportDtos.ExpenseReportResponse expenseReport(
                        LocalDate from,
                        LocalDate to,
                        Long categoryId,
                        String status,
                        String method) {
                if (from == null || to == null) {
                        throw new ApiException("From and to dates are required");
                }
                if (to.isBefore(from)) {
                        throw new ApiException("Date To cannot be earlier than Date From");
                }

                String normalizedStatus = normalizeFilter(status);
                String normalizedMethod = normalizeFilter(method);

                final Long scope = reportStoreScope == null ? null : reportStoreScope.current();
                List<Expense> everyStore = expenseRepository.findAllByActiveTrueAndExpenseDateBetween(
                                from,
                                to,
                                org.springframework.data.domain.Sort.by(
                                                org.springframework.data.domain.Sort.Direction.DESC,
                                                "expenseDate",
                                                "id"));
                List<Expense> filtered = everyStore
                                .stream()
                                .filter(expense -> scope == null || (expense.getStore() != null && scope.equals(expense.getStore().getId())))
                                .filter(expense -> categoryId == null || (expense.getCategory() != null
                                                && categoryId.equals(expense.getCategory().getId())))
                                .filter(expense -> normalizedStatus == null
                                                || normalizedStatus.equalsIgnoreCase(safeText(expense.getStatus())))
                                .filter(expense -> normalizedMethod == null
                                                || normalizedMethod.equalsIgnoreCase(
                                                                safeText(expense.getPaymentMethod()).trim().toUpperCase()))
                                .toList();

                List<ReportDtos.ExpenseReportRow> rows = filtered.stream()
                                .map(this::toExpenseReportRow)
                                .toList();

                List<ReportDtos.ExpenseCategorySummary> byCategory = filtered.stream()
                                .filter(expense -> expense.getCategory() != null)
                                .collect(Collectors.groupingBy(expense -> expense.getCategory().getId(), LinkedHashMap::new, Collectors.toList()))
                                .values().stream()
                                .map(expenses -> {
                                        ExpenseCategory category = expenses.get(0).getCategory();
                                        ReportDtos.ExpenseCategorySummary summary = new ReportDtos.ExpenseCategorySummary();
                                        summary.setCategoryId(category.getId());
                                        summary.setCategoryNameEn(category.getNameEn());
                                        summary.setCategoryNameKm(category.getNameKm());
                                        summary.setColor(category.getColor());
                                        summary.setCount(expenses.size());
                                        summary.setTotalAmount(expenses.stream()
                                                        .map(Expense::getAmount)
                                                        .map(this::safe)
                                                        .reduce(BigDecimal.ZERO, BigDecimal::add));
                                        return summary;
                                })
                                .sorted(Comparator.comparing(ReportDtos.ExpenseCategorySummary::getTotalAmount).reversed())
                                .toList();

                ReportDtos.CompanyWideExpenses companyWideExpenses = null;
                if (scope != null) {
                        companyWideExpenses = new ReportDtos.CompanyWideExpenses();
                        List<Expense> untagged = everyStore.stream().filter(expense -> expense.getStore() == null).toList();
                        companyWideExpenses.setCount(untagged.size());
                        companyWideExpenses.setTotal(untagged.stream().map(Expense::getAmount).map(this::safe).reduce(BigDecimal.ZERO, BigDecimal::add));
                }

                ReportDtos.ExpenseReportTotals totals = new ReportDtos.ExpenseReportTotals();
                totals.setTotalAmount(filtered.stream().map(Expense::getAmount).map(this::safe).reduce(BigDecimal.ZERO, BigDecimal::add));
                totals.setApprovedAmount(filtered.stream()
                                .filter(expense -> "APPROVED".equalsIgnoreCase(expense.getStatus()))
                                .map(Expense::getAmount)
                                .map(this::safe)
                                .reduce(BigDecimal.ZERO, BigDecimal::add));
                totals.setDraftAmount(filtered.stream()
                                .filter(expense -> "DRAFT".equalsIgnoreCase(expense.getStatus()))
                                .map(Expense::getAmount)
                                .map(this::safe)
                                .reduce(BigDecimal.ZERO, BigDecimal::add));
                totals.setTotalCount(filtered.size());
                totals.setApprovedCount(filtered.stream().filter(expense -> "APPROVED".equalsIgnoreCase(expense.getStatus())).count());
                totals.setDraftCount(filtered.stream().filter(expense -> "DRAFT".equalsIgnoreCase(expense.getStatus())).count());
                totals.setCategories(byCategory.size());

                List<ReportDtos.SalesSummaryFilterOption> categoryOptions = expenseCategoryRepository.findAllByActiveOrderByNameEnAsc(true)
                                .stream()
                                .map(category -> {
                                        ReportDtos.SalesSummaryFilterOption option = new ReportDtos.SalesSummaryFilterOption();
                                        option.setValue(String.valueOf(category.getId()));
                                        option.setLabel(firstNonBlank(category.getNameEn(), category.getNameKm()));
                                        return option;
                                })
                                .toList();

                List<ReportDtos.SalesSummaryFilterOption> methodOptions = expenseRepository.findAllByActiveTrueAndExpenseDateBetween(
                                from,
                                to,
                                org.springframework.data.domain.Sort.by(
                                                org.springframework.data.domain.Sort.Direction.DESC,
                                                "expenseDate",
                                                "id"))
                                .stream()
                                .map(Expense::getPaymentMethod)
                                .filter(value -> value != null && !value.isBlank())
                                .map(value -> value.trim().toUpperCase())
                                .distinct()
                                .sorted()
                                .map(value -> {
                                        ReportDtos.SalesSummaryFilterOption option = new ReportDtos.SalesSummaryFilterOption();
                                        option.setValue(value);
                                        option.setLabel(value);
                                        return option;
                                })
                                .toList();

                ReportDtos.ExpenseReportResponse response = new ReportDtos.ExpenseReportResponse();
                response.setByPaymentMethod(expensePeriodSummary(filtered,
                                expense -> safeText(expense.getPaymentMethod()).isBlank() ? "UNKNOWN"
                                                : safeText(expense.getPaymentMethod()).trim().toUpperCase(),
                                true));
                response.setByDay(expensePeriodSummary(filtered, expense -> expense.getExpenseDate().toString(), false));
                response.setByMonth(expensePeriodSummary(filtered,
                                expense -> java.time.YearMonth.from(expense.getExpenseDate()).toString(), false));
                response.setFromDate(from);
                response.setToDate(to);
                response.setSelectedCategoryId(categoryId);
                response.setSelectedStatus(normalizedStatus == null ? "ALL" : normalizedStatus);
                response.setSelectedMethod(normalizedMethod == null ? "ALL" : normalizedMethod);
                response.setCategories(categoryOptions);
                response.setMethods(methodOptions);
                response.setRows(rows);
                response.setByCategory(byCategory);
                response.setTotals(totals);
                if (scope != null) {
                        response.setStoreId(scope);
                        response.setStoreName(filtered.isEmpty() || filtered.get(0).getStore() == null ? storeNameOf(scope)
                                        : filtered.get(0).getStore().getName());
                        response.setCompanyWide(companyWideExpenses);
                }
                return response;
        }

        private String storeNameOf(Long storeId) {
                return storeRepository == null ? null : storeRepository.findById(storeId).map(com.kaknnea.pos.domain.Store::getName).orElse(null);
        }

        public ReportDtos.PurchaseSummaryReportResponse purchaseSummaryReport(
                        LocalDate from,
                        LocalDate to,
                        Long storeIdArg,
                        Long supplierId) {
                final Long storeId = reportStoreScope == null ? storeIdArg : reportStoreScope.effective(storeIdArg);
                if (from == null || to == null) {
                        throw new ApiException("From and to dates are required");
                }
                if (to.isBefore(from)) {
                        throw new ApiException("Date To cannot be earlier than Date From");
                }

                Instant start = com.kaknnea.pos.util.BusinessTime.startOfDay(from);
                Instant end = com.kaknnea.pos.util.BusinessTime.endExclusive(to);

                List<com.kaknnea.pos.domain.PurchaseOrder> purchaseOrders = purchaseOrderRepository.findReportOrders(start, end).stream()
                                .filter(order -> storeId == null || (order.getStore() != null
                                                && storeId.equals(order.getStore().getId())))
                                .filter(order -> supplierId == null || (order.getSupplier() != null
                                                && supplierId.equals(order.getSupplier().getId())))
                                .toList();

                List<GoodsReceipt> goodsReceipts = goodsReceiptRepository.findReportReceipts(start, end).stream()
                                .filter(receipt -> storeId == null || (receipt.getStore() != null
                                                && storeId.equals(receipt.getStore().getId())))
                                .filter(receipt -> supplierId == null || (receipt.getSupplier() != null
                                                && supplierId.equals(receipt.getSupplier().getId())))
                                .toList();

                List<com.kaknnea.pos.domain.SupplierInvoice> supplierInvoices = supplierInvoiceRepository.findReportInvoices(from, to).stream()
                                .filter(invoice -> storeId == null || (invoice.getStore() != null
                                                && storeId.equals(invoice.getStore().getId())))
                                .filter(invoice -> supplierId == null || (invoice.getSupplier() != null
                                                && supplierId.equals(invoice.getSupplier().getId())))
                                .toList();

                Map<LocalDate, ReportDtos.PurchaseSummaryRow> rowsByDate = new LinkedHashMap<>();
                purchaseOrders.stream()
                                .sorted(Comparator.comparing(this::resolvePurchaseOrderDate))
                                .forEach(order -> {
                                        LocalDate date = resolvePurchaseOrderDate(order);
                                        ReportDtos.PurchaseSummaryRow row = rowsByDate.computeIfAbsent(date,
                                                        this::emptyPurchaseSummaryRow);
                                        row.setPurchaseOrders(row.getPurchaseOrders() + 1);
                                        row.setOrderedValue(row.getOrderedValue().add(safe(order.getTotalAmount())));
                                });
                goodsReceipts.stream()
                                .sorted(Comparator.comparing(this::resolveGoodsReceiptDate))
                                .forEach(receipt -> {
                                        LocalDate date = resolveGoodsReceiptDate(receipt);
                                        ReportDtos.PurchaseSummaryRow row = rowsByDate.computeIfAbsent(date,
                                                        this::emptyPurchaseSummaryRow);
                                        row.setGoodsReceipts(row.getGoodsReceipts() + 1);
                                        row.setReceivedValue(row.getReceivedValue().add(safe(receipt.getTotalAmount())));
                                });
                supplierInvoices.stream()
                                .sorted(Comparator.comparing(com.kaknnea.pos.domain.SupplierInvoice::getInvoiceDate))
                                .forEach(invoice -> {
                                        LocalDate date = invoice.getInvoiceDate();
                                        ReportDtos.PurchaseSummaryRow row = rowsByDate.computeIfAbsent(date,
                                                        this::emptyPurchaseSummaryRow);
                                        row.setSupplierBills(row.getSupplierBills() + 1);
                                        row.setBilledValue(row.getBilledValue().add(safe(invoice.getTotalAmount())));
                                        row.setPaidValue(row.getPaidValue().add(safe(invoice.getPaidAmount())));
                                        row.setOutstandingValue(
                                                        row.getOutstandingValue().add(safe(invoice.getOutstandingAmount())));
                                });

                List<ReportDtos.PurchaseSummaryRow> rows = rowsByDate.values().stream().toList();

                ReportDtos.PurchaseSummaryTotals totals = new ReportDtos.PurchaseSummaryTotals();
                totals.setPurchaseOrders(purchaseOrders.size());
                totals.setGoodsReceipts(goodsReceipts.size());
                totals.setSupplierBills(supplierInvoices.size());
                totals.setSuppliers(distinctSupplierCount(purchaseOrders, goodsReceipts, supplierInvoices));
                totals.setOrderedValue(sumPurchaseOrderAmounts(purchaseOrders));
                totals.setReceivedValue(sumGoodsReceiptAmounts(goodsReceipts));
                totals.setBilledValue(sumSupplierInvoiceField(supplierInvoices, com.kaknnea.pos.domain.SupplierInvoice::getTotalAmount));
                totals.setPaidValue(sumSupplierInvoiceField(supplierInvoices, com.kaknnea.pos.domain.SupplierInvoice::getPaidAmount));
                totals.setOutstandingValue(
                                sumSupplierInvoiceField(supplierInvoices, com.kaknnea.pos.domain.SupplierInvoice::getOutstandingAmount));
                totals.setOpenCommitmentValue(purchaseOrders.stream()
                                .filter(order -> order.getStatus() != null && !java.util.Set.of("RECEIVED", "CLOSED", "CANCELLED")
                                                .contains(order.getStatus().toUpperCase()))
                                .map(com.kaknnea.pos.domain.PurchaseOrder::getTotalAmount)
                                .map(this::safe)
                                .reduce(BigDecimal.ZERO, BigDecimal::add));

                ReportDtos.PurchaseSummaryReportResponse response = new ReportDtos.PurchaseSummaryReportResponse();
                response.setFromDate(from);
                response.setToDate(to);
                response.setSelectedStoreId(storeId);
                response.setSelectedSupplierId(supplierId);
                response.setRows(rows);
                response.setTotals(totals);
                response.setStores(java.util.stream.Stream.concat(
                                purchaseOrders.stream()
                                                .map(com.kaknnea.pos.domain.PurchaseOrder::getStore),
                                java.util.stream.Stream.concat(
                                                goodsReceipts.stream().map(GoodsReceipt::getStore),
                                                supplierInvoices.stream().map(com.kaknnea.pos.domain.SupplierInvoice::getStore)))
                                .filter(java.util.Objects::nonNull)
                                .collect(Collectors.toMap(
                                                store -> String.valueOf(store.getId()),
                                                store -> store,
                                                (left, right) -> left,
                                                LinkedHashMap::new))
                                .values()
                                .stream()
                                .map(store -> {
                                        ReportDtos.SalesSummaryFilterOption option = new ReportDtos.SalesSummaryFilterOption();
                                        option.setValue(String.valueOf(store.getId()));
                                        option.setLabel(store.getName());
                                        return option;
                                })
                                .toList());
                response.setSuppliers(java.util.stream.Stream.concat(
                                purchaseOrders.stream().map(com.kaknnea.pos.domain.PurchaseOrder::getSupplier),
                                java.util.stream.Stream.concat(
                                                goodsReceipts.stream().map(GoodsReceipt::getSupplier),
                                                supplierInvoices.stream().map(com.kaknnea.pos.domain.SupplierInvoice::getSupplier)))
                                .filter(java.util.Objects::nonNull)
                                .collect(Collectors.toMap(
                                                supplier -> String.valueOf(supplier.getId()),
                                                supplier -> supplier,
                                                (left, right) -> left,
                                                LinkedHashMap::new))
                                .values()
                                .stream()
                                .map(supplier -> {
                                        ReportDtos.SalesSummaryFilterOption option = new ReportDtos.SalesSummaryFilterOption();
                                        option.setValue(String.valueOf(supplier.getId()));
                                        option.setLabel(supplier.getName());
                                        return option;
                                })
                                .toList());
                return response;
        }

        public Page<ReportDtos.CategoryPerformance> categoryPerformance(
                        LocalDate from,
                        LocalDate to,
                        Integer fromHour,
                        Integer toHour,
                        Long employeeId,
                        int page,
                        int size) {
                var start = com.kaknnea.pos.util.BusinessTime.startOfDay(from);
                var end = com.kaknnea.pos.util.BusinessTime.endExclusive(to);
                List<ReportDtos.CategoryPerformance> rows = filterSalesByRange(start, end).stream()
                                .filter(sale -> matchesHourRange(sale, fromHour, toHour))
                                .filter(sale -> matchesEmployee(sale, employeeId))
                                .flatMap(s -> s.getLines().stream())
                                .filter(line -> line.getProduct().getCategory() != null)
                                .collect(Collectors.groupingBy(line -> line.getProduct().getCategory().getId()))
                                .entrySet().stream().map(entry -> {
                                        var lineList = entry.getValue();
                                        var cat = lineList.get(0).getProduct().getCategory();
                                        BigDecimal total = lineList.stream().map(SaleLine::getLineTotal).reduce(
                                                        BigDecimal.ZERO,
                                                        BigDecimal::add);
                                        BigDecimal qty = lineList.stream().map(SaleLine::getQuantity).reduce(
                                                        BigDecimal.ZERO,
                                                        BigDecimal::add);
                                        ReportDtos.CategoryPerformance cp = new ReportDtos.CategoryPerformance();
                                        cp.setCategoryId(cat.getId());
                                        cp.setCategoryNameEn(cat.getNameEn());
                                        cp.setCategoryNameKm(cat.getNameKm());
                                        cp.setTotal(total);
                                        cp.setQuantity(qty);
                                        return cp;
                                }).sorted(Comparator.comparing(ReportDtos.CategoryPerformance::getTotal).reversed())
                                .collect(Collectors.toList());
                return paginate(rows, page, size);
        }

        public Page<ReportDtos.CashierPerformance> cashierPerformance(
                        LocalDate from,
                        LocalDate to,
                        Integer fromHour,
                        Integer toHour,
                        Long employeeId,
                        int page,
                        int size) {
                if (from == null || to == null) {
                        throw new ApiException("From and to dates are required");
                }
                if (to.isBefore(from)) {
                        throw new ApiException("Date To cannot be earlier than Date From");
                }
                List<Sale> sales = filterSalesByInvoiceDateRange(from, to).stream()
                                .filter(sale -> matchesHourRange(sale, fromHour, toHour))
                                .filter(sale -> matchesEmployee(sale, employeeId))
                                .toList();

                Map<Long, List<Sale>> byCashier = sales.stream()
                                .filter(s -> s.getCreatedBy() != null)
                                .collect(Collectors.groupingBy(s -> s.getCreatedBy().getId()));

                List<ReportDtos.CashierPerformance> rows = byCashier.values().stream().map(list -> {
                        var user = list.get(0).getCreatedBy();
                        BigDecimal total = list.stream().map(Sale::getGrandTotal).reduce(BigDecimal.ZERO,
                                        BigDecimal::add);
                        ReportDtos.CashierPerformance perf = new ReportDtos.CashierPerformance();
                        perf.setCashierId(user.getId());
                        perf.setCashierName(user.getFullName());
                        perf.setSalesTotal(total);
                        perf.setSalesCount(list.size());
                        return perf;
                }).sorted(Comparator.comparing(ReportDtos.CashierPerformance::getSalesTotal).reversed())
                                .collect(Collectors.toList());

                return paginate(rows, page, size);
        }

        public Page<ReportDtos.SalesByItemRow> salesByItemReport(
                        LocalDate from,
                        LocalDate to,
                        Integer fromHour,
                        Integer toHour,
                        Long employeeId,
                        int page,
                        int size,
                        String sort) {
                if (from == null || to == null) {
                        throw new ApiException("From and to dates are required");
                }
                if (to.isBefore(from)) {
                        throw new ApiException("Date To cannot be earlier than Date From");
                }
                List<Sale> filtered = filterSalesByInvoiceDateRange(from, to).stream()
                                .filter(sale -> matchesHourRange(sale, fromHour, toHour))
                                .filter(sale -> matchesEmployee(sale, employeeId))
                                .toList();

                Map<Long, List<SaleLine>> byProduct = filtered.stream()
                                .flatMap(s -> s.getLines().stream())
                                .collect(Collectors.groupingBy(sl -> sl.getProduct().getId()));

                // Revenue / COGS / profit come from each line's own recorded figures (SaleFinancials),
                // never from the product's current price or cost.
                Map<SaleLine, SaleFinancials.LineFigures> figuresByLine = new java.util.IdentityHashMap<>();
                for (Sale sale : filtered) {
                        for (SaleFinancials.LineFigures figures : SaleFinancials.of(sale).lines()) {
                                figuresByLine.put(figures.line(), figures);
                        }
                }

                List<ReportDtos.SalesByItemRow> rows = byProduct.values().stream().map(lineList -> {
                        var product = lineList.get(0).getProduct();
                        BigDecimal qty = lineList.stream().map(SaleLine::getQuantity)
                                        .reduce(BigDecimal.ZERO, BigDecimal::add);
                        BigDecimal gross = lineList.stream()
                                        .map(line -> safe(line.getUnitPrice()).multiply(safe(line.getQuantity())))
                                        .reduce(BigDecimal.ZERO, BigDecimal::add);
                        BigDecimal discount = lineList.stream().map(SaleLine::getLineDiscount).map(this::safe)
                                        .reduce(BigDecimal.ZERO, BigDecimal::add);
                        BigDecimal net = lineList.stream().map(SaleLine::getLineTotal).map(this::safe)
                                        .reduce(BigDecimal.ZERO, BigDecimal::add);
                        BigDecimal revenue = BigDecimal.ZERO;
                        BigDecimal cogs = BigDecimal.ZERO;
                        int uncosted = 0;
                        for (SaleLine line : lineList) {
                                SaleFinancials.LineFigures figures = figuresByLine.get(line);
                                revenue = revenue.add(figures.netRevenue());
                                cogs = cogs.add(figures.cogs());
                                if (!figures.costKnown()) {
                                        uncosted++;
                                }
                        }
                        ReportDtos.SalesByItemRow row = new ReportDtos.SalesByItemRow();
                        row.setProductId(product.getId());
                        row.setNameEn(product.getNameEn());
                        row.setNameKm(product.getNameKm());
                        row.setSku(product.getSku());
                        row.setCategoryNameEn(product.getCategory() == null ? null : product.getCategory().getNameEn());
                        row.setCategoryNameKm(product.getCategory() == null ? null : product.getCategory().getNameKm());
                        row.setQuantitySold(qty);
                        row.setGrossSales(gross);
                        row.setDiscount(discount);
                        row.setNetSales(net);
                        row.setRevenue(revenue);
                        row.setCogs(cogs);
                        row.setGrossProfit(revenue.subtract(cogs));
                        row.setGrossMarginPercent(PurchaseCostMath.percent(revenue.subtract(cogs), revenue));
                        row.setUncostedLines(uncosted);
                        return row;
                }).collect(Collectors.toList());

                Comparator<ReportDtos.SalesByItemRow> comparator = "quantity".equalsIgnoreCase(sort)
                                ? Comparator.comparing(ReportDtos.SalesByItemRow::getQuantitySold)
                                : Comparator.comparing(ReportDtos.SalesByItemRow::getNetSales);
                rows = rows.stream().sorted(comparator.reversed()).collect(Collectors.toList());

                return paginate(rows, page, size);
        }

        public Page<ReportDtos.ModifierPerformance> salesByModifierReport(
                        LocalDate from,
                        LocalDate to,
                        Integer fromHour,
                        Integer toHour,
                        Long employeeId,
                        int page,
                        int size) {
                if (from == null || to == null) {
                        throw new ApiException("From and to dates are required");
                }
                if (to.isBefore(from)) {
                        throw new ApiException("Date To cannot be earlier than Date From");
                }
                List<Sale> sales = filterSalesByInvoiceDateRange(from, to).stream()
                                .filter(sale -> matchesHourRange(sale, fromHour, toHour))
                                .filter(sale -> matchesEmployee(sale, employeeId))
                                .toList();

                Map<String, ReportDtos.ModifierPerformance> byOption = new LinkedHashMap<>();
                for (Sale sale : sales) {
                        if (sale.getLines() == null) {
                                continue;
                        }
                        for (SaleLine line : sale.getLines()) {
                                String json = line.getModifierData();
                                if (json == null || json.isBlank()) {
                                        continue;
                                }
                                ModifierSelectionJson[] selections;
                                try {
                                        selections = MODIFIER_JSON_MAPPER.readValue(json, ModifierSelectionJson[].class);
                                } catch (Exception ex) {
                                        // Malformed/unparseable modifierData - skip this line rather than failing the report.
                                        continue;
                                }
                                if (selections == null) {
                                        continue;
                                }
                                BigDecimal qty = safe(line.getQuantity());
                                for (ModifierSelectionJson selection : selections) {
                                        if (selection == null) {
                                                continue;
                                        }
                                        String optionName = selection.optionName == null || selection.optionName.isBlank()
                                                        ? "Unknown"
                                                        : selection.optionName;
                                        ReportDtos.ModifierPerformance perf = byOption.computeIfAbsent(optionName, key -> {
                                                ReportDtos.ModifierPerformance created = new ReportDtos.ModifierPerformance();
                                                created.setGroupName(selection.groupName);
                                                created.setOptionName(optionName);
                                                created.setQuantity(BigDecimal.ZERO);
                                                created.setRevenue(BigDecimal.ZERO);
                                                return created;
                                        });
                                        BigDecimal priceDelta = safe(selection.priceDelta);
                                        perf.setQuantity(perf.getQuantity().add(qty));
                                        perf.setRevenue(perf.getRevenue().add(priceDelta.multiply(qty)));
                                }
                        }
                }

                List<ReportDtos.ModifierPerformance> rows = byOption.values().stream()
                                .sorted(Comparator.comparing(ReportDtos.ModifierPerformance::getRevenue).reversed())
                                .collect(Collectors.toList());

                return paginate(rows, page, size);
        }

        public ReportDtos.DiscountReportResponse discounts(
                        LocalDate from,
                        LocalDate to,
                        Integer fromHour,
                        Integer toHour,
                        Long employeeId,
                        int page,
                        int size) {
                if (from == null || to == null) {
                        throw new ApiException("From and to dates are required");
                }
                if (to.isBefore(from)) {
                        throw new ApiException("Date To cannot be earlier than Date From");
                }
                List<Sale> sales = filterSalesByInvoiceDateRange(from, to).stream()
                                .filter(sale -> matchesHourRange(sale, fromHour, toHour))
                                .filter(sale -> matchesEmployee(sale, employeeId))
                                .toList();

                List<ReportDtos.DiscountRow> rows = sales.stream()
                                .flatMap(sale -> discountRowsForSale(sale).stream())
                                .sorted(Comparator.comparing(ReportDtos.DiscountRow::getDate).reversed())
                                .collect(Collectors.toList());

                ReportDtos.DiscountTotals totals = new ReportDtos.DiscountTotals();
                totals.setCount(rows.size());
                totals.setTotalAmount(rows.stream()
                                .map(ReportDtos.DiscountRow::getAmount)
                                .map(this::safe)
                                .reduce(BigDecimal.ZERO, BigDecimal::add));

                ReportDtos.DiscountReportResponse response = new ReportDtos.DiscountReportResponse();
                response.setFromDate(from);
                response.setToDate(to);
                response.setRows(paginate(rows, page, size));
                response.setTotals(totals);
                return response;
        }

        private List<ReportDtos.DiscountRow> discountRowsForSale(Sale sale) {
                if (sale.getDiscounts() == null || sale.getDiscounts().isEmpty()) {
                        return List.of();
                }
                return sale.getDiscounts().stream()
                                .map(discount -> toDiscountRow(sale, discount))
                                .toList();
        }

        private ReportDtos.DiscountRow toDiscountRow(Sale sale, SaleDiscount discount) {
                ReportDtos.DiscountRow row = new ReportDtos.DiscountRow();
                row.setSaleId(sale.getId());
                row.setSaleNumber(reportDocumentNumber(sale));
                row.setDate(resolveSaleInvoiceDate(sale));
                row.setEmployeeName(sale.getCreatedBy() != null ? sale.getCreatedBy().getFullName() : "Unknown");
                row.setDiscountType(discount.getDiscountType());
                row.setAmount(safe(discount.getAmount()));
                row.setReason(discount.getReason());
                return row;
        }

        /**
         * The part of a sale that was actually taxed: the frozen taxable
         * amount of each line that carried a rate. Untaxed lines (Tax OFF, or
         * the Global switch was off) are left out, so a mixed order isn't
         * reported as if its whole subtotal had been taxed. Read from the
         * sale's own line snapshot, never from today's tax settings.
         */
        private BigDecimal taxableSalesOf(Sale sale) {
                return sale.getLines().stream()
                                .filter(line -> line.getTaxRate() > 0)
                                .map(line -> safe(line.getTaxableAmount()))
                                .reduce(BigDecimal.ZERO, BigDecimal::add);
        }

        public ReportDtos.TaxRangeReportResponse taxRangeReport(
                        LocalDate from,
                        LocalDate to,
                        Integer fromHour,
                        Integer toHour,
                        Long employeeId,
                        int page,
                        int size) {
                if (from == null || to == null) {
                        throw new ApiException("From and to dates are required");
                }
                if (to.isBefore(from)) {
                        throw new ApiException("Date To cannot be earlier than Date From");
                }
                List<Sale> sales = filterSalesByInvoiceDateRange(from, to).stream()
                                .filter(sale -> matchesHourRange(sale, fromHour, toHour))
                                .filter(sale -> matchesEmployee(sale, employeeId))
                                .toList();

                Map<LocalDate, List<Sale>> byDate = sales.stream()
                                .collect(Collectors.groupingBy(
                                                this::resolveSaleInvoiceDate,
                                                LinkedHashMap::new,
                                                Collectors.toList()));

                List<ReportDtos.TaxReportRow> rows = byDate.entrySet().stream()
                                .sorted(Map.Entry.comparingByKey())
                                .map(entry -> {
                                        List<Sale> daySales = entry.getValue();
                                        ReportDtos.TaxReportRow row = new ReportDtos.TaxReportRow();
                                        row.setDate(entry.getKey());
                                        row.setTaxableSales(daySales.stream()
                                                        .map(this::taxableSalesOf)
                                                        .reduce(BigDecimal.ZERO, BigDecimal::add));
                                        row.setTaxCollected(daySales.stream()
                                                        .map(Sale::getTaxAmount)
                                                        .map(this::safe)
                                                        .reduce(BigDecimal.ZERO, BigDecimal::add));
                                        row.setSalesCount(daySales.size());
                                        return row;
                                }).collect(Collectors.toList());

                BigDecimal totalTax = sales.stream().map(Sale::getTaxAmount).map(this::safe)
                                .reduce(BigDecimal.ZERO, BigDecimal::add);

                ReportDtos.TaxRangeReportResponse response = new ReportDtos.TaxRangeReportResponse();
                response.setFromDate(from);
                response.setToDate(to);
                response.setRows(paginate(rows, page, size));
                response.setTotalTaxCollected(totalTax);
                return response;
        }

        @Transactional(readOnly = true)
        public byte[] dailyZReportPdf(LocalDate date) {
                ReportDtos.DailyZReport report = dailyZReport(date);
                String html = generateZReportHtml(report);
                return pdfService.renderHtmlToPdf(html);
        }

        @Transactional(readOnly = true)
        public ReportDtos.DailyZReport dailyZReport(LocalDate date) {
                // limited to the store this request's report is for (ReportStoreScope); every store when it has none
                Long scopedStore = reportStoreScope == null ? null : reportStoreScope.current();
                ReportDtos.DailyFinancials fin = scopedStore == null ? dailyFinancialReportService.build(date)
                                : dailyFinancialReportService.build(date, new DailyFinancialReportService.Filter(scopedStore, null, null, null));
                ReportDtos.DailySales sales = fin.getTotals().getSales();

                ReportDtos.DailyZReport report = new ReportDtos.DailyZReport();
                report.setDate(date.toString());
                report.setTransactionCount((int) sales.getSalesCount());
                report.setTotalSales(sales.getTotalSales());
                Map<String, BigDecimal> methodTotals = new java.util.LinkedHashMap<>();
                fin.getTotals().getPayments().getByMethod().forEach(m -> methodTotals.put(m.getMethod(), m.getTotal()));
                report.setPaymentMethodBreakdown(methodTotals);
                report.setTopProducts(dailyFinancialReportService.topProducts(date, fin));
                report.setShifts(dailyFinancialReportService.shiftSummaries(fin));
                return report;
        }

        public String generateZReportHtml(ReportDtos.DailyZReport report) {
                var settings = businessSettingsRepository.findAll().stream().findFirst().orElse(null);

                StringBuilder html = new StringBuilder();
                html.append("<!DOCTYPE html><html><head><meta charset='UTF-8'/>")
                                .append("<style>")
                                .append("body { font-family: Arial, sans-serif; font-size: 12px; max-width: 800px; margin: 0 auto; padding: 20px; }")
                                .append(".header { text-align: center; border-bottom: 2px solid #333; padding-bottom: 10px; margin-bottom: 20px; }")
                                .append(".title { font-size: 20px; font-weight: bold; }")
                                .append(".section { margin: 20px 0; }")
                                .append(".section-title { font-size: 14px; font-weight: bold; background: #f0f0f0; padding: 5px; margin-bottom: 10px; }")
                                .append("table { width: 100%; border-collapse: collapse; }")
                                .append("th, td { border: 1px solid #ddd; padding: 8px; text-align: left; }")
                                .append("th { background: #f8f8f8; }")
                                .append(".text-right { text-align: right; }")
                                .append(".total-row { font-weight: bold; background: #f0f0f0; }")
                                .append("</style></head><body>");

                html.append("<div class='header'>")
                                .append("<div class='title'>DAILY Z-REPORT</div>");
                if (settings != null) {
                        html.append("<div>").append(escHtml(settings.getBusinessName())).append("</div>")
                                        .append("<div>").append(escHtml(settings.getAddress())).append("</div>")
                                        .append("<div>").append(escHtml(settings.getPhone())).append("</div>");
                }
                html.append("<div>Report Date: ").append(escHtml(report.getDate())).append("</div>")
                                .append("<div>Generated: ").append(java.time.LocalDateTime.now()).append("</div>")
                                .append("</div>");

                html.append("<div class='section'>")
                                .append("<div class='section-title'>SALES SUMMARY</div>")
                                .append("<table>")
                                .append("<tr><th>Metric</th><th class='text-right'>Value</th></tr>")
                                .append("<tr><td>Total Transactions</td><td class='text-right'>")
                                .append(report.getTransactionCount()).append("</td></tr>")
                                .append("<tr class='total-row'><td>TOTAL SALES</td><td class='text-right'>៛")
                                .append(String.format("%,.2f", report.getTotalSales())).append("</td></tr>")
                                .append("</table>")
                                .append("</div>");

                Map<String, BigDecimal> paymentBreakdown = report.getPaymentMethodBreakdown() != null
                                ? report.getPaymentMethodBreakdown()
                                : java.util.Collections.emptyMap();

                html.append("<div class='section'>")
                                .append("<div class='section-title'>PAYMENT METHOD BREAKDOWN</div>")
                                .append("<table>")
                                .append("<tr><th>Method</th><th class='text-right'>Amount</th></tr>");
                paymentBreakdown.forEach((method, total) -> {
                        html.append("<tr><td>").append(escHtml(method)).append("</td><td class='text-right'>៛")
                                        .append(String.format("%,.2f", total)).append("</td></tr>");
                });
                html.append("</table></div>");

                html.append("<div class='section'>")
                                .append("<div class='section-title'>SHIFT SUMMARY</div>")
                                .append("<table>")
                                .append("<tr><th>Shift ID</th><th>Opened By</th><th>Status</th><th class='text-right'>Variance</th></tr>");
                report.getShifts().forEach(shift -> {
                        html.append("<tr><td>").append(shift.getShiftId()).append("</td>")
                                        .append("<td>").append(shift.getOpenedBy() != null ? escHtml(shift.getOpenedBy()) : "-")
                                        .append("</td>")
                                        .append("<td>").append(escHtml(shift.getStatus())).append("</td>")
                                        .append("<td class='text-right'>")
                                        .append(shift.getVariance() != null
                                                        ? String.format("៛%,.2f", shift.getVariance())
                                                        : "-")
                                        .append("</td></tr>");
                });
                html.append("</table></div>");

                html.append("</body></html>");
                return html.toString();
        }

        private static String escHtml(String value) {
                return value == null ? "" : org.springframework.web.util.HtmlUtils.htmlEscape(value);
        }

        private List<Sale> filterSalesByRange(java.time.Instant start, java.time.Instant end) {
                return inRequestStore(saleRepository.findReportSalesByCreatedAt(start, end, REPORT_STATUSES));
        }

        /** The sales of the store this request's report is limited to (see ReportStoreScope); all of them when it has none. */
        private List<Sale> inRequestStore(List<Sale> sales) {
                if (reportStoreScope == null || reportStoreScope.current() == null) {
                        return sales;
                }
                return sales.stream()
                                .filter(sale -> reportStoreScope.admits(sale.getShift() == null || sale.getShift().getStore() == null
                                                ? null : sale.getShift().getStore().getId()))
                                .collect(Collectors.toList());
        }

        private List<Sale> filterSalesByInvoiceDateRange(LocalDate from, LocalDate to) {
                return inRequestStore(saleRepository.findReportSalesByInvoiceDate(
                                from,
                                to,
                                com.kaknnea.pos.util.BusinessTime.startOfDay(from),
                                com.kaknnea.pos.util.BusinessTime.endExclusive(to),
                                REPORT_STATUSES));
        }

        /**
         * Hour-of-day filter shared by the range-based reports. When both bounds are null, no
         * filtering is applied. Hours are evaluated in {@link #REPORT_ZONE} so the "hour" a sale
         * happened in matches what a cashier in that timezone would expect.
         */
        private boolean matchesHourRange(Sale sale, Integer fromHour, Integer toHour) {
                if (fromHour == null && toHour == null) {
                        return true;
                }
                if (sale.getCreatedAt() == null) {
                        return false;
                }
                int hour = sale.getCreatedAt().atZone(REPORT_ZONE).getHour();
                if (fromHour != null && hour < fromHour) {
                        return false;
                }
                if (toHour != null && hour > toHour) {
                        return false;
                }
                return true;
        }

        /**
         * employeeId filters against {@link Sale#getCreatedBy()} - the cashier who rang up the
         * sale. Same identity already used by cashierId on /sales and /sales-summary.
         */
        private boolean matchesEmployee(Sale sale, Long employeeId) {
                return employeeId == null
                                || (sale.getCreatedBy() != null && employeeId.equals(sale.getCreatedBy().getId()));
        }

        /**
         * Manual pagination over an already-computed in-memory list. Mirrors the Page JSON shape
         * (content/totalElements/totalPages/number/size) used by repository-backed Page<T>
         * endpoints elsewhere in the app (e.g. ProductController.search).
         */
        private <T> Page<T> paginate(List<T> items, int page, int size) {
                int safePage = Math.max(0, page);
                int safeSize = Math.min(Math.max(1, size), 200);
                int total = items.size();
                int fromIndex = Math.min(safePage * safeSize, total);
                int toIndex = Math.min(fromIndex + safeSize, total);
                List<T> content = items.subList(fromIndex, toIndex);
                return new PageImpl<>(content, PageRequest.of(safePage, safeSize), total);
        }

        /** Mirrors the write-side JSON shape produced at checkout for SaleLine.modifierData. */
        private static class ModifierSelectionJson {
                public Long groupId;
                public String groupName;
                public Long optionId;
                public String optionName;
                public BigDecimal priceDelta;
        }

        private LocalDate resolveSaleInvoiceDate(Sale sale) {
                if (sale.getOrderDate() != null) {
                        return sale.getOrderDate();
                }
                if (sale.getCreatedAt() != null) {
                        return sale.getCreatedAt().atZone(REPORT_ZONE).toLocalDate();
                }
                return LocalDate.now(REPORT_ZONE);
        }

        private LocalDate resolvePurchaseOrderDate(com.kaknnea.pos.domain.PurchaseOrder order) {
                if (order.getOrderedAt() != null) {
                        return com.kaknnea.pos.util.BusinessTime.dateOf(order.getOrderedAt());
                }
                if (order.getCreatedAt() != null) {
                        return com.kaknnea.pos.util.BusinessTime.dateOf(order.getCreatedAt());
                }
                return com.kaknnea.pos.util.BusinessTime.today();
        }

        private LocalDate resolveGoodsReceiptDate(GoodsReceipt receipt) {
                if (receipt.getReceivedAt() != null) {
                        return com.kaknnea.pos.util.BusinessTime.dateOf(receipt.getReceivedAt());
                }
                if (receipt.getCreatedAt() != null) {
                        return com.kaknnea.pos.util.BusinessTime.dateOf(receipt.getCreatedAt());
                }
                return com.kaknnea.pos.util.BusinessTime.today();
        }

        private boolean matchesRange(LocalDate date, LocalDate from, LocalDate to) {
                return date != null && !date.isBefore(from) && !date.isAfter(to);
        }

        private boolean matchesStore(com.kaknnea.pos.domain.Store store, Long storeId) {
                return store != null && storeId.equals(store.getId());
        }

        private boolean matchesMethod(String actualMethod, String selectedMethod) {
                if (selectedMethod == null) {
                        return true;
                }
                return selectedMethod.equalsIgnoreCase(actualMethod);
        }

        private boolean matchesDirection(String actualDirection, String selectedDirection) {
                return selectedDirection == null
                                || "ALL".equalsIgnoreCase(selectedDirection)
                                || selectedDirection.equalsIgnoreCase(actualDirection);
        }

        private LocalDate resolvePaymentDate(Payment payment) {
                if (payment.getCreatedAt() != null) {
                        return com.kaknnea.pos.util.BusinessTime.dateOf(payment.getCreatedAt());
                }
                return com.kaknnea.pos.util.BusinessTime.today();
        }

        private LocalDate resolveSupplierPaymentDate(com.kaknnea.pos.domain.SupplierPayment payment) {
                if (payment.getPaidAt() != null) {
                        return com.kaknnea.pos.util.BusinessTime.dateOf(payment.getPaidAt());
                }
                if (payment.getCreatedAt() != null) {
                        return com.kaknnea.pos.util.BusinessTime.dateOf(payment.getCreatedAt());
                }
                return com.kaknnea.pos.util.BusinessTime.today();
        }

        private com.kaknnea.pos.domain.Store resolvePaymentStore(Payment payment) {
                com.kaknnea.pos.domain.Store directStore = safelyResolve(payment::getStore);
                if (directStore != null) {
                        return directStore;
                }
                Sale sale = safelyResolve(payment::getSale);
                if (sale != null && safelyResolve(sale::getShift) != null) {
                        return safelyResolve(() -> sale.getShift().getStore());
                }
                com.kaknnea.pos.domain.Shift shift = safelyResolve(payment::getShift);
                if (shift != null) {
                        return safelyResolve(shift::getStore);
                }
                return null;
        }

        private com.kaknnea.pos.domain.Store resolveSupplierPaymentStore(com.kaknnea.pos.domain.SupplierPayment payment) {
                if (payment.getSupplierInvoice() != null) {
                        return payment.getSupplierInvoice().getStore();
                }
                return null;
        }

        private String resolveCustomerPaymentMethod(Payment payment) {
                if (payment.getMethod() != null && !payment.getMethod().isBlank()) {
                        return payment.getMethod().trim().toUpperCase();
                }
                if (payment.getPaymentMethod() != null) {
                        return payment.getPaymentMethod().name();
                }
                return "CASH";
        }

        private String resolveSupplierPaymentMethod(com.kaknnea.pos.domain.SupplierPayment payment) {
                if (payment.getPaymentMethod() != null && !payment.getPaymentMethod().isBlank()) {
                        return payment.getPaymentMethod().trim().toUpperCase();
                }
                return "CASH";
        }

        private String normalizeFilter(String value) {
                if (value == null || value.isBlank() || "ALL".equalsIgnoreCase(value)) {
                        return null;
                }
                return value.trim().toUpperCase();
        }

        private String normalizeDirection(String value) {
                if (value == null || value.isBlank() || "ALL".equalsIgnoreCase(value)) {
                        return "ALL";
                }
                return value.trim().toUpperCase();
        }

        private ReportDtos.PaymentMovementRow toIncomingPaymentRow(Payment payment) {
                ReportDtos.PaymentMovementRow row = new ReportDtos.PaymentMovementRow();
                Sale sale = safelyResolve(payment::getSale);
                Customer paymentCustomer = safelyResolve(payment::getCustomer);
                Customer saleCustomer = sale != null ? safelyResolve(sale::getCustomer) : null;
                com.kaknnea.pos.domain.Store store = resolvePaymentStore(payment);
                row.setDate(resolvePaymentDate(payment));
                row.setDirection("IN");
                row.setSourceType("SALE");
                row.setSaleId(sale != null ? sale.getId() : null);
                row.setCustomerId(paymentCustomer != null ? paymentCustomer.getId() : (saleCustomer != null ? saleCustomer.getId() : null));
                row.setDocumentNumber(sale != null ? DocumentNumberUtil.saleNumber(sale) : null);
                row.setReferenceNumber(firstNonBlank(DocumentNumberUtil.paymentReference(payment), payment.getTransactionId()));
                row.setCounterpartyName(resolvePaymentCounterparty(payment));
                row.setStoreId(store != null ? store.getId() : null);
                row.setStoreName(store != null ? store.getName() : null);
                row.setPaymentMethod(resolveCustomerPaymentMethod(payment));
                row.setAmount(safe(payment.getAmount()));
                return row;
        }

        private boolean matchesPaymentCustomer(Payment payment, Long customerId) {
                Customer paymentCustomer = safelyResolve(payment::getCustomer);
                if (paymentCustomer != null && customerId.equals(paymentCustomer.getId())) {
                        return true;
                }
                Sale sale = safelyResolve(payment::getSale);
                Customer saleCustomer = sale != null ? safelyResolve(sale::getCustomer) : null;
                return saleCustomer != null && customerId.equals(saleCustomer.getId());
        }

        private ReportDtos.PaymentMovementRow toOutgoingPaymentRow(com.kaknnea.pos.domain.SupplierPayment payment) {
                ReportDtos.PaymentMovementRow row = new ReportDtos.PaymentMovementRow();
                var supplier = payment.getSupplierInvoice() != null ? payment.getSupplierInvoice().getSupplier() : null;
                row.setDate(resolveSupplierPaymentDate(payment));
                row.setDirection("OUT");
                row.setSourceType("SUPPLIER_BILL");
                row.setDocumentNumber(payment.getSupplierInvoice() != null ? payment.getSupplierInvoice().getInvoiceNumber() : null);
                row.setReferenceNumber(payment.getReference());
                row.setSupplierId(supplier != null ? supplier.getId() : null);
                row.setCounterpartyName(supplier != null ? supplier.getName() : null);
                row.setStoreId(resolveSupplierPaymentStore(payment) != null ? resolveSupplierPaymentStore(payment).getId() : null);
                row.setStoreName(resolveSupplierPaymentStore(payment) != null ? resolveSupplierPaymentStore(payment).getName() : null);
                row.setPaymentMethod(resolveSupplierPaymentMethod(payment));
                row.setAmount(safe(payment.getAmount()));
                return row;
        }

        private boolean matchesSupplierPaymentSupplier(com.kaknnea.pos.domain.SupplierPayment payment, Long supplierId) {
                return payment.getSupplierInvoice() != null
                                && payment.getSupplierInvoice().getSupplier() != null
                                && supplierId.equals(payment.getSupplierInvoice().getSupplier().getId());
        }

        private String resolvePaymentCounterparty(Payment payment) {
                Customer paymentCustomer = safelyResolve(payment::getCustomer);
                if (paymentCustomer != null) {
                        String customerName = resolveCustomerName(paymentCustomer);
                        if (customerName != null) {
                                return customerName;
                        }
                }
                Sale sale = safelyResolve(payment::getSale);
                Customer saleCustomer = sale != null ? safelyResolve(sale::getCustomer) : null;
                if (saleCustomer != null) {
                        return resolveCustomerName(saleCustomer);
                }
                return null;
        }

        private String resolveCustomerName(Customer customer) {
                if (customer == null) {
                        return null;
                }
                try {
                        return firstNonBlank(
                                        firstNonBlank(customer.getDisplayName(), customer.getNameEn()),
                                        firstNonBlank(customer.getNameKm(), customer.getContactPerson()));
                } catch (EntityNotFoundException | org.hibernate.ObjectNotFoundException ex) {
                        return null;
                }
        }

        private <T> T safelyResolve(Supplier<T> supplier) {
                try {
                        return supplier.get();
                } catch (EntityNotFoundException | org.hibernate.ObjectNotFoundException ex) {
                        return null;
                }
        }

        private ReportDtos.ExpenseReportRow toExpenseReportRow(Expense expense) {
                ReportDtos.ExpenseReportRow row = new ReportDtos.ExpenseReportRow();
                row.setStoreName(expense.getStore() == null ? null : expense.getStore().getName());
                row.setDate(expense.getExpenseDate());
                row.setExpenseNumber(expense.getExpenseNumber());
                row.setCategoryId(expense.getCategory() != null ? expense.getCategory().getId() : null);
                row.setCategoryNameEn(expense.getCategory() != null ? expense.getCategory().getNameEn() : null);
                row.setCategoryNameKm(expense.getCategory() != null ? expense.getCategory().getNameKm() : null);
                row.setDescription(expense.getDescription());
                row.setStatus(expense.getStatus());
                row.setPaymentMethod(expense.getPaymentMethod());
                row.setReference(expense.getReference());
                row.setApprovedByName(expense.getApprovedBy() != null ? expense.getApprovedBy().getFullName() : null);
                row.setAmount(safe(expense.getAmount()));
                return row;
        }

        private String firstNonBlank(String left, String right) {
                if (left != null && !left.isBlank()) {
                        return left;
                }
                return right;
        }

        private String reportDocumentNumber(Sale sale) {
                String displayName = trimToNull(sale.getDisplayName());
                if (displayName != null) {
                        return displayName;
                }
                return DocumentNumberUtil.displaySaleNumber(sale);
        }

        private String trimToNull(String value) {
                if (value == null) {
                        return null;
                }
                String trimmed = value.trim();
                return trimmed.isEmpty() ? null : trimmed;
        }

        private String safeText(String value) {
                return value == null ? "" : value;
        }

        private ReportDtos.PurchaseSummaryRow emptyPurchaseSummaryRow(LocalDate date) {
                ReportDtos.PurchaseSummaryRow row = new ReportDtos.PurchaseSummaryRow();
                row.setDate(date);
                row.setOrderedValue(BigDecimal.ZERO);
                row.setReceivedValue(BigDecimal.ZERO);
                row.setBilledValue(BigDecimal.ZERO);
                row.setPaidValue(BigDecimal.ZERO);
                row.setOutstandingValue(BigDecimal.ZERO);
                return row;
        }

        private BigDecimal safe(BigDecimal value) {
                return value == null ? BigDecimal.ZERO : value;
        }

        private BigDecimal sumPurchaseOrderAmounts(List<com.kaknnea.pos.domain.PurchaseOrder> purchaseOrders) {
                return purchaseOrders.stream()
                                .map(com.kaknnea.pos.domain.PurchaseOrder::getTotalAmount)
                                .map(this::safe)
                                .reduce(BigDecimal.ZERO, BigDecimal::add);
        }

        private BigDecimal sumGoodsReceiptAmounts(List<GoodsReceipt> goodsReceipts) {
                return goodsReceipts.stream()
                                .map(GoodsReceipt::getTotalAmount)
                                .map(this::safe)
                                .reduce(BigDecimal.ZERO, BigDecimal::add);
        }

        private BigDecimal sumSupplierInvoiceField(
                        List<com.kaknnea.pos.domain.SupplierInvoice> supplierInvoices,
                        java.util.function.Function<com.kaknnea.pos.domain.SupplierInvoice, BigDecimal> mapper) {
                return supplierInvoices.stream()
                                .map(mapper)
                                .map(this::safe)
                                .reduce(BigDecimal.ZERO, BigDecimal::add);
        }

        private long distinctSupplierCount(
                        List<com.kaknnea.pos.domain.PurchaseOrder> purchaseOrders,
                        List<GoodsReceipt> goodsReceipts,
                        List<com.kaknnea.pos.domain.SupplierInvoice> supplierInvoices) {
                return java.util.stream.Stream.concat(
                                purchaseOrders.stream().map(com.kaknnea.pos.domain.PurchaseOrder::getSupplier),
                                java.util.stream.Stream.concat(
                                                goodsReceipts.stream().map(GoodsReceipt::getSupplier),
                                                supplierInvoices.stream().map(com.kaknnea.pos.domain.SupplierInvoice::getSupplier)))
                                .filter(java.util.Objects::nonNull)
                                .map(supplier -> supplier.getId())
                                .distinct()
                                .count();
        }

        private List<ReportDtos.ShiftSummary> shiftSummariesByRange(java.time.Instant start, java.time.Instant end) {
                var shifts = shiftRepository.findByOpenedAtGreaterThanEqualAndOpenedAtLessThanOrderByOpenedAtAsc(start, end)
                                .stream()
                                .filter(shift -> reportStoreScope == null || reportStoreScope.admits(
                                                shift.getStore() != null ? shift.getStore().getId()
                                                                : shift.getRegister() != null && shift.getRegister().getStore() != null
                                                                                ? shift.getRegister().getStore().getId() : null))
                                .toList();

                return shifts.stream().map(shift -> {
                        ReportDtos.ShiftSummary summary = new ReportDtos.ShiftSummary();
                        summary.setShiftId(shift.getId());
                        summary.setOpenedBy(shift.getOpenedBy() != null ? shift.getOpenedBy().getFullName() : null);
                        summary.setOpenedAt(shift.getOpenedAt());
                        summary.setClosedAt(shift.getClosedAt());
                        summary.setOpeningCash(shift.getOpeningCash());
                        summary.setClosingCash(shift.getClosingCash());
                        summary.setExpectedCash(shift.getExpectedCash());
                        summary.setVariance(shift.getVariance());
                        summary.setStatus(shift.getStatus());
                        if (shift.getId() != null) {
                                var view = saleRepository.salesByShift(shift.getId());
                                if (view != null) {
                                        summary.setSalesTotal(view.getTotal());
                                        summary.setSalesCount(view.getCount());
                                }
                        }
                        return summary;
                }).collect(Collectors.toList());
        }

        public List<ReportDtos.StockMovementRow> stockMovements(LocalDate from, LocalDate to) {
                var start = com.kaknnea.pos.util.BusinessTime.startOfDay(from);
                var end = com.kaknnea.pos.util.BusinessTime.endExclusive(to);
                return stockMovementRepository.findByCreatedAtGreaterThanEqualAndCreatedAtLessThanOrderByCreatedAtDesc(start, end).stream()
                                .filter(m -> reportStoreScope == null || reportStoreScope.current() == null
                                                || (m.getStore() != null && reportStoreScope.current().equals(m.getStore().getId())))
                                .map(m -> {
                                        ReportDtos.StockMovementRow row = new ReportDtos.StockMovementRow();
                                        row.setProductId(m.getProduct().getId());
                                        row.setProductNameEn(m.getProduct().getNameEn());
                                        row.setMovementType(m.getMovementType());
                                        row.setQuantity(m.getQuantity());
                                        row.setStoreId(m.getStore().getId());
                                        row.setCreatedAt(m.getCreatedAt().toString());
                                        return row;
                                }).collect(Collectors.toList());
        }

        public List<ReportDtos.AuditTrailRow> auditTrailReport(LocalDate from, LocalDate to) {
                return auditLogsInRange(from, to).stream()
                                .map(this::toAuditTrailRow)
                                .collect(Collectors.toList());
        }

        public List<ReportDtos.AuditTrailRow> auditCategoryReport(String category, LocalDate from, LocalDate to) {
                return auditLogsInRange(from, to).stream()
                                .filter(log -> auditCategoryMatches(category, log))
                                .map(this::toAuditTrailRow)
                                .collect(Collectors.toList());
        }

        public List<ReportDtos.LoginHistoryRow> loginHistoryReport(LocalDate from, LocalDate to) {
                var start = reportStart(from);
                var end = reportEnd(to);
                boolean isSuperAdmin = com.kaknnea.pos.util.RoleUtil.hasRole(com.kaknnea.pos.security.RoleConstants.SUPER_ADMIN);
                Instant enabledSince = (!isSuperAdmin && featureModuleService != null)
                                ? featureModuleService.enabledSince(FeatureModuleService.AUDIT_LOGS)
                                : null;
                if (enabledSince != null && enabledSince.isAfter(start)) {
                        start = enabledSince;
                }
                return loginAuditRepository.findTop500ByCreatedAtGreaterThanEqualAndCreatedAtLessThanOrderByCreatedAtDesc(start, end).stream()
                                .filter(audit -> {
                                        if (isSuperAdmin) return true;
                                        if (audit.getUser() != null && audit.getUser().getRoles().stream()
                                                        .anyMatch(r -> com.kaknnea.pos.security.RoleConstants.SUPER_ADMIN.equalsIgnoreCase(r.getName()))) {
                                                return false;
                                        }
                                        return true;
                                })
                                .map(this::toLoginHistoryRow)
                                .collect(Collectors.toList());
        }

        public List<ReportDtos.StockAdjustmentAuditRow> stockAdjustmentAuditReport(LocalDate from, LocalDate to) {
                var start = reportStart(from);
                var end = reportEnd(to);
                return stockMovementRepository.findAdjustmentAuditMovements(start, end).stream()
                                .filter(movement -> reportStoreScope == null
                                                || reportStoreScope.admits(movement.getStore() == null ? null : movement.getStore().getId()))
                                .map(this::toStockAdjustmentRow)
                                .collect(Collectors.toList());
        }

        public List<ReportDtos.StockCountVarianceRow> stockCountVarianceReport(LocalDate from, LocalDate to) {
                List<ReportDtos.StockCountVarianceRow> varianceRows = inventorySnapshotRepository.findTop500BySnapshotDateBetweenOrderByCreatedAtDesc(from, to).stream()
                                .filter(snapshot -> reportStoreScope == null
                                                || reportStoreScope.admits(snapshot.getStore() == null ? null : snapshot.getStore().getId()))
                                .filter(snapshot -> snapshot.getCountedQuantity() != null
                                                || snapshot.getVarianceQuantity() != null)
                                .map(this::toStockCountVarianceRow)
                                .collect(Collectors.toList());
                if (!varianceRows.isEmpty()) {
                        return varianceRows;
                }
                return stockItemRepository.findStockCountFallbackRows(PageRequest.of(0, 500)).stream()
                                .filter(item -> reportStoreScope == null
                                                || reportStoreScope.admits(item.getStore() == null ? null : item.getStore().getId()))
                                .map(this::toUncountedStockCountRow)
                                .collect(Collectors.toList());
        }

        public List<ReportDtos.CashAdjustmentRow> cashAdjustmentReport(LocalDate from, LocalDate to) {
                var start = reportStart(from);
                var end = reportEnd(to);
                return shiftRepository.findCashAdjustmentShifts(start, end).stream()
                                .filter(shift -> reportStoreScope == null || reportStoreScope.admits(shift.getStore() != null ? shift.getStore().getId()
                                                : shift.getRegister() != null && shift.getRegister().getStore() != null
                                                                ? shift.getRegister().getStore().getId() : null))
                                .map(this::toCashAdjustmentRow)
                                .collect(Collectors.toList());
        }

        private List<AuditLog> auditLogsInRange(LocalDate from, LocalDate to) {
                var start = reportStart(from);
                var end = reportEnd(to);
                boolean isSuperAdmin = com.kaknnea.pos.util.RoleUtil.hasRole(com.kaknnea.pos.security.RoleConstants.SUPER_ADMIN);
                Instant enabledSince = (!isSuperAdmin && featureModuleService != null)
                                ? featureModuleService.enabledSince(FeatureModuleService.AUDIT_LOGS)
                                : null;
                if (enabledSince != null && enabledSince.isAfter(start)) {
                        start = enabledSince;
                }
                List<AuditLog> rows = auditLogRepository.findTop500ByCreatedAtGreaterThanEqualAndCreatedAtLessThanOrderByCreatedAtDesc(start, end);
                if (isSuperAdmin) {
                        return rows;
                }
                return rows.stream()
                                .filter(a -> !AuditService.SCOPE_PLATFORM.equalsIgnoreCase(a.getScope()))
                                .filter(a -> !com.kaknnea.pos.security.RoleConstants.SUPER_ADMIN.equalsIgnoreCase(a.getActorRole()))
                                .filter(a -> reportStoreScope == null || a.getStoreId() == null || reportStoreScope.admits(a.getStoreId()))
                                .collect(Collectors.toList());
        }

        private ReportDtos.AuditTrailRow toAuditTrailRow(AuditLog log) {
                ReportDtos.AuditTrailRow row = new ReportDtos.AuditTrailRow();
                row.setDateTime(log.getCreatedAt());
                row.setUser(actorName(log));
                row.setEntity(log.getEntity());
                row.setEntityId(log.getEntityId());
                row.setModule(moduleLabel(log));
                row.setAction(humanize(log.getAction()));
                row.setReference(referenceLabel(log));
                row.setBeforeJson(log.getBeforeJson());
                row.setAfterJson(log.getAfterJson());
                return row;
        }

        private ReportDtos.LoginHistoryRow toLoginHistoryRow(LoginAudit audit) {
                ReportDtos.LoginHistoryRow row = new ReportDtos.LoginHistoryRow();
                row.setEmail(audit.getEmail());
                row.setUser(audit.getUser() != null ? audit.getUser().getFullName() : audit.getEmail());
                row.setIpAddress(audit.getIpAddress());
                row.setDevice(deviceLabel(audit.getUserAgent()));
                row.setBrowser(browserLabel(audit.getUserAgent()));
                row.setLoginTime(audit.getCreatedAt());
                row.setLogoutTime(null);
                row.setStatus(audit.isSuccess() ? "Success" : "Failed");
                return row;
        }

        private ReportDtos.StockAdjustmentAuditRow toStockAdjustmentRow(StockMovement movement) {
                ReportDtos.StockAdjustmentAuditRow row = new ReportDtos.StockAdjustmentAuditRow();
                row.setAdjustmentNo("ADJ-" + String.format("%05d", movement.getId() == null ? 0 : movement.getId()));
                row.setProduct(movement.getProduct() != null ? movement.getProduct().getNameEn() : "-");
                row.setOldQty(null);
                row.setNewQty(null);
                row.setDifference(movement.getQuantity());
                row.setReason(movement.getReason());
                row.setCreatedBy(movement.getCreatedBy());
                row.setDateTime(movement.getCreatedAt());
                return row;
        }

        private ReportDtos.StockCountVarianceRow toStockCountVarianceRow(InventorySnapshot snapshot) {
                ReportDtos.StockCountVarianceRow row = new ReportDtos.StockCountVarianceRow();
                row.setProduct(snapshot.getProduct() != null ? snapshot.getProduct().getNameEn() : "-");
                row.setStore(snapshot.getStore() != null ? snapshot.getStore().getName() : "-");
                row.setDate(snapshot.getSnapshotDate());
                row.setSystemQty(snapshot.getQuantity());
                row.setExpectedAtCount(snapshot.getExpectedAtCount());
                row.setCountedQty(snapshot.getCountedQuantity());
                row.setVariance(snapshot.getVarianceQuantity());
                row.setAppliedVariance(snapshot.getAppliedVariance());
                row.setStatus(snapshot.getCountStatus());
                return row;
        }

        private ReportDtos.StockCountVarianceRow toUncountedStockCountRow(StockItem item) {
                ReportDtos.StockCountVarianceRow row = new ReportDtos.StockCountVarianceRow();
                row.setProduct(item.getProduct() != null ? item.getProduct().getNameEn() : "-");
                row.setStore(item.getStore() != null ? item.getStore().getName() : "-");
                row.setDate(item.getUpdatedAt() == null ? LocalDate.now(REPORT_ZONE) : item.getUpdatedAt().atZone(REPORT_ZONE).toLocalDate());
                row.setSystemQty(safe(item.getQuantity()));
                row.setCountedQty(null);
                row.setVariance(null);
                row.setStatus("Not Counted");
                return row;
        }

        private ReportDtos.CashAdjustmentRow toCashAdjustmentRow(Shift shift) {
                ReportDtos.CashAdjustmentRow row = new ReportDtos.CashAdjustmentRow();
                row.setDate(shift.getClosedAt().atZone(REPORT_ZONE).toLocalDate());
                row.setCashier(shift.getOpenedBy() != null ? shift.getOpenedBy().getFullName() : "-");
                row.setExpectedCash(shift.getExpectedCash());
                row.setActualCash(shift.getClosingCash());
                row.setDifference(shift.getVariance());
                row.setStatus(shift.getStatus());
                return row;
        }

        private boolean auditCategoryMatches(String category, AuditLog log) {
                String key = Optional.ofNullable(category).orElse("").toLowerCase();
                String searchable = String.join(" ",
                                Optional.ofNullable(log.getAction()).orElse(""),
                                Optional.ofNullable(log.getEntity()).orElse(""),
                                Optional.ofNullable(log.getEntityId()).orElse(""),
                                Optional.ofNullable(log.getBeforeJson()).orElse(""),
                                Optional.ofNullable(log.getAfterJson()).orElse(""))
                                .toLowerCase();
                return switch (key) {
                        case "price-change" -> containsAny(searchable, "price", "unitprice", "sellprice", "costprice");
                        case "permission-change" -> containsAny(searchable, "role", "permission", "user_role");
                        case "deleted-transactions" -> containsAny(searchable, "delete", "void", "removed");
                        case "financial-adjustment" -> containsAny(searchable, "journal", "finance", "accounting",
                                        "financial", "correction");
                        case "approval-history" -> containsAny(searchable, "approve", "approval", "reject",
                                        "approved");
                        case "api-integration" -> containsAny(searchable, "api", "integration", "webhook", "sync");
                        case "error-log" -> containsAny(searchable, "error", "failed", "exception");
                        case "data-change" -> log.getBeforeJson() != null || log.getAfterJson() != null;
                        default -> true;
                };
        }

        private String actorName(AuditLog log) {
                if (log.getActor() == null) {
                        return "System";
                }
                return Optional.ofNullable(log.getActor().getFullName())
                                .filter(name -> !name.isBlank())
                                .orElse(log.getActor().getEmail());
        }

        private String moduleLabel(AuditLog log) {
                String entity = Optional.ofNullable(log.getEntity()).orElse("");
                if (!entity.isBlank()) {
                        return humanize(entity);
                }
                String action = Optional.ofNullable(log.getAction()).orElse("");
                int index = action.indexOf('_');
                return humanize(index > 0 ? action.substring(0, index) : action);
        }

        private String referenceLabel(AuditLog log) {
                if (log.getEntityId() != null && !log.getEntityId().isBlank()) {
                        return log.getEntityId();
                }
                return Optional.ofNullable(log.getAction()).orElse("-");
        }

        private String humanize(String value) {
                String clean = Optional.ofNullable(value).orElse("-").replace('_', ' ').replace('-', ' ').trim();
                if (clean.isBlank()) {
                        return "-";
                }
                String[] parts = clean.toLowerCase().split("\\s+");
                return java.util.Arrays.stream(parts)
                                .map(part -> part.isBlank() ? part
                                                : part.substring(0, 1).toUpperCase() + part.substring(1))
                                .collect(Collectors.joining(" "));
        }

        private String deviceLabel(String userAgent) {
                String agent = Optional.ofNullable(userAgent).orElse("").toLowerCase();
                if (agent.contains("android")) return "Android";
                if (agent.contains("iphone") || agent.contains("ipad")) return "iOS";
                if (agent.contains("windows")) return "Windows PC";
                if (agent.contains("mac")) return "Mac";
                if (agent.contains("linux")) return "Linux";
                return userAgent == null || userAgent.isBlank() ? "-" : "Device";
        }

        private String browserLabel(String userAgent) {
                String agent = Optional.ofNullable(userAgent).orElse("").toLowerCase();
                if (agent.contains("edg/")) return "Edge";
                if (agent.contains("chrome/")) return "Chrome";
                if (agent.contains("firefox/")) return "Firefox";
                if (agent.contains("safari/")) return "Safari";
                return userAgent == null || userAgent.isBlank() ? "-" : "Browser";
        }

        private boolean containsAny(String value, String... needles) {
                String text = Optional.ofNullable(value).orElse("").toLowerCase();
                for (String needle : needles) {
                        if (text.contains(needle.toLowerCase())) {
                                return true;
                        }
                }
                return false;
        }

        private Instant reportStart(LocalDate from) {
                return from.atStartOfDay(REPORT_ZONE).toInstant();
        }

        private Instant reportEnd(LocalDate to) {
                return to.plusDays(1).atStartOfDay(REPORT_ZONE).toInstant();
        }

        public Map<String, Object> getShiftSummary(Long shiftId) {
                var shift = shiftRepository.findById(shiftId)
                                .orElseThrow(() -> new ApiException("Shift not found"));
                if (shift.getStore() != null && storeScope != null) {
                        storeScope.authorize(shift.getStore().getId(), "shift summary");
                }

                // Calculate cash sales for this shift
                var shiftSales = saleRepository.findByShiftIdAndStatus(shiftId, "PAID");
                var cashPayments = PaymentNetting.cashKept(shiftSales);

                var totalSales = shiftSales.stream()
                                .map(Sale::getGrandTotal)
                                .reduce(BigDecimal.ZERO, BigDecimal::add);

                Map<String, Object> summary = new java.util.HashMap<>();
                summary.put("shiftId", shift.getId());
                summary.put("status", shift.getStatus());
                summary.put("openedAt", shift.getOpenedAt());
                summary.put("closedAt", shift.getClosedAt());
                summary.put("openedBy", shift.getOpenedBy() != null ? shift.getOpenedBy().getFullName() : null);
                summary.put("openingCash", shift.getOpeningCash());
                summary.put("closingCash", shift.getClosingCash());
                summary.put("totalSales", totalSales);
                summary.put("cashPayments", cashPayments);
                summary.put("salesCount", shiftSales.size());

                // Expected cash comes from the single ledger-based calculation (same as shift close).
                var cash = shiftCashService.breakdown(shift);
                summary.put("cashSales", cash.cashSales());
                summary.put("cashRepayments", cash.cashRepayments());
                summary.put("cashRefunds", cash.cashRefunds());
                summary.put("manualCashEvents", cash.manualCashEvents());
                summary.put("expectedCash", cash.expectedCash());

                // Calculate variance if shift is closed
                if (shift.getClosingCash() != null) {
                        summary.put("variance", shift.getClosingCash().subtract(cash.expectedCash()));
                }

                return summary;
        }

        @Transactional(readOnly = true)
        public ReportDtos.SalesReportResponse salesReport(LocalDate fromDate, LocalDate toDate,
                        Long customerId, Long storeIdArg, Long cashierId, String paymentMethod,
                        Integer fromHour, Integer toHour, int page, int size) {
                final Long storeId = reportStoreScope == null ? storeIdArg : reportStoreScope.effective(storeIdArg);
                List<Sale> rangeSales = filterSalesByInvoiceDateRange(fromDate, toDate);

                // Apply optional filters
                List<Sale> sales = rangeSales.stream()
                                .filter(sale -> customerId == null
                                                || (sale.getCustomer() != null
                                                                && customerId.equals(sale.getCustomer().getId())))
                                .filter(sale -> storeId == null
                                                || (sale.getShift() != null && sale.getShift().getStore() != null
                                                                && storeId.equals(sale.getShift().getStore().getId())))
                                .filter(sale -> cashierId == null
                                                || (sale.getCreatedBy() != null
                                                                && cashierId.equals(sale.getCreatedBy().getId())))
                                .filter(sale -> paymentMethod == null || paymentMethod.isBlank()
                                                || "ALL".equalsIgnoreCase(paymentMethod)
                                                || (sale.getPayments() != null && sale.getPayments().stream()
                                                                .anyMatch(p -> paymentMethod
                                                                                .equalsIgnoreCase(p.getMethod()))))
                                .filter(sale -> matchesHourRange(sale, fromHour, toHour))
                                .toList();

                // Calculate summary from filtered list
                ReportDtos.SalesReportSummary summary = new ReportDtos.SalesReportSummary();
                summary.setFromDate(fromDate);
                summary.setToDate(toDate);
                summary.setTotalGrossSales(
                                sales.stream().map(this::salesReportGrossAmount).reduce(BigDecimal.ZERO, BigDecimal::add));
                summary.setTotalNetSales(
                                sales.stream().map(Sale::getGrandTotal).reduce(BigDecimal.ZERO, BigDecimal::add));
                summary.setTotalPaidAmount(
                                sales.stream().map(this::salesReportPaidAmount).reduce(BigDecimal.ZERO, BigDecimal::add));
                summary.setTotalBalance(
                                sales.stream().map(this::salesReportBalance).reduce(BigDecimal.ZERO, BigDecimal::add));
                summary.setTotalTax(sales.stream().map(Sale::getTaxAmount).reduce(BigDecimal.ZERO, BigDecimal::add));
                summary.setTotalDiscount(
                                sales.stream().map(Sale::getDiscountAmount).reduce(BigDecimal.ZERO, BigDecimal::add));
                summary.setTotalSalesCount(sales.size());
                summary.setTotalItemsSold(sales.stream().flatMap(s -> s.getLines().stream())
                                .mapToLong(line -> line.getQuantity().longValue()).sum());
                summary.setAverageSaleAmount(sales.isEmpty() ? BigDecimal.ZERO
                                : summary.getTotalNetSales().divide(BigDecimal.valueOf(sales.size()), 2,
                                                java.math.RoundingMode.HALF_UP));

                // Convert sales to details (sorted by date desc)
                List<ReportDtos.SalesDetail> salesDetails = sales.stream()
                                .sorted(Comparator.comparing(Sale::getCreatedAt).reversed())
                                .map(sale -> {
                                        ReportDtos.SalesDetail detail = new ReportDtos.SalesDetail();
                                        BigDecimal paidAmount = salesReportPaidAmount(sale);
                                        BigDecimal balance = salesReportBalance(sale);
                                        detail.setSaleId(sale.getId());
                                        detail.setSaleNumber(reportDocumentNumber(sale));
                                        detail.setBillNumber(sale.getBillNumber());
                                        detail.setCombinedBillNumber(sale.getCombinedBillNumber());
                                        detail.setSaleDate(
                                                        resolveSaleInvoiceDate(sale));
                                        detail.setCustomerId(
                                                        sale.getCustomer() != null ? sale.getCustomer().getId()
                                                                        : null);
                                        detail.setCustomerName(
                                                        sale.getCustomer() != null ? sale.getCustomer().getNameEn()
                                                                        : "Walk-in");
                                        detail.setCashierId(
                                                        sale.getCreatedBy() != null ? sale.getCreatedBy().getId()
                                                                        : null);
                                        detail.setCashierName(
                                                        sale.getCreatedBy() != null
                                                                        ? sale.getCreatedBy().getFullName()
                                                                        : "Unknown");
                                        detail.setGrossAmount(salesReportGrossAmount(sale));
                                        detail.setNetAmount(sale.getGrandTotal());
                                        detail.setPaidAmount(paidAmount);
                                        detail.setBalance(balance);
                                        detail.setTaxAmount(sale.getTaxAmount());
                                        detail.setDiscountAmount(sale.getDiscountAmount());
                                        detail.setPaymentMethod(
                                                        sale.getPayments() != null && !sale.getPayments().isEmpty()
                                                                        ? sale.getPayments().get(0).getMethod()
                                                                        : "N/A");
                                        detail.setStatus(sale.getStatus());
                                        detail.setCreditSale(isReceivableSale(sale));
                                        if (sale.getTable() != null) {
                                                detail.setTableId(sale.getTable().getId());
                                                detail.setTableNumber(sale.getTable().getTableNumber());
                                        }
                                        List<ReportDtos.SaleItemDetail> items = sale.getLines().stream().map(line -> {
                                                ReportDtos.SaleItemDetail item = new ReportDtos.SaleItemDetail();
                                                item.setProductId(line.getProduct().getId());
                                                item.setProductNameEn(line.getProduct().getNameEn());
                                                item.setProductNameKm(line.getProduct().getNameKm());
                                                item.setSku(line.getProduct().getSku());
                                                item.setQuantity(line.getQuantity());
                                                item.setUnitPrice(line.getUnitPrice());
                                                item.setTotalPrice(line.getLineTotal());
                                                // The cost frozen on the line when stock was deducted, so an old sale does not change when the
                                                // product's cost moves later. Lines that predate the snapshot have none: they keep the current cost.
                                                BigDecimal unitCost = line.getCostPriceAtSale() != null ? line.getCostPriceAtSale()
                                                                : (line.getProduct().getCost() == null ? BigDecimal.ZERO : line.getProduct().getCost());
                                                item.setUnitCost(unitCost);
                                                item.setTotalCost(unitCost.multiply(line.getQuantity()));
                                                item.setDiscount(line.getLineDiscount());
                                                item.setRefundedQuantity(line.getRefundedQuantity());
                                                return item;
                                        }).collect(Collectors.toList());
                                        detail.setItems(items);
                                        return detail;
                                }).collect(Collectors.toList());

                // Payment breakdown from filtered sales
                // What each method kept: cash handed over minus the change given back (see PaymentNetting).
                List<ReportDtos.PaymentBreakdown> paymentBreakdown = PaymentNetting.breakdown(sales);

                // Top products from filtered sales
                Map<Long, List<SaleLine>> byProduct = sales.stream()
                                .flatMap(s -> s.getLines() != null ? s.getLines().stream()
                                                : java.util.stream.Stream.empty())
                                .collect(Collectors.groupingBy(sl -> sl.getProduct().getId()));
                List<ReportDtos.TopProduct> topProducts = byProduct.entrySet().stream().map(entry -> {
                        var lineList = entry.getValue();
                        var product = lineList.get(0).getProduct();
                        BigDecimal qty = lineList.stream().map(SaleLine::getQuantity).reduce(BigDecimal.ZERO,
                                        BigDecimal::add);
                        BigDecimal total = lineList.stream().map(SaleLine::getLineTotal).reduce(BigDecimal.ZERO,
                                        BigDecimal::add);
                        ReportDtos.TopProduct tp = new ReportDtos.TopProduct();
                        tp.setProductId(product.getId());
                        tp.setNameEn(product.getNameEn());
                        tp.setNameKm(product.getNameKm());
                        tp.setQuantity(qty);
                        tp.setTotal(total);
                        return tp;
                }).sorted(Comparator.comparing(ReportDtos.TopProduct::getTotal).reversed()).limit(10)
                                .collect(Collectors.toList());

                // Filter options from the full unfiltered range (so dropdowns stay populated)
                List<ReportDtos.SalesSummaryFilterOption> customerOptions = rangeSales.stream()
                                .filter(s -> s.getCustomer() != null)
                                .map(Sale::getCustomer)
                                .collect(Collectors.toMap(
                                                c -> String.valueOf(c.getId()),
                                                c -> c,
                                                (a, b) -> a,
                                                LinkedHashMap::new))
                                .values().stream()
                                .map(c -> {
                                        ReportDtos.SalesSummaryFilterOption opt = new ReportDtos.SalesSummaryFilterOption();
                                        opt.setValue(String.valueOf(c.getId()));
                                        opt.setLabel(c.getNameEn() != null ? c.getNameEn() : c.getNameKm());
                                        return opt;
                                }).toList();

                List<ReportDtos.SalesSummaryFilterOption> storeOptions = rangeSales.stream()
                                .filter(s -> s.getShift() != null && s.getShift().getStore() != null)
                                .map(s -> s.getShift().getStore())
                                .collect(Collectors.toMap(
                                                store -> String.valueOf(store.getId()),
                                                store -> store,
                                                (a, b) -> a,
                                                LinkedHashMap::new))
                                .values().stream()
                                .map(store -> {
                                        ReportDtos.SalesSummaryFilterOption opt = new ReportDtos.SalesSummaryFilterOption();
                                        opt.setValue(String.valueOf(store.getId()));
                                        opt.setLabel(store.getName());
                                        return opt;
                                }).toList();

                List<ReportDtos.SalesSummaryFilterOption> cashierOptions = rangeSales.stream()
                                .filter(s -> s.getCreatedBy() != null)
                                .map(Sale::getCreatedBy)
                                .collect(Collectors.toMap(
                                                u -> String.valueOf(u.getId()),
                                                u -> u,
                                                (a, b) -> a,
                                                LinkedHashMap::new))
                                .values().stream()
                                .map(u -> {
                                        ReportDtos.SalesSummaryFilterOption opt = new ReportDtos.SalesSummaryFilterOption();
                                        opt.setValue(String.valueOf(u.getId()));
                                        opt.setLabel(u.getFullName());
                                        return opt;
                                }).toList();

                List<ReportDtos.SalesSummaryFilterOption> pmOptions = rangeSales.stream()
                                .flatMap(s -> s.getPayments() != null ? s.getPayments().stream()
                                                : java.util.stream.Stream.empty())
                                .map(Payment::getMethod)
                                .filter(m -> m != null && !m.isBlank())
                                .distinct().sorted()
                                .map(m -> {
                                        ReportDtos.SalesSummaryFilterOption opt = new ReportDtos.SalesSummaryFilterOption();
                                        opt.setValue(m);
                                        opt.setLabel(m.replace('_', ' '));
                                        return opt;
                                }).toList();

                ReportDtos.SalesReportResponse response = new ReportDtos.SalesReportResponse();
                response.setSummary(summary);
                response.setSales(paginate(salesDetails, page, size));
                response.setPaymentBreakdown(paymentBreakdown);
                response.setTopProducts(topProducts);
                response.setCustomers(customerOptions);
                response.setStores(storeOptions);
                response.setCashiers(cashierOptions);
                response.setPaymentOptions(pmOptions);

                return response;
        }

        private List<ReportDtos.ExpensePeriodSummary> expensePeriodSummary(
                        List<Expense> expenses,
                        java.util.function.Function<Expense, String> keyOf,
                        boolean biggestFirst) {
                Map<String, ReportDtos.ExpensePeriodSummary> byKey = new java.util.TreeMap<>();
                for (Expense expense : expenses) {
                        ReportDtos.ExpensePeriodSummary row = byKey.computeIfAbsent(keyOf.apply(expense), key -> {
                                ReportDtos.ExpensePeriodSummary created = new ReportDtos.ExpensePeriodSummary();
                                created.setKey(key);
                                created.setTotalAmount(BigDecimal.ZERO);
                                return created;
                        });
                        row.setTotalAmount(row.getTotalAmount().add(safe(expense.getAmount())));
                        row.setCount(row.getCount() + 1);
                }
                List<ReportDtos.ExpensePeriodSummary> rows = new ArrayList<>(byKey.values());
                if (biggestFirst) {
                        rows.sort(Comparator.comparing(ReportDtos.ExpensePeriodSummary::getTotalAmount).reversed());
                }
                return rows;
        }

        private BigDecimal salesReportPaidAmount(Sale sale) {
                if (sale.getPaidAmount() != null) {
                        return sale.getPaidAmount().max(BigDecimal.ZERO);
                }
                if (sale.getPayments() == null) {
                        return BigDecimal.ZERO;
                }
                return sale.getPayments().stream()
                                .map(Payment::getAmount)
                                .filter(java.util.Objects::nonNull)
                                .reduce(BigDecimal.ZERO, BigDecimal::add)
                                .max(BigDecimal.ZERO);
        }

        private BigDecimal salesReportBalance(Sale sale) {
                BigDecimal total = sale.getGrandTotal() != null ? sale.getGrandTotal() : BigDecimal.ZERO;
                return total.subtract(salesReportPaidAmount(sale)).max(BigDecimal.ZERO);
        }

        private boolean isReceivableSale(Sale sale) {
                return sale.getCreditIssuedAt() != null
                                || "CREDIT".equalsIgnoreCase(sale.getStatus())
                                || salesReportBalance(sale).compareTo(BigDecimal.ZERO) > 0;
        }

        private BigDecimal salesReportGrossAmount(Sale sale) {
                BigDecimal grandTotal = safe(sale.getGrandTotal());
                BigDecimal discount = safe(sale.getDiscountAmount());
                BigDecimal tax = safe(sale.getTaxAmount());
                BigDecimal calculatedGross = grandTotal.add(discount).subtract(tax);
                if (calculatedGross.compareTo(BigDecimal.ZERO) > 0) {
                        return calculatedGross;
                }
                return safe(sale.getSubtotal());
        }

        // EOD Owner Report Methods
        @Transactional
        /**
         * Runs the owner end-of-day snapshots for a day. A one-store shop gets the one snapshot it always got. With several stores: one snapshot
         * per store plus a company total (no store); the company total decides "already exists", a store whose snapshot is already complete is
         * left alone.
         */
        public ReportDtos.EodRunResponse runEodReport(LocalDate eodDate, String processedBy) {
                return runEodReport(eodDate, processedBy, null);
        }

        /**
         * {@code storeId}: run only that store's snapshot (the caller needs access to that store: AUDIT logs, ENFORCE 403). None = as above.
         * In a one-store shop the one snapshot is the company-wide one, whatever is sent.
         */
        @Transactional
        public ReportDtos.EodRunResponse runEodReport(LocalDate eodDate, String processedBy, Long storeId) {
                if (storeId != null && storeAccess != null && storeAccess.onlyStoreId() == null) {
                        return runEodFor(eodDate, storeScope.authorize(storeId, "end-of-day run"), processedBy);
                }
                if (storeAccess == null || storeAccess.onlyStoreId() != null) {
                        return runEodFor(eodDate, null, processedBy);
                }
                storeScope.requireAllStores("end-of-day run");
                Optional<EodSnapshot> company = eodSnapshotRepository.findByEodDateAndStoreIsNull(eodDate);
                if (company.isPresent() && "COMPLETED".equals(company.get().getStatus())) {
                        throw new ApiException("EOD report already exists for date: " + eodDate);
                }
                for (com.kaknnea.pos.domain.Store store : storeScope.allStores()) {
                        Optional<EodSnapshot> own = eodSnapshotRepository.findByEodDateAndStoreId(eodDate, store.getId());
                        if (own.isEmpty() || !"COMPLETED".equals(own.get().getStatus())) {
                                runEodFor(eodDate, store, processedBy);
                        }
                }
                return runEodFor(eodDate, null, processedBy);
        }

        private ReportDtos.EodRunResponse runEodFor(LocalDate eodDate, com.kaknnea.pos.domain.Store store, String processedBy) {
                Optional<EodSnapshot> existing = store == null
                                ? eodSnapshotRepository.findByEodDateAndStoreIsNull(eodDate)
                                : eodSnapshotRepository.findByEodDateAndStoreId(eodDate, store.getId());
                // Check if EOD already exists for this date
                if (existing.isPresent() && "COMPLETED".equals(existing.get().getStatus())) {
                        throw new ApiException("EOD report already exists for date: " + eodDate);
                }
                // H-09: refuse to lock EOD while any OPEN or PENDING_APPROVAL shift remains for this store (or company-wide).
                java.util.List<com.kaknnea.pos.domain.Shift> activeShifts = new java.util.ArrayList<>();
                activeShifts.addAll(shiftRepository.findByStatusOrderByClosedAtAscIdAsc("OPEN"));
                activeShifts.addAll(shiftRepository.findByStatusOrderByClosedAtAscIdAsc("PENDING_APPROVAL"));
                boolean hasBlockingShift = activeShifts.stream().anyMatch(sh -> {
                        if (store == null) return true;
                        Long shStoreId = sh.getStore() != null ? sh.getStore().getId()
                                : (sh.getRegister() != null && sh.getRegister().getStore() != null
                                        ? sh.getRegister().getStore().getId() : null);
                        return store.getId().equals(shStoreId);
                });
                if (hasBlockingShift) {
                        throw new ApiException("Cannot finalize EOD while open or pending-approval shifts exist. Close and approve all shifts first.");
                }

                EodSnapshot snapshot = existing.orElse(new EodSnapshot());
                snapshot.setEodDate(eodDate);
                snapshot.setStore(store);
                snapshot.setStatus("PROCESSING");
                snapshot.setProcessedBy(processedBy);
                snapshot = eodSnapshotRepository.save(snapshot);

                Long before = reportStoreScope == null ? null : reportStoreScope.current();
                if (reportStoreScope != null) {
                        reportStoreScope.set(store == null ? null : store.getId());
                }
                try {
                        // Calculate EOD data
                        calculateEodSummary(snapshot);
                        calculateInvoiceSnapshots(snapshot);
                        calculateCollectionSummary(snapshot);
                        calculateAgingSummary(snapshot);
                        calculateCustomerCredits(snapshot);

                        snapshot.setStatus("COMPLETED");
                        eodSnapshotRepository.save(snapshot);

                        return createEodRunResponse(snapshot.getId(), "COMPLETED", "EOD report generated successfully");

                } catch (Exception e) {
                        throw new ApiException("Failed to generate EOD report: " + e.getMessage());
                } finally {
                        if (reportStoreScope != null) {
                                reportStoreScope.set(before);
                        }
                }
        }

        public ReportDtos.EodReportResponse getEodReport(LocalDate date) {
                return getEodReport(date, null);
        }

        /**
         * The end-of-day report of a day. {@code storeId}: that store's snapshot (authorized: AUDIT logs, ENFORCE 403); none sent = the
         * caller's own store, or the company-wide one for an all-stores caller. A store with no snapshot of the day gets a live report of
         * its own store, never the company-wide snapshot.
         */
        public ReportDtos.EodReportResponse getEodReport(LocalDate date, Long storeId) {
                Long scope = storeScope.resolveReportStore(storeId, "end-of-day report");
                boolean several = storeAccess != null && storeAccess.onlyStoreId() == null;
                Long before = reportStoreScope == null ? null : reportStoreScope.current();
                if (reportStoreScope != null) {
                        reportStoreScope.set(scope);
                }
                try {
                        Optional<EodSnapshot> snapshot = scope == null
                                        ? eodSnapshotRepository.findCompletedCompanyByDate(date)
                                        : eodSnapshotRepository.findCompletedByDateAndStore(date, scope);
                        ReportDtos.EodReportResponse response = snapshot.isPresent()
                                        ? buildEodReportFromSnapshot(snapshot.get())
                                        : buildLiveEodReport(date);
                        if (scope != null) {
                                response.getSummary().setStoreId(scope);
                                response.getSummary().setStoreName(storeNameOf(scope));
                        } else if (several) {
                                response.getSummary().setCompanyWide(Boolean.TRUE);
                        }
                        return response;
                } finally {
                        if (reportStoreScope != null) {
                                reportStoreScope.set(before);
                        }
                }
        }

        /** Open credit sales still owed, of the store this request is limited to (all of them when it has none), optionally only those made before a moment. */
        private BigDecimal openReceivableOutstanding(java.time.Instant createdBefore) {
                if (reportStoreScope == null || reportStoreScope.current() == null) {
                        return createdBefore == null ? saleRepository.sumOpenReceivableOutstanding()
                                        : saleRepository.sumOpenReceivableOutstandingBefore(createdBefore);
                }
                return inRequestStore(saleRepository.findOpenReceivables(org.springframework.data.domain.PageRequest.of(0, 20_000))).stream()
                                .filter(sale -> createdBefore == null || (sale.getCreatedAt() != null && sale.getCreatedAt().isBefore(createdBefore)))
                                .map(sale -> sale.getGrandTotal().subtract(sale.getPaidAmount()))
                                .reduce(BigDecimal.ZERO, BigDecimal::add);
        }

        private ReportDtos.EodReportResponse buildEodReportFromSnapshot(EodSnapshot snapshot) {
                ReportDtos.EodReportResponse response = new ReportDtos.EodReportResponse();

                ReportDtos.EodSummary summary = new ReportDtos.EodSummary();
                summary.setEodDate(snapshot.getEodDate());
                summary.setStatus(snapshot.getStatus());
                summary.setSource("SNAPSHOT");
                summary.setSnapshotBacked(true);
                summary.setNetSalesToday(snapshot.getNetSalesToday());
                summary.setCashCollectedToday(snapshot.getCashCollectedToday());
                summary.setNewCreditToday(snapshot.getNewCreditToday());
                summary.setTotalArBalance(snapshot.getTotalArBalance());
                summary.setOverdueGt30Days(snapshot.getOverdueGt30Days());
                summary.setTotalSalesCount(snapshot.getTotalSalesCount());
                summary.setTotalPaymentsCount(snapshot.getTotalPaymentsCount());
                summary.setProcessedAt(snapshot.getProcessedAt());
                response.setSummary(summary);

                List<ReportDtos.EodInvoiceRow> invoiceRows = snapshot.getInvoiceSnapshots().stream()
                                .map(this::mapToEodInvoiceRow)
                                .sorted((a, b) -> Integer.compare(b.getDaysOutstanding(), a.getDaysOutstanding()))
                                .collect(Collectors.toList());
                response.setInvoices(invoiceRows);

                List<ReportDtos.EodCollectionSummary> collectionSummary = snapshot.getCollectionSummaries().stream()
                                .map(this::mapToEodCollectionSummary)
                                .collect(Collectors.toList());
                response.setCollectionSummary(collectionSummary);

                List<ReportDtos.EodAgingSummary> agingSummary = snapshot.getAgingSummaries().stream()
                                .map(this::mapToEodAgingSummary)
                                .collect(Collectors.toList());
                response.setAgingSummary(agingSummary);

                List<ReportDtos.EodCustomerCredit> customerCredits = snapshot.getCustomerCredits().stream()
                                .map(this::mapToEodCustomerCredit)
                                .collect(Collectors.toList());
                response.setCustomerCredits(customerCredits);

                return response;
        }

        private ReportDtos.EodReportResponse buildLiveEodReport(LocalDate date) {
                var start = com.kaknnea.pos.util.BusinessTime.startOfDay(date);
                var end = com.kaknnea.pos.util.BusinessTime.endExclusive(date);

                List<Sale> todaySales = filterSalesByRange(start, end);
                List<Sale> outstandingSales = inRequestStore(saleRepository.findOutstandingReportSales());

                ReportDtos.EodSummary summary = new ReportDtos.EodSummary();
                summary.setEodDate(date);
                summary.setStatus("LIVE");
                summary.setSource("LIVE");
                summary.setSnapshotBacked(false);
                summary.setNetSalesToday(todaySales.stream()
                                .map(Sale::getGrandTotal)
                                .reduce(BigDecimal.ZERO, BigDecimal::add));
                summary.setCashCollectedToday(todaySales.stream()
                                .flatMap(sale -> sale.getPayments().stream())
                                .filter(payment -> payment.getCreatedAt() != null)
                                .filter(payment -> com.kaknnea.pos.util.BusinessTime.dateOf(payment.getCreatedAt())
                                                .equals(date))
                                .filter(payment -> "CASH".equals(payment.getMethod()) ||
                                                "CARD".equals(payment.getMethod()) ||
                                                "QR".equals(payment.getMethod()))
                                .map(Payment::getAmount)
                                .reduce(BigDecimal.ZERO, BigDecimal::add));
                summary.setNewCreditToday(todaySales.stream()
                                .filter(sale -> "CREDIT".equals(sale.getStatus()))
                                .map(Sale::getGrandTotal)
                                .reduce(BigDecimal.ZERO, BigDecimal::add));
                summary.setTotalArBalance(openReceivableOutstanding(null));
                summary.setOverdueGt30Days(openReceivableOutstanding(
                                com.kaknnea.pos.util.BusinessTime.startOfDay(date.minusDays(30))));
                summary.setTotalSalesCount(todaySales.size());
                summary.setTotalPaymentsCount((int) todaySales.stream()
                                .flatMap(sale -> sale.getPayments().stream())
                                .filter(payment -> payment.getCreatedAt() != null)
                                .filter(payment -> com.kaknnea.pos.util.BusinessTime.dateOf(payment.getCreatedAt())
                                                .equals(date))
                                .count());

                List<ReportDtos.EodInvoiceRow> invoiceRows = outstandingSales.stream()
                                .map(sale -> mapSaleToLiveInvoiceRow(sale, date))
                                .sorted((a, b) -> Integer.compare(b.getDaysOutstanding(), a.getDaysOutstanding()))
                                .collect(Collectors.toList());

                Map<String, List<Payment>> paymentsByMethod = todaySales.stream()
                                .flatMap(sale -> sale.getPayments().stream())
                                .filter(payment -> payment.getCreatedAt() != null)
                                .filter(payment -> com.kaknnea.pos.util.BusinessTime.dateOf(payment.getCreatedAt())
                                                .equals(date))
                                .collect(Collectors.groupingBy(Payment::getMethod));
                List<ReportDtos.EodCollectionSummary> collectionSummary = paymentsByMethod.entrySet().stream()
                                .map(entry -> {
                                        ReportDtos.EodCollectionSummary dto = new ReportDtos.EodCollectionSummary();
                                        dto.setPaymentMethod(entry.getKey());
                                        dto.setTotalAmount(entry.getValue().stream()
                                                        .map(Payment::getAmount)
                                                        .reduce(BigDecimal.ZERO, BigDecimal::add));
                                        dto.setTransactionCount(entry.getValue().size());
                                        return dto;
                                })
                                .collect(Collectors.toList());

                Map<String, List<ReportDtos.EodInvoiceRow>> invoicesByAging = invoiceRows.stream()
                                .filter(row -> row.getBalance().compareTo(BigDecimal.ZERO) > 0)
                                .collect(Collectors.groupingBy(ReportDtos.EodInvoiceRow::getAgingBucket));
                List<ReportDtos.EodAgingSummary> agingSummary = invoicesByAging.entrySet().stream()
                                .map(entry -> {
                                        ReportDtos.EodAgingSummary dto = new ReportDtos.EodAgingSummary();
                                        dto.setAgingBucket(entry.getKey());
                                        dto.setTotalBalance(entry.getValue().stream()
                                                        .map(ReportDtos.EodInvoiceRow::getBalance)
                                                        .reduce(BigDecimal.ZERO, BigDecimal::add));
                                        dto.setInvoiceCount(entry.getValue().size());
                                        return dto;
                                })
                                .collect(Collectors.toList());

                List<ReportDtos.EodCustomerCredit> customerCredits = outstandingSales.stream()
                                .filter(sale -> sale.getCustomer() != null)
                                .collect(Collectors.groupingBy(sale -> sale.getCustomer().getId()))
                                .values().stream()
                                .map(customerSales -> {
                                        Customer customer = customerSales.get(0).getCustomer();
                                        BigDecimal currentBalance = customerSales.stream()
                                                        .map(this::calculateBalance)
                                                        .reduce(BigDecimal.ZERO, BigDecimal::add);

                                        ReportDtos.EodCustomerCredit dto = new ReportDtos.EodCustomerCredit();
                                        dto.setCustomerId(customer.getId());
                                        dto.setCustomerName(customer.getNameEn());
                                        dto.setCreditLimit(customer.getCreditLimit());
                                        dto.setCurrentBalance(currentBalance);
                                        dto.setStatus(calculateCreditStatus(customer.getCreditLimit(),
                                                        currentBalance));
                                        return dto;
                                })
                                .collect(Collectors.toList());

                ReportDtos.EodReportResponse response = new ReportDtos.EodReportResponse();
                response.setSummary(summary);
                response.setInvoices(invoiceRows);
                response.setCollectionSummary(collectionSummary);
                response.setAgingSummary(agingSummary);
                response.setCustomerCredits(customerCredits);
                return response;
        }

        private void calculateEodSummary(EodSnapshot snapshot) {
                LocalDate eodDate = snapshot.getEodDate();
                var start = com.kaknnea.pos.util.BusinessTime.startOfDay(eodDate);
                var end = com.kaknnea.pos.util.BusinessTime.endExclusive(eodDate);

                List<Sale> todaySales = filterSalesByRange(start, end);

                BigDecimal netSalesToday = todaySales.stream()
                                .map(Sale::getGrandTotal)
                                .reduce(BigDecimal.ZERO, BigDecimal::add);

                BigDecimal cashCollectedToday = BigDecimal.ZERO;
                for (Sale sale : todaySales) {
                        List<Payment> salePayments = sale.getPayments();
                        if (salePayments == null || salePayments.isEmpty()) {
                                continue;
                        }
                        List<BigDecimal> kept = PaymentNetting.keptAmounts(salePayments, sale.getPaidAmount());
                        for (int i = 0; i < salePayments.size(); i++) {
                                Payment payment = salePayments.get(i);
                                if (payment.getCreatedAt() == null
                                                || !com.kaknnea.pos.util.BusinessTime.dateOf(payment.getCreatedAt()).equals(eodDate)
                                                || payment.getStatus() == Payment.PaymentStatus.VOID
                                                || payment.getStatus() == Payment.PaymentStatus.FAILED
                                                || payment.getStatus() == Payment.PaymentStatus.REFUNDED) {
                                        continue;
                                }
                                if (kept.get(i).signum() > 0) {
                                        cashCollectedToday = cashCollectedToday.add(kept.get(i));
                                }
                        }
                }

                BigDecimal newCreditToday = todaySales.stream()
                                .filter(sale -> "CREDIT".equals(sale.getStatus()))
                                .map(Sale::getGrandTotal)
                                .reduce(BigDecimal.ZERO, BigDecimal::add);

                BigDecimal totalArBalance = openReceivableOutstanding(null);
                BigDecimal overdueGt30Days = openReceivableOutstanding(
                                com.kaknnea.pos.util.BusinessTime.startOfDay(eodDate.minusDays(30)));

                snapshot.setNetSalesToday(netSalesToday);
                snapshot.setCashCollectedToday(cashCollectedToday);
                snapshot.setNewCreditToday(newCreditToday);
                snapshot.setTotalArBalance(totalArBalance);
                snapshot.setOverdueGt30Days(overdueGt30Days);
                snapshot.setTotalSalesCount(todaySales.size());
                snapshot.setTotalPaymentsCount((int) todaySales.stream()
                                .mapToLong(sale -> sale.getPayments().size()).sum());
        }

        private void calculateInvoiceSnapshots(EodSnapshot snapshot) {
                List<Sale> allSales = inRequestStore(saleRepository.findOutstandingReportSales());
                List<EodInvoiceSnapshot> invoiceSnapshots = new ArrayList<>();

                for (Sale sale : allSales) {
                        EodInvoiceSnapshot invoiceSnapshot = new EodInvoiceSnapshot();
                        invoiceSnapshot.setEodSnapshot(snapshot);
                        invoiceSnapshot.setSale(sale);
                        invoiceSnapshot.setInvoiceNo(reportDocumentNumber(sale));
                        invoiceSnapshot.setInvoiceDate(com.kaknnea.pos.util.BusinessTime.dateOf(sale.getCreatedAt()));
                        invoiceSnapshot.setCustomer(sale.getCustomer());
                        invoiceSnapshot.setCustomerName(
                                        sale.getCustomer() != null ? sale.getCustomer().getNameEn() : "Walk-in");
                        invoiceSnapshot.setTotalSale(sale.getGrandTotal());

                        List<Payment> salePayments = sale.getPayments() == null ? List.of() : sale.getPayments();
                        BigDecimal paidAmount = PaymentNetting.keptAmounts(salePayments, sale.getPaidAmount()).stream()
                                        .reduce(BigDecimal.ZERO, BigDecimal::add);
                        invoiceSnapshot.setPaidAmount(paidAmount);

                        BigDecimal balance = sale.getGrandTotal().subtract(paidAmount);
                        invoiceSnapshot.setBalance(balance);

                        int daysOutstanding = balance.compareTo(BigDecimal.ZERO) > 0
                                        ? (int) java.time.temporal.ChronoUnit.DAYS.between(
                                                        com.kaknnea.pos.util.BusinessTime.dateOf(sale.getCreatedAt()),
                                                        snapshot.getEodDate())
                                        : 0;
                        invoiceSnapshot.setDaysOutstanding(daysOutstanding);

                        String agingBucket = calculateAgingBucket(daysOutstanding);
                        invoiceSnapshot.setAgingBucket(agingBucket);

                        String paymentStatus = calculatePaymentStatus(sale, balance);
                        invoiceSnapshot.setPaymentStatus(paymentStatus);

                        invoiceSnapshots.add(invoiceSnapshot);
                }

                snapshot.setInvoiceSnapshots(invoiceSnapshots);
        }

        private void calculateCollectionSummary(EodSnapshot snapshot) {
                LocalDate eodDate = snapshot.getEodDate();
                var start = com.kaknnea.pos.util.BusinessTime.startOfDay(eodDate);
                var end = com.kaknnea.pos.util.BusinessTime.endExclusive(eodDate);

                Map<String, BigDecimal> totalsByMethod = new java.util.LinkedHashMap<>();
                Map<String, Integer> countsByMethod = new java.util.LinkedHashMap<>();
                for (Sale sale : filterSalesByRange(start, end)) {
                        List<Payment> salePayments = sale.getPayments();
                        if (salePayments == null || salePayments.isEmpty()) {
                                continue;
                        }
                        List<BigDecimal> kept = PaymentNetting.keptAmounts(salePayments, sale.getPaidAmount());
                        for (int i = 0; i < salePayments.size(); i++) {
                                Payment payment = salePayments.get(i);
                                if (payment.getCreatedAt() == null
                                                || !com.kaknnea.pos.util.BusinessTime.dateOf(payment.getCreatedAt()).equals(eodDate)
                                                || payment.getStatus() == Payment.PaymentStatus.VOID
                                                || payment.getStatus() == Payment.PaymentStatus.FAILED) {
                                        continue;
                                }
                                String method = payment.getMethod() == null || payment.getMethod().isBlank()
                                                ? "OTHER" : payment.getMethod().trim().toUpperCase(java.util.Locale.ROOT);
                                totalsByMethod.merge(method, kept.get(i), BigDecimal::add);
                                countsByMethod.merge(method, 1, Integer::sum);
                        }
                }

                List<EodCollectionSummary> collectionSummaries = totalsByMethod.entrySet().stream()
                                .map(entry -> {
                                        EodCollectionSummary summary = new EodCollectionSummary();
                                        summary.setEodSnapshot(snapshot);
                                        summary.setPaymentMethod(entry.getKey());
                                        summary.setTotalAmount(entry.getValue());
                                        summary.setTransactionCount(countsByMethod.getOrDefault(entry.getKey(), 0));
                                        return summary;
                                })
                                .collect(Collectors.toList());

                snapshot.setCollectionSummaries(collectionSummaries);
        }

        private void calculateAgingSummary(EodSnapshot snapshot) {
                Map<String, List<EodInvoiceSnapshot>> invoicesByAging = snapshot.getInvoiceSnapshots().stream()
                                .filter(invoice -> invoice.getBalance().compareTo(BigDecimal.ZERO) > 0)
                                .collect(Collectors.groupingBy(EodInvoiceSnapshot::getAgingBucket));

                List<EodAgingSummary> agingSummaries = invoicesByAging.entrySet().stream()
                                .map(entry -> {
                                        EodAgingSummary summary = new EodAgingSummary();
                                        summary.setEodSnapshot(snapshot);
                                        summary.setAgingBucket(entry.getKey());
                                        BigDecimal totalBalance = entry.getValue().stream()
                                                        .map(EodInvoiceSnapshot::getBalance)
                                                        .reduce(BigDecimal.ZERO, BigDecimal::add);
                                        summary.setTotalBalance(totalBalance);
                                        summary.setInvoiceCount(entry.getValue().size());
                                        return summary;
                                })
                                .collect(Collectors.toList());

                snapshot.setAgingSummaries(agingSummaries);
        }

        private void calculateCustomerCredits(EodSnapshot snapshot) {
                // Get all customers with credit
                List<EodCustomerCredit> customerCredits = snapshot.getInvoiceSnapshots().stream()
                                .filter(invoice -> invoice.getCustomer() != null)
                                .collect(Collectors.groupingBy(invoice -> invoice.getCustomer().getId()))
                                .entrySet().stream()
                                .map(entry -> {
                                        Customer customer = entry.getValue().get(0).getCustomer();
                                        BigDecimal currentBalance = entry.getValue().stream()
                                                        .map(EodInvoiceSnapshot::getBalance)
                                                        .reduce(BigDecimal.ZERO, BigDecimal::add);

                                        EodCustomerCredit credit = new EodCustomerCredit();
                                        credit.setEodSnapshot(snapshot);
                                        credit.setCustomer(customer);
                                        credit.setCustomerName(customer.getNameEn());
                                        credit.setCreditLimit(customer.getCreditLimit());
                                        credit.setCurrentBalance(currentBalance);
                                        credit.setStatus(calculateCreditStatus(customer.getCreditLimit(),
                                                        currentBalance));
                                        return credit;
                                })
                                .collect(Collectors.toList());

                snapshot.setCustomerCredits(customerCredits);
        }

        private BigDecimal calculateBalance(Sale sale) {
                BigDecimal total = sale.getGrandTotal();
                BigDecimal paid = sale.getPayments().stream()
                                .map(Payment::getAmount)
                                .reduce(BigDecimal.ZERO, BigDecimal::add);
                return total.subtract(paid);
        }

        private ReportDtos.EodInvoiceRow mapSaleToLiveInvoiceRow(Sale sale, LocalDate eodDate) {
                BigDecimal paidAmount = sale.getPayments().stream()
                                .map(Payment::getAmount)
                                .reduce(BigDecimal.ZERO, BigDecimal::add);
                BigDecimal balance = sale.getGrandTotal().subtract(paidAmount);
                int daysOutstanding = balance.compareTo(BigDecimal.ZERO) > 0
                                ? (int) java.time.temporal.ChronoUnit.DAYS.between(
                                                com.kaknnea.pos.util.BusinessTime.dateOf(sale.getCreatedAt()),
                                                eodDate)
                                : 0;

                ReportDtos.EodInvoiceRow row = new ReportDtos.EodInvoiceRow();
                row.setSaleId(sale.getId());
                row.setInvoiceNo(reportDocumentNumber(sale));
                row.setInvoiceDate(com.kaknnea.pos.util.BusinessTime.dateOf(sale.getCreatedAt()));
                row.setCustomerName(sale.getCustomer() != null ? sale.getCustomer().getNameEn() : "Walk-in");
                row.setTotalSale(sale.getGrandTotal());
                row.setPaidAmount(paidAmount);
                row.setBalance(balance);
                row.setDaysOutstanding(daysOutstanding);
                row.setAgingBucket(calculateAgingBucket(daysOutstanding));
                row.setPaymentStatus(calculatePaymentStatus(sale, balance));
                return row;
        }

        private String calculateAgingBucket(int daysOutstanding) {
                if (daysOutstanding == 0)
                        return "0-7";
                if (daysOutstanding <= 7)
                        return "0-7";
                if (daysOutstanding <= 15)
                        return "8-15";
                if (daysOutstanding <= 30)
                        return "16-30";
                return ">30";
        }

        private String calculatePaymentStatus(Sale sale, BigDecimal balance) {
                if (balance.compareTo(BigDecimal.ZERO) == 0)
                        return "PAID";
                if (balance.compareTo(sale.getGrandTotal()) < 0)
                        return "PARTIAL";
                return "CREDIT";
        }

        private String calculateCreditStatus(BigDecimal creditLimit, BigDecimal currentBalance) {
                if (currentBalance.compareTo(creditLimit) > 0)
                        return "OVER_LIMIT";
                if (currentBalance.compareTo(creditLimit.multiply(BigDecimal.valueOf(0.8))) > 0)
                        return "WARNING";
                return "OK";
        }

        private ReportDtos.EodInvoiceRow mapToEodInvoiceRow(EodInvoiceSnapshot snapshot) {
                ReportDtos.EodInvoiceRow row = new ReportDtos.EodInvoiceRow();
                row.setSaleId(snapshot.getSale().getId());
                row.setInvoiceNo(snapshot.getInvoiceNo());
                row.setInvoiceDate(snapshot.getInvoiceDate());
                row.setCustomerName(snapshot.getCustomerName());
                row.setTotalSale(snapshot.getTotalSale());
                row.setPaidAmount(snapshot.getPaidAmount());
                row.setBalance(snapshot.getBalance());
                row.setDaysOutstanding(snapshot.getDaysOutstanding());
                row.setAgingBucket(snapshot.getAgingBucket());
                row.setPaymentStatus(snapshot.getPaymentStatus());
                return row;
        }

        private ReportDtos.EodCollectionSummary mapToEodCollectionSummary(EodCollectionSummary summary) {
                ReportDtos.EodCollectionSummary dto = new ReportDtos.EodCollectionSummary();
                dto.setPaymentMethod(summary.getPaymentMethod());
                dto.setTotalAmount(summary.getTotalAmount());
                dto.setTransactionCount(summary.getTransactionCount());
                return dto;
        }

        private ReportDtos.EodAgingSummary mapToEodAgingSummary(EodAgingSummary summary) {
                ReportDtos.EodAgingSummary dto = new ReportDtos.EodAgingSummary();
                dto.setAgingBucket(summary.getAgingBucket());
                dto.setTotalBalance(summary.getTotalBalance());
                dto.setInvoiceCount(summary.getInvoiceCount());
                return dto;
        }

        private ReportDtos.EodCustomerCredit mapToEodCustomerCredit(EodCustomerCredit credit) {
                ReportDtos.EodCustomerCredit dto = new ReportDtos.EodCustomerCredit();
                dto.setCustomerId(credit.getCustomer().getId());
                dto.setCustomerName(credit.getCustomerName());
                dto.setCreditLimit(credit.getCreditLimit());
                dto.setCurrentBalance(credit.getCurrentBalance());
                dto.setStatus(credit.getStatus());
                return dto;
        }

        private ReportDtos.EodRunResponse createEodRunResponse(Long snapshotId, String status, String message) {
                ReportDtos.EodRunResponse response = new ReportDtos.EodRunResponse();
                response.setSnapshotId(snapshotId);
                response.setStatus(status);
                response.setMessage(message);
                return response;
        }
}
