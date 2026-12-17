package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.EmployeeExpense;
import com.kaknnea.pos.domain.Expense;
import com.kaknnea.pos.domain.ExpenseCategory;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.ExpenseDtos;
import com.kaknnea.pos.repository.EmployeeExpenseRepository;
import com.kaknnea.pos.repository.ExpenseCategoryRepository;
import com.kaknnea.pos.repository.ExpenseRepository;
import com.kaknnea.pos.repository.UserRepository;
import java.math.BigDecimal;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;

/**
 * An employee claim is already an operating expense in Profit &amp; Loss, so entering the same payment
 * again as an ordinary expense counts it twice. Neither table carries the other's id, so the only
 * stable link is a reference typed on both: that warns. Same amount and date never does - two real
 * expenses can share both - and nothing is ever blocked.
 */
class ExpenseClaimWarningTest {

    ExpenseRepository expenses = mock(ExpenseRepository.class);
    ExpenseCategoryRepository categories = mock(ExpenseCategoryRepository.class);
    UserRepository users = mock(UserRepository.class);
    EmployeeExpenseRepository claims = mock(EmployeeExpenseRepository.class);
    ExpenseService service;

    @BeforeEach
    void setUp() {
        service = new ExpenseService(expenses, categories, users, claims);
        SecurityContextHolder.getContext().setAuthentication(new UsernamePasswordAuthenticationToken("a@kaknnea.local", "x", List.of()));
        when(users.findByEmail(anyString())).thenReturn(Optional.of(new User()));
        ExpenseCategory category = new ExpenseCategory();
        category.setId(1L);
        when(categories.findById(1L)).thenReturn(Optional.of(category));
        when(expenses.save(any(Expense.class))).thenAnswer(inv -> {
            Expense e = inv.getArgument(0);
            if (e.getId() == null) {
                e.setId(7L);
            }
            return e;
        });
    }

    private ExpenseDtos.ExpenseRequest request(String reference) {
        ExpenseDtos.ExpenseRequest r = new ExpenseDtos.ExpenseRequest();
        r.setExpenseDate("2026-10-01");
        r.setCategoryId(1L);
        r.setDescription("Taxi");
        r.setAmount(new BigDecimal("5000"));
        r.setReference(reference);
        return r;
    }

    @Test
    void aReferenceAlreadyOnAnEmployeeClaimWarnsButStillSaves() {
        when(claims.findAllByActiveTrueAndReferenceIgnoreCase("RCPT-9")).thenReturn(List.of(new EmployeeExpense()));

        var response = service.create(request("RCPT-9"));

        assertEquals(1, response.getWarnings().size());
        assertTrue(response.getWarnings().get(0).contains("RCPT-9"));
        verify(expenses, org.mockito.Mockito.atLeastOnce()).save(any(Expense.class));
    }

    @Test
    void aSameAmountSameDateExpenseWithoutAReferenceMatchIsNotFlagged() {
        EmployeeExpense claim = new EmployeeExpense(); // 5,000 on the same day, different reference
        claim.setAmount(new BigDecimal("5000"));
        when(claims.findAllByActiveTrue(any())).thenReturn(List.of(claim));

        var response = service.create(request("OTHER-1"));

        assertTrue(response.getWarnings().isEmpty());
    }

    @Test
    void anExpenseWithNoReferenceNeverLooksAnythingUp() {
        var response = service.create(request(null));

        assertTrue(response.getWarnings().isEmpty());
        verify(claims, never()).findAllByActiveTrueAndReferenceIgnoreCase(anyString());
    }
}
