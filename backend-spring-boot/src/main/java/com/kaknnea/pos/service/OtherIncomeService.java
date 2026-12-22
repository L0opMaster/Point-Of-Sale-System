package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.OtherIncome;
import com.kaknnea.pos.util.BusinessTime;
import com.kaknnea.pos.domain.OtherIncomeCategory;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.OtherIncomeDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.OtherIncomeCategoryRepository;
import com.kaknnea.pos.repository.OtherIncomeRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.util.SecurityUtil;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Sort;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.time.YearMonth;
import java.util.List;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class OtherIncomeService {
    private final OtherIncomeRepository incomeRepository;
    private final OtherIncomeCategoryRepository categoryRepository;
    private final UserRepository userRepository;

    @Transactional(readOnly = true)
    public List<OtherIncomeDtos.CategoryResponse> listCategories() {
        return categoryRepository.findAllByOrderByNameEnAsc().stream().map(this::toCategoryResponse).collect(Collectors.toList());
    }

    @Transactional
    public OtherIncomeDtos.CategoryResponse createCategory(OtherIncomeDtos.CategoryRequest request) {
        OtherIncomeCategory category = new OtherIncomeCategory();
        category.setNameEn(request.getNameEn().trim());
        category.setNameKm(request.getNameKm().trim());
        category.setColor(request.getColor() != null ? request.getColor() : "#16a34a");
        category.setActive(request.isActive());
        return toCategoryResponse(categoryRepository.save(category));
    }

    @Transactional
    public OtherIncomeDtos.CategoryResponse updateCategory(Long id, OtherIncomeDtos.CategoryRequest request) {
        OtherIncomeCategory category = categoryRepository.findById(id).orElseThrow(() -> new ApiException("Income category not found"));
        category.setNameEn(request.getNameEn().trim());
        category.setNameKm(request.getNameKm().trim());
        category.setColor(request.getColor() != null ? request.getColor() : category.getColor());
        category.setActive(request.isActive());
        return toCategoryResponse(categoryRepository.save(category));
    }

    @Transactional
    public void deleteCategory(Long id) {
        OtherIncomeCategory category = categoryRepository.findById(id).orElseThrow(() -> new ApiException("Income category not found"));
        category.setActive(false);
        categoryRepository.save(category);
    }

    @Transactional(readOnly = true)
    public List<OtherIncomeDtos.IncomeResponse> list(String from, String to, Long categoryId, String status) {
        return list(from, to, categoryId, status, null);
    }

    /** Field-injected and optional so plain unit tests can build the service. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private FinanceStoreService financeStores;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private StoreScopeGuard storeScope;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private AuditService auditService;

    /** What the audit trail keeps of an other income: amount, category, store, date and status (null store = company-wide). */
    private static java.util.Map<String, Object> snapshot(OtherIncome i) {
        java.util.Map<String, Object> m = new java.util.LinkedHashMap<>();
        m.put("incomeNumber", i.getIncomeNumber());
        m.put("amount", i.getAmount());
        m.put("category", i.getCategory() == null ? null : i.getCategory().getNameEn() + " (#" + i.getCategory().getId() + ")");
        m.put("store", i.getStore() == null ? "company-wide" : i.getStore().getName() + " (#" + i.getStore().getId() + ")");
        m.put("incomeDate", i.getIncomeDate() == null ? null : i.getIncomeDate().toString());
        m.put("payerName", i.getPayerName());
        m.put("description", i.getDescription());
        m.put("paymentMethod", i.getPaymentMethod());
        m.put("reference", i.getReference());
        m.put("status", i.getStatus());
        m.put("active", i.isActive());
        return m;
    }

    private void audit(User actor, String action, OtherIncome i, Object before, Object after) {
        if (auditService != null) {
            auditService.log(actor, action, "OtherIncome", String.valueOf(i.getId()), before, after);
        }
    }

    /** The other income the caller may see: their store(s) by default (AUDIT: all, the excess logged); an all-stores caller may pass {@code storeFilter}. */
    @Transactional(readOnly = true)
    public List<OtherIncomeDtos.IncomeResponse> list(String from, String to, Long categoryId, String status, Long storeFilter) {
        Sort sort = Sort.by(Sort.Direction.DESC, "incomeDate", "id");
        List<OtherIncome> incomes;
        if (from != null && to != null) {
            LocalDate fromDate = LocalDate.parse(from);
            LocalDate toDate = LocalDate.parse(to);
            incomes = status != null && !status.isBlank()
                    ? incomeRepository.findAllByActiveTrueAndIncomeDateBetweenAndStatus(fromDate, toDate, status, sort)
                    : incomeRepository.findAllByActiveTrueAndIncomeDateBetween(fromDate, toDate, sort);
        } else if (categoryId != null) {
            incomes = incomeRepository.findAllByActiveTrueAndCategoryId(categoryId, sort);
        } else if (status != null && !status.isBlank()) {
            incomes = incomeRepository.findAllByActiveTrueAndStatus(status, sort);
        } else {
            incomes = incomeRepository.findAllByActiveTrue(sort);
        }
        if (storeScope != null) {
            StoreScopeGuard.ListScope scope = storeScope.listScope(storeFilter, "other income");
            incomes = storeScope.hideUnassigned(storeScope.filterRows(scope, incomes, i -> i.getStore() == null ? null : i.getStore().getId()),
                    i -> i.getStore() == null ? null : i.getStore().getId());
        }
        return incomes.stream().map(this::toResponse).collect(Collectors.toList());
    }

    @Transactional
    public OtherIncomeDtos.IncomeResponse create(OtherIncomeDtos.IncomeRequest request) {
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElseThrow();
        OtherIncomeCategory category = categoryRepository.findById(request.getCategoryId()).orElseThrow(() -> new ApiException("Income category not found"));
        OtherIncome income = new OtherIncome();
        income.setStore(financeStores == null ? null : financeStores.storeForNewRow(request.getStoreId(), request.getCompanyWide(), "other income"));
        applyRequest(income, request, category);
        income.setStatus("APPROVED");
        income.setCreatedBy(actor);
        income.setApprovedBy(actor);
        income.setApprovedAt(Instant.now());
        income.setActive(true);
        OtherIncome saved = incomeRepository.save(income);
        saved.setIncomeNumber("OIN-" + String.format("%06d", saved.getId()));
        OtherIncome numbered = incomeRepository.save(saved);
        audit(actor, "OTHER_INCOME_CREATE", numbered, null, snapshot(numbered));
        return toResponse(numbered);
    }

    @Transactional
    public OtherIncomeDtos.IncomeResponse update(Long id, OtherIncomeDtos.IncomeRequest request) {
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        OtherIncome income = incomeRepository.findById(id).orElseThrow(() -> new ApiException("Other income not found"));
        Object beforeSnapshot = snapshot(income);
        OtherIncomeCategory category = categoryRepository.findById(request.getCategoryId()).orElseThrow(() -> new ApiException("Income category not found"));
        if (financeStores != null) {
            financeStores.authorizeRow(income.getStore() == null ? null : income.getStore().getId(), "other income " + id);
            com.kaknnea.pos.domain.Store before = income.getStore();
            income.setStore(financeStores.storeForEdit(before, request.getStoreId(), request.getCompanyWide(), "other income " + id));
            financeStores.logRetag("OTHER_INCOME_STORE_RETAG", "OtherIncome", id, before, income.getStore());
        }
        applyRequest(income, request, category);
        OtherIncome saved = incomeRepository.save(income);
        audit(actor, "OTHER_INCOME_UPDATE", saved, beforeSnapshot, snapshot(saved));
        return toResponse(saved);
    }

    @Transactional
    public OtherIncomeDtos.IncomeResponse approve(Long id) {
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElseThrow();
        OtherIncome income = incomeRepository.findById(id).orElseThrow(() -> new ApiException("Other income not found"));
        if (financeStores != null) {
            financeStores.authorizeRow(income.getStore() == null ? null : income.getStore().getId(), "other income " + id);
        }
        if ("APPROVED".equals(income.getStatus())) {
            return toResponse(income);
        }
        Object before = snapshot(income);
        income.setStatus("APPROVED");
        income.setApprovedBy(actor);
        income.setApprovedAt(Instant.now());
        OtherIncome saved = incomeRepository.save(income);
        audit(actor, "OTHER_INCOME_APPROVE", saved, before, snapshot(saved));
        return toResponse(saved);
    }

    @Transactional
    public OtherIncomeDtos.IncomeResponse revertToDraft(Long id) {
        OtherIncome income = incomeRepository.findById(id).orElseThrow(() -> new ApiException("Other income not found"));
        throw new ApiException("Draft income is disabled. Use edit or delete instead.");
    }

    @Transactional
    public void delete(Long id) {
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        OtherIncome income = incomeRepository.findById(id).orElseThrow(() -> new ApiException("Other income not found"));
        if (financeStores != null) {
            financeStores.authorizeRow(income.getStore() == null ? null : income.getStore().getId(), "other income " + id);
        }
        Object before = snapshot(income);
        income.setActive(false);
        OtherIncome saved = incomeRepository.save(income);
        audit(actor, "OTHER_INCOME_DELETE", saved, before, snapshot(saved));
    }

    @Transactional(readOnly = true)
    public OtherIncomeDtos.Summary summary() {
        return summary(null);
    }

    /** Month totals of one store (the store sent, else the caller's own), the company-wide rows apart; every store together for an all-stores caller. */
    @Transactional(readOnly = true)
    public OtherIncomeDtos.Summary summary(Long storeId) {
        YearMonth thisMonth = YearMonth.from(BusinessTime.today());
        YearMonth lastMonth = thisMonth.minusMonths(1);
        Long scope = financeStores == null ? null : financeStores.summaryStore(storeId, "other income summary");
        OtherIncomeDtos.Summary summary = new OtherIncomeDtos.Summary();
        if (scope == null) {
            summary.setTotalThisMonth(incomeRepository.sumAmountByDateRange(thisMonth.atDay(1), thisMonth.atEndOfMonth()));
            summary.setTotalLastMonth(incomeRepository.sumAmountByDateRange(lastMonth.atDay(1), lastMonth.atEndOfMonth()));
            summary.setCountApproved(incomeRepository.countByStatus("APPROVED"));
        } else {
            summary.setTotalThisMonth(incomeRepository.sumAmountByDateRangeInStore(thisMonth.atDay(1), thisMonth.atEndOfMonth(), scope));
            summary.setTotalLastMonth(incomeRepository.sumAmountByDateRangeInStore(lastMonth.atDay(1), lastMonth.atEndOfMonth(), scope));
            summary.setCountApproved(incomeRepository.countByStatusInStore("APPROVED", scope));
            com.kaknnea.pos.dto.FinanceDtos.CompanyWideMonthTotals companyWide = new com.kaknnea.pos.dto.FinanceDtos.CompanyWideMonthTotals();
            companyWide.setTotalThisMonth(incomeRepository.sumAmountByDateRangeCompanyWide(thisMonth.atDay(1), thisMonth.atEndOfMonth()));
            companyWide.setTotalLastMonth(incomeRepository.sumAmountByDateRangeCompanyWide(lastMonth.atDay(1), lastMonth.atEndOfMonth()));
            summary.setCompanyWide(companyWide);
            summary.setStoreId(scope);
            summary.setStoreName(financeStores.storeName(scope));
        }
        summary.setCountDraft(0);
        java.util.Map<Long, BigDecimal> byCategoryTotals = new java.util.HashMap<>();
        for (Object[] row : scope == null ? incomeRepository.sumByCategory(thisMonth.atDay(1), thisMonth.atEndOfMonth())
                : incomeRepository.sumByCategoryInStore(thisMonth.atDay(1), thisMonth.atEndOfMonth(), scope)) {
            byCategoryTotals.put(((Number) row[0]).longValue(), (BigDecimal) row[1]);
        }
        summary.setByCategory(categoryRepository.findAllByActiveOrderByNameEnAsc(true).stream().map(category -> {
            OtherIncomeDtos.CategoryBreakdown row = new OtherIncomeDtos.CategoryBreakdown();
            row.setCategoryId(category.getId());
            row.setCategoryNameEn(category.getNameEn());
            row.setCategoryNameKm(category.getNameKm());
            row.setCategoryColor(category.getColor());
            row.setTotal(byCategoryTotals.getOrDefault(category.getId(), BigDecimal.ZERO));
            return row;
        }).collect(Collectors.toList()));
        return summary;
    }

    private void applyRequest(OtherIncome income, OtherIncomeDtos.IncomeRequest request, OtherIncomeCategory category) {
        income.setIncomeDate(LocalDate.parse(request.getIncomeDate()));
        income.setCategory(category);
        income.setPayerName(request.getPayerName());
        income.setDescription(request.getDescription().trim());
        income.setAmount(request.getAmount());
        income.setPaymentMethod(request.getPaymentMethod() != null ? request.getPaymentMethod() : "CASH");
        income.setReference(request.getReference());
        income.setNote(request.getNote());
    }

    private OtherIncomeDtos.CategoryResponse toCategoryResponse(OtherIncomeCategory category) {
        OtherIncomeDtos.CategoryResponse response = new OtherIncomeDtos.CategoryResponse();
        response.setId(category.getId());
        response.setNameEn(category.getNameEn());
        response.setNameKm(category.getNameKm());
        response.setColor(category.getColor());
        response.setActive(category.isActive());
        return response;
    }

    private OtherIncomeDtos.IncomeResponse toResponse(OtherIncome income) {
        OtherIncomeDtos.IncomeResponse response = new OtherIncomeDtos.IncomeResponse();
        response.setId(income.getId());
        response.setIncomeNumber(income.getIncomeNumber());
        response.setIncomeDate(income.getIncomeDate() != null ? income.getIncomeDate().toString() : null);
        response.setCategoryId(income.getCategory() != null ? income.getCategory().getId() : null);
        response.setCategoryNameEn(income.getCategory() != null ? income.getCategory().getNameEn() : null);
        response.setCategoryNameKm(income.getCategory() != null ? income.getCategory().getNameKm() : null);
        response.setCategoryColor(income.getCategory() != null ? income.getCategory().getColor() : null);
        response.setPayerName(income.getPayerName());
        response.setDescription(income.getDescription());
        response.setAmount(income.getAmount());
        response.setPaymentMethod(income.getPaymentMethod());
        response.setReference(income.getReference());
        response.setNote(income.getNote());
        response.setStatus(income.getStatus());
        response.setCreatedByName(income.getCreatedBy() != null ? income.getCreatedBy().getFullName() : null);
        response.setApprovedByName(income.getApprovedBy() != null ? income.getApprovedBy().getFullName() : null);
        response.setApprovedAt(income.getApprovedAt() != null ? income.getApprovedAt().toString() : null);
        response.setCreatedAt(income.getCreatedAt() != null ? income.getCreatedAt().toString() : null);
        response.setStoreId(income.getStore() == null ? null : income.getStore().getId());
        response.setStoreName(income.getStore() == null ? null : income.getStore().getName());
        response.setCompanyWide(income.getStore() == null);
        return response;
    }
}
