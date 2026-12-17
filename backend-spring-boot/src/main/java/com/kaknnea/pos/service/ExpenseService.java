package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Expense;
import com.kaknnea.pos.util.BusinessTime;
import com.kaknnea.pos.domain.ExpenseCategory;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.ExpenseDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.ExpenseCategoryRepository;
import com.kaknnea.pos.repository.EmployeeExpenseRepository;
import com.kaknnea.pos.repository.ExpenseRepository;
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
public class ExpenseService {

    private final ExpenseRepository expenseRepository;
    private final ExpenseCategoryRepository categoryRepository;
    private final UserRepository userRepository;
    private final EmployeeExpenseRepository employeeExpenseRepository;

    // ── Categories ────────────────────────────────────────────────────────────

    @Transactional(readOnly = true)
    public List<ExpenseDtos.ExpenseCategoryResponse> listCategories() {
        return categoryRepository.findAllByOrderByNameEnAsc()
                .stream().map(this::toCategoryResponse).collect(Collectors.toList());
    }

    @Transactional
    public ExpenseDtos.ExpenseCategoryResponse createCategory(ExpenseDtos.ExpenseCategoryRequest request) {
        ExpenseCategory cat = new ExpenseCategory();
        cat.setNameEn(request.getNameEn().trim());
        cat.setNameKm(request.getNameKm().trim());
        cat.setColor(request.getColor() != null ? request.getColor() : "#6366f1");
        cat.setActive(request.isActive());
        return toCategoryResponse(categoryRepository.save(cat));
    }

    @Transactional
    public ExpenseDtos.ExpenseCategoryResponse updateCategory(Long id, ExpenseDtos.ExpenseCategoryRequest request) {
        ExpenseCategory cat = categoryRepository.findById(id)
                .orElseThrow(() -> new ApiException("Category not found"));
        cat.setNameEn(request.getNameEn().trim());
        cat.setNameKm(request.getNameKm().trim());
        cat.setColor(request.getColor() != null ? request.getColor() : cat.getColor());
        cat.setActive(request.isActive());
        return toCategoryResponse(categoryRepository.save(cat));
    }

    @Transactional
    public void deleteCategory(Long id) {
        ExpenseCategory cat = categoryRepository.findById(id)
                .orElseThrow(() -> new ApiException("Category not found"));
        cat.setActive(false);
        categoryRepository.save(cat);
    }

    // ── Expenses ──────────────────────────────────────────────────────────────

    @Transactional(readOnly = true)
    public List<ExpenseDtos.ExpenseResponse> list(String from, String to, Long categoryId, String status) {
        return list(from, to, categoryId, status, null);
    }

    /** Field-injected and optional so plain unit tests can build the service. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private FinanceStoreService financeStores;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private StoreScopeGuard storeScope;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private AuditService auditService;

    /** What the audit trail keeps of an expense: amount, category, store, date and status (null store = company-wide). */
    private static java.util.Map<String, Object> snapshot(Expense e) {
        java.util.Map<String, Object> m = new java.util.LinkedHashMap<>();
        m.put("expenseNumber", e.getExpenseNumber());
        m.put("amount", e.getAmount());
        m.put("category", e.getCategory() == null ? null : e.getCategory().getNameEn() + " (#" + e.getCategory().getId() + ")");
        m.put("store", e.getStore() == null ? "company-wide" : e.getStore().getName() + " (#" + e.getStore().getId() + ")");
        m.put("expenseDate", e.getExpenseDate() == null ? null : e.getExpenseDate().toString());
        m.put("description", e.getDescription());
        m.put("paymentMethod", e.getPaymentMethod());
        m.put("reference", e.getReference());
        m.put("status", e.getStatus());
        m.put("active", e.isActive());
        return m;
    }

    private void audit(User actor, String action, Expense e, Object before, Object after) {
        if (auditService != null) {
            auditService.log(actor, action, "Expense", String.valueOf(e.getId()), before, after);
        }
    }

    /** The expenses the caller may see: their store(s) by default (AUDIT: all, the excess logged); an all-stores caller may pass {@code storeFilter}. */
    @Transactional(readOnly = true)
    public List<ExpenseDtos.ExpenseResponse> list(String from, String to, Long categoryId, String status, Long storeFilter) {
        Sort sort = Sort.by(Sort.Direction.DESC, "expenseDate", "id");

        List<Expense> expenses;
        if (from != null && to != null) {
            LocalDate fromDate = LocalDate.parse(from);
            LocalDate toDate = LocalDate.parse(to);
            if (status != null && !status.isBlank()) {
                expenses = expenseRepository.findAllByActiveTrueAndExpenseDateBetweenAndStatus(fromDate, toDate, status, sort);
            } else {
                expenses = expenseRepository.findAllByActiveTrueAndExpenseDateBetween(fromDate, toDate, sort);
            }
        } else if (categoryId != null) {
            expenses = expenseRepository.findAllByActiveTrueAndCategoryId(categoryId, sort);
        } else if (status != null && !status.isBlank()) {
            expenses = expenseRepository.findAllByActiveTrueAndStatus(status, sort);
        } else {
            expenses = expenseRepository.findAllByActiveTrue(sort);
        }

        if (storeScope != null) {
            StoreScopeGuard.ListScope scope = storeScope.listScope(storeFilter, "expense");
            expenses = storeScope.hideUnassigned(storeScope.filterRows(scope, expenses, e -> e.getStore() == null ? null : e.getStore().getId()),
                    e -> e.getStore() == null ? null : e.getStore().getId());
        }
        return expenses.stream().map(this::toResponse).collect(Collectors.toList());
    }

    @Transactional
    public ExpenseDtos.ExpenseResponse create(ExpenseDtos.ExpenseRequest request) {
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElseThrow();
        ExpenseCategory category = categoryRepository.findById(request.getCategoryId())
                .orElseThrow(() -> new ApiException("Expense category not found"));

        Expense expense = new Expense();
        expense.setStore(financeStores == null ? null : financeStores.storeForNewRow(request.getStoreId(), request.getCompanyWide(), "expense"));
        expense.setExpenseDate(LocalDate.parse(request.getExpenseDate()));
        expense.setCategory(category);
        expense.setDescription(request.getDescription().trim());
        expense.setAmount(request.getAmount());
        expense.setPaymentMethod(request.getPaymentMethod() != null ? request.getPaymentMethod() : "CASH");
        expense.setReference(request.getReference());
        expense.setNote(request.getNote());
        expense.setStatus("APPROVED");
        expense.setCreatedBy(actor);
        expense.setApprovedBy(actor);
        expense.setApprovedAt(Instant.now());
        expense.setActive(true);

        Expense saved = expenseRepository.save(expense);
        // Generate expense number after save
        saved.setExpenseNumber("EXP-" + String.format("%06d", saved.getId()));
        Expense numbered = expenseRepository.save(saved);
        audit(actor, "EXPENSE_CREATE", numbered, null, snapshot(numbered));
        return withWarnings(toResponse(numbered));
    }

    @Transactional
    public ExpenseDtos.ExpenseResponse update(Long id, ExpenseDtos.ExpenseRequest request) {
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        Expense expense = expenseRepository.findById(id)
                .orElseThrow(() -> new ApiException("Expense not found"));
        Object beforeSnapshot = snapshot(expense);
        ExpenseCategory category = categoryRepository.findById(request.getCategoryId())
                .orElseThrow(() -> new ApiException("Expense category not found"));
        if (financeStores != null) {
            financeStores.authorizeRow(expense.getStore() == null ? null : expense.getStore().getId(), "expense " + id);
            com.kaknnea.pos.domain.Store before = expense.getStore();
            expense.setStore(financeStores.storeForEdit(before, request.getStoreId(), request.getCompanyWide(), "expense " + id));
            financeStores.logRetag("EXPENSE_STORE_RETAG", "Expense", id, before, expense.getStore());
        }

        expense.setExpenseDate(LocalDate.parse(request.getExpenseDate()));
        expense.setCategory(category);
        expense.setDescription(request.getDescription().trim());
        expense.setAmount(request.getAmount());
        expense.setPaymentMethod(request.getPaymentMethod() != null ? request.getPaymentMethod() : "CASH");
        expense.setReference(request.getReference());
        expense.setNote(request.getNote());
        Expense saved = expenseRepository.save(expense);
        audit(actor, "EXPENSE_UPDATE", saved, beforeSnapshot, snapshot(saved));
        return withWarnings(toResponse(saved));
    }

    @Transactional
    public ExpenseDtos.ExpenseResponse approve(Long id) {
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElseThrow();
        Expense expense = expenseRepository.findById(id)
                .orElseThrow(() -> new ApiException("Expense not found"));
        if (financeStores != null) {
            financeStores.authorizeRow(expense.getStore() == null ? null : expense.getStore().getId(), "expense " + id);
        }
        if ("APPROVED".equals(expense.getStatus())) {
            return toResponse(expense);
        }
        Object before = snapshot(expense);
        expense.setStatus("APPROVED");
        expense.setApprovedBy(actor);
        expense.setApprovedAt(Instant.now());
        Expense saved = expenseRepository.save(expense);
        audit(actor, "EXPENSE_APPROVE", saved, before, snapshot(saved));
        return toResponse(saved);
    }

    @Transactional
    public ExpenseDtos.ExpenseResponse revertToDraft(Long id) {
        Expense expense = expenseRepository.findById(id)
                .orElseThrow(() -> new ApiException("Expense not found"));
        throw new ApiException("Draft expenses are disabled. Use edit or delete instead.");
    }

    @Transactional
    public void delete(Long id) {
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        Expense expense = expenseRepository.findById(id)
                .orElseThrow(() -> new ApiException("Expense not found"));
        if (financeStores != null) {
            financeStores.authorizeRow(expense.getStore() == null ? null : expense.getStore().getId(), "expense " + id);
        }
        Object before = snapshot(expense);
        expense.setActive(false);
        Expense saved = expenseRepository.save(expense);
        audit(actor, "EXPENSE_DELETE", saved, before, snapshot(saved));
    }

    @Transactional(readOnly = true)
    public ExpenseDtos.ExpenseSummary summary() {
        return summary(null);
    }

    /** Month totals of one store (the store sent, else the caller's own), the company-wide rows apart; every store together for an all-stores caller. */
    @Transactional(readOnly = true)
    public ExpenseDtos.ExpenseSummary summary(Long storeId) {
        YearMonth thisMonth = YearMonth.from(BusinessTime.today());
        YearMonth lastMonth = thisMonth.minusMonths(1);
        Long scope = financeStores == null ? null : financeStores.summaryStore(storeId, "expense summary");

        BigDecimal totalThisMonth;
        BigDecimal totalLastMonth;
        long countApproved;
        com.kaknnea.pos.dto.FinanceDtos.CompanyWideMonthTotals companyWide = null;
        if (scope == null) {
            totalThisMonth = expenseRepository.sumAmountByDateRange(thisMonth.atDay(1), thisMonth.atEndOfMonth());
            totalLastMonth = expenseRepository.sumAmountByDateRange(lastMonth.atDay(1), lastMonth.atEndOfMonth());
            countApproved = expenseRepository.countByStatus("APPROVED");
        } else {
            totalThisMonth = expenseRepository.sumAmountByDateRangeInStore(thisMonth.atDay(1), thisMonth.atEndOfMonth(), scope);
            totalLastMonth = expenseRepository.sumAmountByDateRangeInStore(lastMonth.atDay(1), lastMonth.atEndOfMonth(), scope);
            countApproved = expenseRepository.countByStatusInStore("APPROVED", scope);
            companyWide = new com.kaknnea.pos.dto.FinanceDtos.CompanyWideMonthTotals();
            companyWide.setTotalThisMonth(expenseRepository.sumAmountByDateRangeCompanyWide(thisMonth.atDay(1), thisMonth.atEndOfMonth()));
            companyWide.setTotalLastMonth(expenseRepository.sumAmountByDateRangeCompanyWide(lastMonth.atDay(1), lastMonth.atEndOfMonth()));
        }
        long countDraft = 0;

        // this month's totals per category, of the same store (or every store) as the month totals above
        java.util.Map<Long, BigDecimal> byCategoryTotals = new java.util.HashMap<>();
        for (Object[] row : scope == null ? expenseRepository.sumByCategory(thisMonth.atDay(1), thisMonth.atEndOfMonth())
                : expenseRepository.sumByCategoryInStore(thisMonth.atDay(1), thisMonth.atEndOfMonth(), scope)) {
            byCategoryTotals.put(((Number) row[0]).longValue(), (BigDecimal) row[1]);
        }
        List<ExpenseDtos.CategoryBreakdown> byCategory = categoryRepository.findAllByActiveOrderByNameEnAsc(true)
                .stream().map(cat -> {
                    ExpenseDtos.CategoryBreakdown bd = new ExpenseDtos.CategoryBreakdown();
                    bd.setCategoryId(cat.getId());
                    bd.setCategoryNameEn(cat.getNameEn());
                    bd.setCategoryNameKm(cat.getNameKm());
                    bd.setCategoryColor(cat.getColor());
                    bd.setTotal(byCategoryTotals.getOrDefault(cat.getId(), BigDecimal.ZERO));
                    return bd;
                }).collect(Collectors.toList());

        ExpenseDtos.ExpenseSummary summary = new ExpenseDtos.ExpenseSummary();
        summary.setTotalThisMonth(totalThisMonth);
        summary.setTotalLastMonth(totalLastMonth);
        summary.setCountDraft(countDraft);
        summary.setCountApproved(countApproved);
        summary.setByCategory(byCategory);
        if (scope != null) {
            summary.setStoreId(scope);
            summary.setStoreName(financeStores.storeName(scope));
            summary.setCompanyWide(companyWide);
        }
        return summary;
    }

    // ── Mappers ───────────────────────────────────────────────────────────────

    private ExpenseDtos.ExpenseCategoryResponse toCategoryResponse(ExpenseCategory cat) {
        ExpenseDtos.ExpenseCategoryResponse r = new ExpenseDtos.ExpenseCategoryResponse();
        r.setId(cat.getId());
        r.setNameEn(cat.getNameEn());
        r.setNameKm(cat.getNameKm());
        r.setColor(cat.getColor());
        r.setActive(cat.isActive());
        return r;
    }

    /**
     * Profit &amp; Loss already counts approved/paid employee claims, so the same money
     * typed again here would be expensed twice. There is no claim id on an expense, so the
     * only stable link is a reference the user typed on both. When one matches, warn;
     * never block - amount + date alone is not proof (two real expenses can share both).
     */
    private ExpenseDtos.ExpenseResponse withWarnings(ExpenseDtos.ExpenseResponse response) {
        String ref = response.getReference() == null ? "" : response.getReference().trim();
        if (!ref.isEmpty() && !employeeExpenseRepository.findAllByActiveTrueAndReferenceIgnoreCase(ref).isEmpty()) {
            response.getWarnings().add("Reference '" + ref + "' is already on an employee expense claim. "
                    + "Employee claims are counted in Profit & Loss; if this is the same payment it is now counted twice.");
        }
        return response;
    }

    private ExpenseDtos.ExpenseResponse toResponse(Expense e) {
        ExpenseDtos.ExpenseResponse r = new ExpenseDtos.ExpenseResponse();
        r.setId(e.getId());
        r.setExpenseNumber(e.getExpenseNumber());
        r.setExpenseDate(e.getExpenseDate() != null ? e.getExpenseDate().toString() : null);
        r.setCategoryId(e.getCategory() != null ? e.getCategory().getId() : null);
        r.setCategoryNameEn(e.getCategory() != null ? e.getCategory().getNameEn() : null);
        r.setCategoryNameKm(e.getCategory() != null ? e.getCategory().getNameKm() : null);
        r.setCategoryColor(e.getCategory() != null ? e.getCategory().getColor() : null);
        r.setDescription(e.getDescription());
        r.setAmount(e.getAmount());
        r.setPaymentMethod(e.getPaymentMethod());
        r.setReference(e.getReference());
        r.setNote(e.getNote());
        r.setStatus(e.getStatus());
        r.setCreatedByName(e.getCreatedBy() != null ? e.getCreatedBy().getFullName() : null);
        r.setApprovedByName(e.getApprovedBy() != null ? e.getApprovedBy().getFullName() : null);
        r.setApprovedAt(e.getApprovedAt() != null ? e.getApprovedAt().toString() : null);
        r.setCreatedAt(e.getCreatedAt() != null ? e.getCreatedAt().toString() : null);
        r.setStoreId(e.getStore() == null ? null : e.getStore().getId());
        r.setStoreName(e.getStore() == null ? null : e.getStore().getName());
        r.setCompanyWide(e.getStore() == null);
        return r;
    }
}
