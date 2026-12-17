package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.DailyPurchase;
import com.kaknnea.pos.domain.GoodsReceipt;
import com.kaknnea.pos.domain.PurchaseOrder;
import com.kaknnea.pos.domain.Supplier;
import com.kaknnea.pos.domain.SupplierInvoice;
import com.kaknnea.pos.dto.ReportDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.DailyPurchaseRepository;
import com.kaknnea.pos.repository.GoodsReceiptRepository;
import com.kaknnea.pos.repository.PurchaseOrderRepository;
import com.kaknnea.pos.repository.PurchaseReturnRepository;
import com.kaknnea.pos.repository.SupplierInvoiceRepository;
import com.kaknnea.pos.util.BusinessTime;
import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * PURCHASE cost (not COGS) over a period: broken down by SUPPLIER (ordered ->
 * received -> billed -> paid -> outstanding), by DAY, and in total, with the
 * day-to-day purchases (no supplier) added in.
 *
 * <p>Only one supplier figure counts as cost — see {@link CostBasis} and
 * {@link PurchaseCostMath} — so the same goods are not counted as an order, a
 * receipt and a bill.
 */
@Service
@RequiredArgsConstructor
public class PurchaseCostReportService {

    private static final Set<String> SKIPPED_BILL_STATUSES = Set.of("DRAFT", "VOID", "CANCELLED");
    private static final Set<String> SKIPPED_RECEIPT_STATUSES = Set.of("VOID", "CANCELLED");

    private final PurchaseOrderRepository purchaseOrderRepository;
    private final GoodsReceiptRepository goodsReceiptRepository;
    private final SupplierInvoiceRepository supplierInvoiceRepository;
    private final DailyPurchaseRepository dailyPurchaseRepository;
    private final PurchaseReturnRepository purchaseReturnRepository;

    @Transactional(readOnly = true)
    public ReportDtos.PurchaseCostReportResponse purchaseCost(LocalDate from, LocalDate to, CostBasis basis) {
        if (from == null || to == null) {
            throw new ApiException("From and to dates are required");
        }
        if (to.isBefore(from)) {
            throw new ApiException("Date To cannot be earlier than Date From");
        }
        Instant start = BusinessTime.startOfDay(from);
        Instant end = BusinessTime.endExclusive(to);

        // A cancelled order is not a commitment, so it is left out of "ordered".
        List<PurchaseOrder> allOrders = purchaseOrderRepository.findReportOrders(start, end).stream()
                .filter(o -> !"CANCELLED".equalsIgnoreCase(o.getStatus()))
                .toList();
        List<GoodsReceipt> allReceipts = goodsReceiptRepository.findReportReceipts(start, end).stream()
                .filter(r -> r.getStatus() == null || !SKIPPED_RECEIPT_STATUSES.contains(r.getStatus().toUpperCase()))
                .toList();
        List<SupplierInvoice> allBills = supplierInvoiceRepository.findReportInvoices(from, to).stream()
                .filter(i -> i.getStatus() == null || !SKIPPED_BILL_STATUSES.contains(i.getStatus().toUpperCase()))
                .toList();
        List<DailyPurchase> allDaily = dailyPurchaseRepository
                .findByActiveTrueAndPurchaseDateBetweenOrderByPurchaseDateDescIdDesc(from, to);
        // Store scope: a store's report holds the documents of that store; what no store was tagged with is company-wide and shown apart.
        final Long scope = reportStoreScope == null ? null : reportStoreScope.current();
        java.util.function.Predicate<com.kaknnea.pos.domain.Store> mine = st -> scope == null || (st != null && scope.equals(st.getId()));
        List<PurchaseOrder> orders = allOrders.stream().filter(o -> mine.test(o.getStore())).toList();
        List<GoodsReceipt> receipts = allReceipts.stream().filter(r -> mine.test(r.getStore())).toList();
        List<SupplierInvoice> bills = allBills.stream().filter(i -> mine.test(i.getStore())).toList();
        List<DailyPurchase> daily = allDaily.stream().filter(d -> mine.test(d.getStore())).toList();

        // ── by supplier ──
        Map<Long, ReportDtos.PurchaseCostSupplierRow> bySupplier = new LinkedHashMap<>();
        for (PurchaseOrder o : orders) {
            ReportDtos.PurchaseCostSupplierRow row = supplierRow(bySupplier, o.getSupplier());
            row.setPurchaseOrders(row.getPurchaseOrders() + 1);
            row.setOrderedValue(row.getOrderedValue().add(nz(o.getTotalAmount())));
        }
        for (GoodsReceipt r : receipts) {
            ReportDtos.PurchaseCostSupplierRow row = supplierRow(bySupplier, r.getSupplier());
            row.setGoodsReceipts(row.getGoodsReceipts() + 1);
            row.setReceivedValue(row.getReceivedValue().add(nz(r.getTotalAmount())));
        }
        for (SupplierInvoice i : bills) {
            ReportDtos.PurchaseCostSupplierRow row = supplierRow(bySupplier, i.getSupplier());
            row.setSupplierBills(row.getSupplierBills() + 1);
            row.setBilledValue(row.getBilledValue().add(nz(i.getTotalAmount())));
            row.setPaidValue(row.getPaidValue().add(nz(i.getPaidAmount())));
            row.setOutstandingValue(row.getOutstandingValue().add(nz(i.getOutstandingAmount())));
        }
        for (ReportDtos.PurchaseCostSupplierRow row : bySupplier.values()) {
            row.setCostValue(PurchaseCostMath.supplierCost(basis, row.getBilledValue(), row.getReceivedValue()));
        }
        // Biggest cost first, so the suppliers that matter are at the top.
        List<ReportDtos.PurchaseCostSupplierRow> suppliers = bySupplier.values().stream()
                .sorted(Comparator.comparing(ReportDtos.PurchaseCostSupplierRow::getCostValue).reversed()
                        .thenComparing(ReportDtos.PurchaseCostSupplierRow::getSupplierName,
                                Comparator.nullsLast(String::compareToIgnoreCase)))
                .toList();

        // ── by day ──
        Map<LocalDate, ReportDtos.PurchaseCostDayRow> byDay = new TreeMap<>();
        // Only the chosen basis feeds the day's supplier cost (never both).
        if (basis == CostBasis.BILLED) {
            for (SupplierInvoice i : bills) {
                ReportDtos.PurchaseCostDayRow row = dayRow(byDay, i.getInvoiceDate());
                row.setSupplierCost(row.getSupplierCost().add(nz(i.getTotalAmount())));
            }
        } else {
            for (GoodsReceipt r : receipts) {
                ReportDtos.PurchaseCostDayRow row = dayRow(byDay, receiptDate(r));
                row.setSupplierCost(row.getSupplierCost().add(nz(r.getTotalAmount())));
            }
        }
        for (DailyPurchase d : daily) {
            ReportDtos.PurchaseCostDayRow row = dayRow(byDay, d.getPurchaseDate());
            row.setDailyPurchaseCount(row.getDailyPurchaseCount() + 1);
            row.setDailyPurchases(row.getDailyPurchases().add(nz(d.getTotalPrice())));
        }
        for (ReportDtos.PurchaseCostDayRow row : byDay.values()) {
            row.setTotalCost(PurchaseCostMath.directCost(row.getSupplierCost(), row.getDailyPurchases()));
        }

        // ── item lines (chosen basis only, so nothing is costed twice) ──
        List<ReportDtos.PurchaseCostLineRow> lines = new java.util.ArrayList<>();
        if (basis == CostBasis.BILLED) {
            for (SupplierInvoice i : bills) {
                String grn = i.getGoodsReceipt() == null ? null : receiptNumber(i.getGoodsReceipt());
                for (var l : i.getLines()) {
                    ReportDtos.PurchaseCostLineRow row = lineRow(i.getInvoiceDate(), "BILL", i.getInvoiceNumber(),
                            i.getSupplier(), l.getProduct(), l.getQuantity(), l.getUnitCost(), l.getLineTotal());
                    row.setGoodsReceiptNumber(grn);
                    lines.add(row);
                }
            }
        } else {
            for (GoodsReceipt r : receipts) {
                for (var l : r.getLines()) {
                    lines.add(lineRow(receiptDate(r), "GRN", receiptNumber(r), r.getSupplier(), l.getProduct(),
                            l.getReceivedQuantity(), l.getUnitCost(), l.getLineTotal()));
                }
            }
        }
        for (DailyPurchase d : daily) {
            ReportDtos.PurchaseCostLineRow row = new ReportDtos.PurchaseCostLineRow();
            row.setDate(d.getPurchaseDate());
            row.setDocumentType("DAILY");
            row.setProductName(d.getItemName());
            row.setQuantity(d.getQuantity());
            row.setUnitCost(d.getUnitPrice());
            row.setTotalCost(nz(d.getTotalPrice()));
            lines.add(row);
        }
        lines.sort(Comparator.comparing(ReportDtos.PurchaseCostLineRow::getDate).reversed());

        // ── totals ──
        ReportDtos.PurchaseCostTotals totals = new ReportDtos.PurchaseCostTotals();
        totals.setSuppliers(suppliers.size());
        totals.setOrderedValue(PurchaseCostMath.sum(orders.stream().map(PurchaseOrder::getTotalAmount).toList()));
        totals.setReceivedValue(PurchaseCostMath.sum(receipts.stream().map(GoodsReceipt::getTotalAmount).toList()));
        totals.setBilledValue(PurchaseCostMath.sum(bills.stream().map(SupplierInvoice::getTotalAmount).toList()));
        totals.setPaidValue(PurchaseCostMath.sum(bills.stream().map(SupplierInvoice::getPaidAmount).toList()));
        totals.setOutstandingValue(
                PurchaseCostMath.sum(bills.stream().map(SupplierInvoice::getOutstandingAmount).toList()));
        totals.setSupplierCost(PurchaseCostMath.supplierCost(basis, totals.getBilledValue(), totals.getReceivedValue()));
        totals.setDailyPurchaseCount(daily.size());
        totals.setDailyPurchases(PurchaseCostMath.sum(daily.stream().map(DailyPurchase::getTotalPrice).toList()));
        totals.setTotalPurchaseCost(PurchaseCostMath.directCost(totals.getSupplierCost(), totals.getDailyPurchases()));
        // A purchase return sends goods back: it lowers what purchasing cost, and lowers the
        // supplier payable (see PurchasingWorkflowService#createPurchaseReturn). It never touches
        // revenue, and COGS only moves when stock is sold or refunded to a customer.
        totals.setPurchaseReturns(PurchaseCostMath.sum(purchaseReturnRepository.findAllByReturnDateBetween(from, to)
                .stream()
                .filter(r -> mine.test(r.getStore()))
                .filter(r -> r.getStatus() == null || "POSTED".equalsIgnoreCase(r.getStatus()))
                .map(com.kaknnea.pos.domain.PurchaseReturn::getTotalAmount)
                .toList()));
        totals.setNetPurchaseCost(totals.getTotalPurchaseCost().subtract(totals.getPurchaseReturns()));

        ReportDtos.PurchaseCostReportResponse response = new ReportDtos.PurchaseCostReportResponse();
        response.setFromDate(from);
        response.setToDate(to);
        response.setCostBasis(basis.name());
        response.setSuppliers(suppliers);
        response.setDaily(List.copyOf(byDay.values()));
        response.setLines(lines);
        response.setTotals(totals);
        if (scope != null) {
            response.setStoreId(scope);
            response.setStoreName(storeRepository == null ? null : storeRepository.findById(scope).map(com.kaknnea.pos.domain.Store::getName).orElse(null));
            ReportDtos.PurchaseCostTotals companyWide = new ReportDtos.PurchaseCostTotals();
            companyWide.setOrderedValue(PurchaseCostMath.sum(allOrders.stream().filter(o -> o.getStore() == null).map(PurchaseOrder::getTotalAmount).toList()));
            companyWide.setReceivedValue(PurchaseCostMath.sum(allReceipts.stream().filter(r -> r.getStore() == null).map(GoodsReceipt::getTotalAmount).toList()));
            companyWide.setBilledValue(PurchaseCostMath.sum(allBills.stream().filter(i -> i.getStore() == null).map(SupplierInvoice::getTotalAmount).toList()));
            companyWide.setDailyPurchases(PurchaseCostMath.sum(allDaily.stream().filter(d -> d.getStore() == null).map(DailyPurchase::getTotalPrice).toList()));
            companyWide.setSupplierCost(PurchaseCostMath.supplierCost(basis, companyWide.getBilledValue(), companyWide.getReceivedValue()));
            companyWide.setTotalPurchaseCost(PurchaseCostMath.directCost(companyWide.getSupplierCost(), companyWide.getDailyPurchases()));
            response.setCompanyWide(companyWide);
        }
        return response;
    }

    /** The store this request's report is limited to (null outside a store-scoped report request). */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private ReportStoreScope reportStoreScope;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.repository.StoreRepository storeRepository;

    // ── helpers ──────────────────────────────────────────────────────────

    private static ReportDtos.PurchaseCostSupplierRow supplierRow(
            Map<Long, ReportDtos.PurchaseCostSupplierRow> rows, Supplier supplier) {
        Long id = supplier == null ? null : supplier.getId();
        return rows.computeIfAbsent(id, key -> {
            ReportDtos.PurchaseCostSupplierRow row = new ReportDtos.PurchaseCostSupplierRow();
            row.setSupplierId(id);
            row.setSupplierName(supplier == null ? null : supplier.getName());
            row.setOrderedValue(BigDecimal.ZERO);
            row.setReceivedValue(BigDecimal.ZERO);
            row.setBilledValue(BigDecimal.ZERO);
            row.setPaidValue(BigDecimal.ZERO);
            row.setOutstandingValue(BigDecimal.ZERO);
            row.setCostValue(BigDecimal.ZERO);
            return row;
        });
    }

    private static ReportDtos.PurchaseCostDayRow dayRow(
            Map<LocalDate, ReportDtos.PurchaseCostDayRow> rows, LocalDate date) {
        return rows.computeIfAbsent(date, key -> {
            ReportDtos.PurchaseCostDayRow row = new ReportDtos.PurchaseCostDayRow();
            row.setDate(date);
            row.setSupplierCost(BigDecimal.ZERO);
            row.setDailyPurchases(BigDecimal.ZERO);
            row.setTotalCost(BigDecimal.ZERO);
            return row;
        });
    }

    /** The day a goods receipt counts for: when it was received, else when it was created. */
    private static LocalDate receiptDate(GoodsReceipt receipt) {
        if (receipt.getReceivedAt() != null) {
            return BusinessTime.dateOf(receipt.getReceivedAt());
        }
        if (receipt.getCreatedAt() != null) {
            return BusinessTime.dateOf(receipt.getCreatedAt());
        }
        return BusinessTime.today();
    }

    private static String receiptNumber(GoodsReceipt receipt) {
        return receipt.getReferenceNumber() != null ? receipt.getReferenceNumber() : "GRN-" + receipt.getId();
    }

    private static ReportDtos.PurchaseCostLineRow lineRow(LocalDate date, String type, String number,
            Supplier supplier, com.kaknnea.pos.domain.Product product, BigDecimal qty, BigDecimal unitCost,
            BigDecimal total) {
        ReportDtos.PurchaseCostLineRow row = new ReportDtos.PurchaseCostLineRow();
        row.setDate(date);
        row.setDocumentType(type);
        row.setDocumentNumber(number);
        row.setSupplierId(supplier == null ? null : supplier.getId());
        row.setSupplierName(supplier == null ? null : supplier.getName());
        row.setProductId(product == null ? null : product.getId());
        row.setProductName(product == null ? null : product.getNameEn());
        row.setSku(product == null ? null : product.getSku());
        row.setQuantity(qty);
        row.setUnitCost(unitCost);
        row.setTotalCost(nz(total));
        return row;
    }

    private static BigDecimal nz(BigDecimal v) {
        return v == null ? BigDecimal.ZERO : v;
    }
}
