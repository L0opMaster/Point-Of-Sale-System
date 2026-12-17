package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.util.BusinessTime;
import com.kaknnea.pos.domain.SupplierPayment;
import com.kaknnea.pos.domain.PurchaseReturn;
import com.kaknnea.pos.domain.SupplierInvoice;
import com.kaknnea.pos.dto.FinanceDtos;
import com.kaknnea.pos.repository.CustomerCreditAllocationRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.PurchaseReturnRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.SupplierInvoiceRepository;
import com.kaknnea.pos.repository.SupplierPaymentRepository;
import com.kaknnea.pos.util.DocumentNumberUtil;
import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.List;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
public class FinanceService {
    private static final int SUMMARY_DETAIL_LIMIT = 200;
    private static final int DEFAULT_LEDGER_LIMIT = 500;

    private final SupplierInvoiceRepository supplierInvoiceRepository;
    private final SupplierPaymentRepository supplierPaymentRepository;
    private final PurchaseReturnRepository purchaseReturnRepository;
    private final SaleRepository saleRepository;
    private final CustomerRepository customerRepository;
    private final CustomerCreditAllocationRepository allocationRepository;
    private final StoreRepository storeRepository;
    private final StoreScopeGuard storeScope;
    private final com.kaknnea.pos.security.StoreAccessService storeAccess;

    public FinanceService(
            SupplierInvoiceRepository supplierInvoiceRepository,
            SupplierPaymentRepository supplierPaymentRepository,
            PurchaseReturnRepository purchaseReturnRepository,
            SaleRepository saleRepository,
            CustomerRepository customerRepository,
            CustomerCreditAllocationRepository allocationRepository,
            StoreRepository storeRepository,
            StoreScopeGuard storeScope,
            com.kaknnea.pos.security.StoreAccessService storeAccess) {
        this.supplierInvoiceRepository = supplierInvoiceRepository;
        this.supplierPaymentRepository = supplierPaymentRepository;
        this.purchaseReturnRepository = purchaseReturnRepository;
        this.saleRepository = saleRepository;
        this.customerRepository = customerRepository;
        this.allocationRepository = allocationRepository;
        this.storeRepository = storeRepository;
        this.storeScope = storeScope;
        this.storeAccess = storeAccess;
    }

    @Transactional(readOnly = true)
    public FinanceDtos.PayablesSummaryResponse payablesSummary() {
        return payablesSummary(null);
    }

    /**
     * Supplier balances. A bill's store is the store it was bought for (a bill with no store is company-wide). {@code storeId}: that store's
     * bills (authorized: AUDIT logs, ENFORCE 403); none sent = the caller's own store, or every store together for an all-stores caller, with
     * a per-store breakdown. A one-store shop sees exactly what it always saw.
     */
    @Transactional(readOnly = true)
    public FinanceDtos.PayablesSummaryResponse payablesSummary(Long storeId) {
        Long scope = storeScope.resolveReportStore(storeId, "supplier balances");
        boolean several = storeAccess.onlyStoreId() == null;
        List<SupplierInvoice> invoices = scope == null
                ? supplierInvoiceRepository.findOpenPayables(PageRequest.of(0, SUMMARY_DETAIL_LIMIT))
                : supplierInvoiceRepository.findOpenPayablesInStore(scope, PageRequest.of(0, SUMMARY_DETAIL_LIMIT));

        FinanceDtos.PayablesSummaryResponse response = new FinanceDtos.PayablesSummaryResponse();
        List<Object[]> perStore = several ? supplierInvoiceRepository.summarizeOpenPayablesByStore() : List.of();
        if (scope == null) {
            response.setInvoiceCount(Math.toIntExact(Math.min(Integer.MAX_VALUE, supplierInvoiceRepository.countOpenPayables())));
            response.setTotalOutstanding(supplierInvoiceRepository.sumOpenPayableOutstanding());
            response.setTotalOpenInvoices(supplierInvoiceRepository.sumOpenPayableTotal());
        } else {
            BigDecimal outstanding = BigDecimal.ZERO;
            BigDecimal total = BigDecimal.ZERO;
            int count = 0;
            for (Object[] row : perStore) {
                if (row[0] != null && scope.equals(((Number) row[0]).longValue())) {
                    outstanding = (BigDecimal) row[1];
                    total = (BigDecimal) row[2];
                    count = ((Number) row[3]).intValue();
                }
            }
            response.setInvoiceCount(count);
            response.setTotalOutstanding(outstanding);
            response.setTotalOpenInvoices(total);
            response.setStoreId(scope);
            response.setStoreName(storeNameOf(scope));
        }
        if (several) {
            List<FinanceDtos.StoreAmount> byStore = new ArrayList<>();
            for (Object[] row : perStore) {
                FinanceDtos.StoreAmount part = new FinanceDtos.StoreAmount();
                part.setTotalOutstanding((BigDecimal) row[1]);
                part.setInvoiceCount(((Number) row[3]).intValue());
                if (row[0] == null) {
                    response.setCompanyWide(part);
                } else {
                    part.setStoreId(((Number) row[0]).longValue());
                    part.setStoreName(storeNameOf(part.getStoreId()));
                    byStore.add(part);
                }
            }
            if (response.getCompanyWide() == null) {
                response.setCompanyWide(new FinanceDtos.StoreAmount());
            }
            if (scope == null) {
                response.setByStore(byStore);
            }
        }
        response.setInvoices(invoices.stream().map(this::toPayableRow).toList());
        response.setAging(buildPayableAging(response.getInvoices()));
        return response;
    }

    private String storeNameOf(Long id) {
        return id == null ? null : storeRepository.findById(id).map(com.kaknnea.pos.domain.Store::getName).orElse(null);
    }

    @Transactional(readOnly = true)
    public FinanceDtos.ReceivablesSummaryResponse receivablesSummary() {
        return receivablesSummary(null);
    }

    /**
     * Customer credit is shared between the stores (decision 7): one balance and one limit per customer. What this adds is where the credit
     * was GIVEN - each credit sale belongs to the store it was sold in - so a store sees its own credit sales and what was collected on them,
     * and an all-stores caller also sees every store's activity and the combined total.
     */
    @Transactional(readOnly = true)
    public FinanceDtos.ReceivablesSummaryResponse receivablesSummary(Long storeId) {
        Long scope = storeScope.resolveReportStore(storeId, "customer credit");
        boolean several = storeAccess.onlyStoreId() == null;
        FinanceDtos.ReceivablesSummaryResponse response = new FinanceDtos.ReceivablesSummaryResponse();
        List<Sale> sales;
        if (scope == null && !several) {
            sales = saleRepository.findOpenReceivables(PageRequest.of(0, SUMMARY_DETAIL_LIMIT));
            response.setInvoiceCount(Math.toIntExact(Math.min(Integer.MAX_VALUE, saleRepository.countOpenReceivables())));
            response.setTotalOutstanding(saleRepository.sumOpenReceivableOutstanding());
        } else {
            // the split is summed in the database (one grouped query): no row cap, however many credit sales are open
            java.util.Map<Long, FinanceDtos.StoreActivity> perStore = new java.util.LinkedHashMap<>();
            FinanceDtos.StoreActivity unassigned = new FinanceDtos.StoreActivity();
            int allCount = 0;
            BigDecimal allOutstanding = BigDecimal.ZERO;
            for (Object[] row : saleRepository.summarizeOpenReceivablesByStore()) {
                FinanceDtos.StoreActivity part = new FinanceDtos.StoreActivity();
                part.setInvoiceCount(((Number) row[1]).intValue());
                part.setCreditSalesTotal((BigDecimal) row[2]);
                part.setCollectedTotal((BigDecimal) row[3]);
                part.setOutstanding((BigDecimal) row[4]);
                allCount += part.getInvoiceCount();
                allOutstanding = allOutstanding.add(part.getOutstanding());
                if (row[0] == null) {
                    unassigned = part;
                } else {
                    part.setStoreId(((Number) row[0]).longValue());
                    part.setStoreName(storeNameOf(part.getStoreId()));
                    perStore.put(part.getStoreId(), part);
                }
            }
            if (scope == null) {
                sales = saleRepository.findOpenReceivables(PageRequest.of(0, SUMMARY_DETAIL_LIMIT));
                response.setInvoiceCount(allCount);
                response.setTotalOutstanding(allOutstanding);
                response.setByStore(new ArrayList<>(perStore.values()));
                response.setUnassigned(unassigned);
            } else {
                sales = saleRepository.findOpenReceivablesInStore(scope, PageRequest.of(0, SUMMARY_DETAIL_LIMIT));
                FinanceDtos.StoreActivity mine = perStore.get(scope);
                if (mine == null) {
                    mine = new FinanceDtos.StoreActivity();
                    mine.setStoreId(scope);
                    mine.setStoreName(storeNameOf(scope));
                }
                response.setInvoiceCount(mine.getInvoiceCount());
                response.setTotalOutstanding(mine.getOutstanding());
                response.setStoreId(scope);
                response.setStoreName(mine.getStoreName());
                response.setStoreActivity(mine);
            }
        }
        // the credit limit is the customer's, shared by every store
        response.setTotalCreditLimit(customerRepository.sumCreditLimit());
        java.util.Map<Long, Instant> lastPayment = new java.util.HashMap<>();
        if (!sales.isEmpty()) {
            for (Object[] row : allocationRepository.findLastRepaymentAtBySaleIds(
                    sales.stream().map(Sale::getId).toList())) {
                lastPayment.put((Long) row[0], (Instant) row[1]);
            }
        }
        response.setInvoices(sales.stream().map(sale -> {
            FinanceDtos.ReceivableRow row = toReceivableRow(sale);
            Instant at = lastPayment.get(sale.getId());
            row.setLastPaymentAt(at == null ? null : at.toString());
            return row;
        }).toList());
        response.setAging(buildReceivableAging(response.getInvoices()));
        return response;
    }

    @Transactional(readOnly = true)
    public List<FinanceDtos.ApLedgerEntry> apLedger() {
        return apLedger(DEFAULT_LEDGER_LIMIT);
    }

    @Transactional(readOnly = true)
    public List<FinanceDtos.ApLedgerEntry> apLedger(int limit) {
        return apLedger(limit, null);
    }

    /** The supplier ledger of one store (bills, payments of its bills, its purchase returns), or of every store together. */
    @Transactional(readOnly = true)
    public List<FinanceDtos.ApLedgerEntry> apLedger(int limit, Long storeId) {
        Long scope = storeScope.resolveReportStore(storeId, "supplier ledger");
        int rowLimit = Math.min(Math.max(1, limit), 2_000);
        List<FinanceDtos.ApLedgerEntry> entries = new ArrayList<>();
        for (SupplierInvoice invoice : (scope == null ? supplierInvoiceRepository.findRecentForLedger(PageRequest.of(0, rowLimit)) : supplierInvoiceRepository.findRecentForLedgerInStore(scope, PageRequest.of(0, rowLimit)))) {
            FinanceDtos.ApLedgerEntry entry = new FinanceDtos.ApLedgerEntry();
            entry.setEntryType("BILL");
            entry.setSupplierId(invoice.getSupplier().getId());
            entry.setSupplierName(invoice.getSupplier().getName());
            entry.setDocumentId(invoice.getId());
            entry.setDocumentNumber(invoice.getInvoiceNumber());
            entry.setOccurredAt(invoice.getCreatedAt());
            entry.setCredit(invoice.getTotalAmount());
            entry.setBalanceImpact(invoice.getTotalAmount());
            entry.setNote("Vendor bill posted");
            entries.add(entry);
        }
        for (SupplierPayment payment : (scope == null ? supplierPaymentRepository.findRecentForLedger(PageRequest.of(0, rowLimit)) : supplierPaymentRepository.findRecentForLedgerInStore(scope, PageRequest.of(0, rowLimit)))) {
            FinanceDtos.ApLedgerEntry entry = new FinanceDtos.ApLedgerEntry();
            entry.setEntryType("PAYMENT");
            entry.setSupplierId(payment.getSupplierInvoice().getSupplier().getId());
            entry.setSupplierName(payment.getSupplierInvoice().getSupplier().getName());
            entry.setDocumentId(payment.getId());
            entry.setDocumentNumber(payment.getReference() != null && !payment.getReference().isBlank() ? payment.getReference() : DocumentNumberUtil.format("PAY", payment.getId()));
            entry.setOccurredAt(payment.getPaidAt());
            entry.setDebit(payment.getAmount());
            entry.setBalanceImpact(payment.getAmount().negate());
            entry.setNote("Supplier payment posted");
            entries.add(entry);
        }
        for (PurchaseReturn purchaseReturn : (scope == null ? purchaseReturnRepository.findRecentForLedger(PageRequest.of(0, rowLimit)) : purchaseReturnRepository.findRecentForLedgerInStore(scope, PageRequest.of(0, rowLimit)))) {
            FinanceDtos.ApLedgerEntry entry = new FinanceDtos.ApLedgerEntry();
            entry.setEntryType("RETURN");
            entry.setSupplierId(purchaseReturn.getSupplier().getId());
            entry.setSupplierName(purchaseReturn.getSupplier().getName());
            entry.setDocumentId(purchaseReturn.getId());
            entry.setDocumentNumber("RET-" + purchaseReturn.getId());
            entry.setOccurredAt(purchaseReturn.getCreatedAt());
            entry.setDebit(purchaseReturn.getTotalAmount());
            entry.setBalanceImpact(purchaseReturn.getTotalAmount().negate());
            entry.setNote("Purchase return reduces payable");
            entries.add(entry);
        }
        return entries.stream()
                .sorted((a, b) -> {
                    Instant right = b.getOccurredAt() != null ? b.getOccurredAt() : Instant.EPOCH;
                    Instant left = a.getOccurredAt() != null ? a.getOccurredAt() : Instant.EPOCH;
                    return right.compareTo(left);
                })
                .limit(rowLimit)
                .toList();
    }

    private FinanceDtos.PayableRow toPayableRow(SupplierInvoice invoice) {
        FinanceDtos.PayableRow row = new FinanceDtos.PayableRow();
        row.setSupplierInvoiceId(invoice.getId());
        row.setInvoiceNumber(invoice.getInvoiceNumber());
        row.setSupplierName(invoice.getSupplier().getName());
        row.setInvoiceDate(invoice.getInvoiceDate() == null ? null : invoice.getInvoiceDate().toString());
        row.setStatus(invoice.getStatus());
        row.setTotalAmount(invoice.getTotalAmount());
        row.setPaidAmount(invoice.getPaidAmount());
        row.setOutstandingAmount(invoice.getOutstandingAmount());
        row.setAgeDays(invoice.getInvoiceDate() == null ? 0 : (int) ChronoUnit.DAYS.between(invoice.getInvoiceDate(), BusinessTime.today()));
        return row;
    }

    private FinanceDtos.ReceivableRow toReceivableRow(Sale sale) {
        FinanceDtos.ReceivableRow row = new FinanceDtos.ReceivableRow();
        row.setSaleId(sale.getId());
        row.setInvoiceNumber(DocumentNumberUtil.saleNumber(sale));
        row.setCustomerId(sale.getCustomer() != null ? sale.getCustomer().getId() : null);
        row.setCustomerName(sale.getCustomer() != null ? sale.getCustomer().getNameEn() : "Walk-in");
        row.setCreatedAt(sale.getCreatedAt() == null ? null : sale.getCreatedAt().toString());
        row.setDueAt(sale.getCreditDueAt() == null ? null : sale.getCreditDueAt().toString());
        row.setStatus(sale.getStatus());
        row.setGrandTotal(sale.getGrandTotal());
        row.setPaidAmount(sale.getPaidAmount());
        row.setOutstandingAmount(sale.getGrandTotal().subtract(sale.getPaidAmount()));
        row.setReturnedAmount(sale.getCreditReturnAmount());
        Instant dueAt = sale.getCreditDueAt() != null ? sale.getCreditDueAt() : sale.getCreatedAt();
        LocalDate dueDate = dueAt == null ? BusinessTime.today() : LocalDate.ofInstant(dueAt, BusinessTime.ZONE);
        row.setAgeDays((int) ChronoUnit.DAYS.between(dueDate, BusinessTime.today()));
        return row;
    }

    private List<FinanceDtos.AgingBucket> buildPayableAging(List<FinanceDtos.PayableRow> rows) {
        return buildAging(rows.stream().map(FinanceAgingRow::fromPayable).toList());
    }

    private List<FinanceDtos.AgingBucket> buildReceivableAging(List<FinanceDtos.ReceivableRow> rows) {
        return buildAging(rows.stream().map(FinanceAgingRow::fromReceivable).toList());
    }

    private List<FinanceDtos.AgingBucket> buildAging(List<FinanceAgingRow> rows) {
        return List.of(
                agingBucket("Current", rows, age -> age <= 0),
                agingBucket("1-30 days", rows, age -> age > 0 && age <= 30),
                agingBucket("31-60 days", rows, age -> age > 30 && age <= 60),
                agingBucket("61+ days", rows, age -> age > 60)
        );
    }

    private FinanceDtos.AgingBucket agingBucket(String name, List<FinanceAgingRow> rows, java.util.function.IntPredicate predicate) {
        FinanceDtos.AgingBucket bucket = new FinanceDtos.AgingBucket();
        bucket.setBucket(name);
        List<FinanceAgingRow> matches = new ArrayList<>(rows.stream().filter(row -> predicate.test(row.ageDays())).toList());
        bucket.setCount(matches.size());
        bucket.setAmount(matches.stream().map(FinanceAgingRow::amount).reduce(BigDecimal.ZERO, BigDecimal::add));
        return bucket;
    }

    private record FinanceAgingRow(int ageDays, BigDecimal amount) {
        static FinanceAgingRow fromPayable(FinanceDtos.PayableRow row) {
            return new FinanceAgingRow(row.getAgeDays(), row.getOutstandingAmount());
        }

        static FinanceAgingRow fromReceivable(FinanceDtos.ReceivableRow row) {
            return new FinanceAgingRow(row.getAgeDays(), row.getOutstandingAmount());
        }
    }
}
