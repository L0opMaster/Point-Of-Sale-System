package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.DailyPurchase;
import com.kaknnea.pos.util.BusinessTime;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.DailyPurchaseDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.DailyPurchaseRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.util.SecurityUtil;
import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.LocalDate;
import java.time.format.DateTimeParseException;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/** Day-to-day purchases with no supplier: record, correct, remove, total up. */
@Service
@RequiredArgsConstructor
public class DailyPurchaseService {

    private final DailyPurchaseRepository repository;
    private final UserRepository userRepository;
    private final AuditService auditService;

    @Transactional(readOnly = true)
    public List<DailyPurchaseDtos.DailyPurchaseResponse> list(String from, String to) {
        return list(from, to, null);
    }

    /** Field-injected and optional so plain unit tests can build the service. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private FinanceStoreService financeStores;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private StoreScopeGuard storeScope;

    /** The daily purchases the caller may see: their store(s) by default (AUDIT: all, the excess logged); an all-stores caller may pass {@code storeFilter}. */
    @Transactional(readOnly = true)
    public List<DailyPurchaseDtos.DailyPurchaseResponse> list(String from, String to, Long storeFilter) {
        LocalDate fromDate = parseDate(from, BusinessTime.today());
        LocalDate toDate = parseDate(to, fromDate);
        requireOrdered(fromDate, toDate);
        List<DailyPurchase> rows = repository.findByActiveTrueAndPurchaseDateBetweenOrderByPurchaseDateDescIdDesc(fromDate, toDate);
        if (storeScope != null) {
            StoreScopeGuard.ListScope scope = storeScope.listScope(storeFilter, "daily purchase");
            rows = storeScope.hideUnassigned(storeScope.filterRows(scope, rows, r -> r.getStore() == null ? null : r.getStore().getId()),
                    r -> r.getStore() == null ? null : r.getStore().getId());
        }
        return rows.stream().map(this::toResponse).toList();
    }

    @Transactional(readOnly = true)
    public DailyPurchaseDtos.DailyPurchaseSummary summary(String from, String to) {
        return summary(from, to, null);
    }

    /** The totals of one store (the store sent, else the caller's own), the company-wide purchases apart; every store together for an all-stores caller. */
    @Transactional(readOnly = true)
    public DailyPurchaseDtos.DailyPurchaseSummary summary(String from, String to, Long storeId) {
        LocalDate fromDate = parseDate(from, BusinessTime.today());
        LocalDate toDate = parseDate(to, fromDate);
        requireOrdered(fromDate, toDate);
        List<DailyPurchase> all = repository
                .findByActiveTrueAndPurchaseDateBetweenOrderByPurchaseDateDescIdDesc(fromDate, toDate);
        Long scope = financeStores == null ? null : financeStores.summaryStore(storeId, "daily purchase summary");
        List<DailyPurchase> rows = scope == null ? all
                : all.stream().filter(p -> p.getStore() != null && scope.equals(p.getStore().getId())).toList();
        DailyPurchaseDtos.DailyPurchaseSummary summary = new DailyPurchaseDtos.DailyPurchaseSummary();
        if (scope != null) {
            List<DailyPurchase> companyWide = all.stream().filter(p -> p.getStore() == null).toList();
            DailyPurchaseDtos.CompanyWideTotals apart = new DailyPurchaseDtos.CompanyWideTotals();
            apart.setCount(companyWide.size());
            apart.setTotalAmount(companyWide.stream().map(DailyPurchase::getTotalPrice).reduce(BigDecimal.ZERO, BigDecimal::add));
            summary.setCompanyWide(apart);
            summary.setStoreId(scope);
            summary.setStoreName(financeStores.storeName(scope));
        }
        summary.setFrom(fromDate.toString());
        summary.setTo(toDate.toString());
        summary.setCount(rows.size());
        summary.setTotalAmount(rows.stream()
                .map(DailyPurchase::getTotalPrice)
                .reduce(BigDecimal.ZERO, BigDecimal::add));
        return summary;
    }

    @Transactional
    public DailyPurchaseDtos.DailyPurchaseResponse create(DailyPurchaseDtos.DailyPurchaseRequest request) {
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        DailyPurchase purchase = new DailyPurchase();
        purchase.setStore(financeStores == null ? null : financeStores.storeForNewRow(request.getStoreId(), request.getCompanyWide(), "daily purchase"));
        apply(purchase, request);
        purchase.setCreatedBy(actor);
        DailyPurchase saved = repository.save(purchase);
        auditService.log(actor, "DAILY_PURCHASE_CREATE", "DailyPurchase", String.valueOf(saved.getId()), null, saved);
        return toResponse(saved);
    }

    @Transactional
    public DailyPurchaseDtos.DailyPurchaseResponse update(Long id, DailyPurchaseDtos.DailyPurchaseRequest request) {
        DailyPurchase purchase = requireActive(id);
        if (financeStores != null) {
            financeStores.authorizeRow(purchase.getStore() == null ? null : purchase.getStore().getId(), "daily purchase " + id);
            com.kaknnea.pos.domain.Store before = purchase.getStore();
            purchase.setStore(financeStores.storeForEdit(before, request.getStoreId(), request.getCompanyWide(), "daily purchase " + id));
            financeStores.logRetag("DAILY_PURCHASE_STORE_RETAG", "DailyPurchase", id, before, purchase.getStore());
        }
        apply(purchase, request);
        DailyPurchase saved = repository.save(purchase);
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "DAILY_PURCHASE_UPDATE", "DailyPurchase", String.valueOf(saved.getId()), null, saved);
        return toResponse(saved);
    }

    /** Takes it off the lists and totals; the row is kept (soft delete) for the audit trail. */
    @Transactional
    public void delete(Long id) {
        DailyPurchase purchase = requireActive(id);
        if (financeStores != null) {
            financeStores.authorizeRow(purchase.getStore() == null ? null : purchase.getStore().getId(), "daily purchase " + id);
        }
        purchase.setActive(false);
        repository.save(purchase);
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "DAILY_PURCHASE_DELETE", "DailyPurchase", String.valueOf(id), purchase, null);
    }

    // ── helpers ──────────────────────────────────────────────────────────

    private DailyPurchase requireActive(Long id) {
        return repository.findById(id)
                .filter(DailyPurchase::isActive)
                .orElseThrow(() -> new ApiException("Daily purchase not found"));
    }

    /** Copies the request onto [purchase]; fills the total from qty x price when none was typed. */
    void apply(DailyPurchase purchase, DailyPurchaseDtos.DailyPurchaseRequest request) {
        purchase.setPurchaseDate(parseDate(request.getPurchaseDate(), BusinessTime.today()));
        purchase.setItemName(request.getItemName().trim());
        purchase.setQuantity(request.getQuantity());
        purchase.setUnit(blankToNull(request.getUnit()));
        purchase.setUnitPrice(request.getUnitPrice().setScale(2, RoundingMode.HALF_UP));
        BigDecimal total = request.getTotalPrice() != null
                ? request.getTotalPrice()
                : request.getQuantity().multiply(request.getUnitPrice());
        purchase.setTotalPrice(total.setScale(2, RoundingMode.HALF_UP));
        purchase.setNote(blankToNull(request.getNote()));
    }

    private static String blankToNull(String value) {
        if (value == null) {
            return null;
        }
        String trimmed = value.trim();
        return trimmed.isEmpty() ? null : trimmed;
    }

    private static LocalDate parseDate(String value, LocalDate fallback) {
        if (value == null || value.isBlank()) {
            return fallback;
        }
        try {
            return LocalDate.parse(value.trim());
        } catch (DateTimeParseException e) {
            throw new ApiException("Date must look like 2026-10-06");
        }
    }

    private static void requireOrdered(LocalDate from, LocalDate to) {
        if (to.isBefore(from)) {
            throw new ApiException("Date To cannot be earlier than Date From");
        }
    }

    private DailyPurchaseDtos.DailyPurchaseResponse toResponse(DailyPurchase p) {
        DailyPurchaseDtos.DailyPurchaseResponse r = new DailyPurchaseDtos.DailyPurchaseResponse();
        r.setId(p.getId());
        r.setPurchaseDate(p.getPurchaseDate().toString());
        r.setItemName(p.getItemName());
        r.setQuantity(p.getQuantity());
        r.setUnit(p.getUnit());
        r.setUnitPrice(p.getUnitPrice());
        r.setTotalPrice(p.getTotalPrice());
        r.setNote(p.getNote());
        r.setCreatedByName(p.getCreatedBy() == null ? null : p.getCreatedBy().getFullName());
        r.setCreatedAt(p.getCreatedAt() == null ? null : p.getCreatedAt().toString());
        r.setStoreId(p.getStore() == null ? null : p.getStore().getId());
        r.setStoreName(p.getStore() == null ? null : p.getStore().getName());
        r.setCompanyWide(p.getStore() == null);
        return r;
    }
}
