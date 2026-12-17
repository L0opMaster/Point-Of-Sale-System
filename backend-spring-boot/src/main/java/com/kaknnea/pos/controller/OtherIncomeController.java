package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.OtherIncomeDtos;
import com.kaknnea.pos.service.OtherIncomeService;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/other-incomes")
@RequiredArgsConstructor
public class OtherIncomeController {
    private final OtherIncomeService service;

    // Each guard answers to its V197 granular permission.
    private static final String READ_ACCESS =
            "hasAnyAuthority('PERM_FINANCE_INCOME_VIEW')";
    private static final String CREATE_ACCESS =
            "hasAnyAuthority('PERM_FINANCE_INCOME_CREATE')";
    private static final String EDIT_ACCESS =
            "hasAnyAuthority('PERM_FINANCE_INCOME_EDIT')";
    private static final String DELETE_ACCESS =
            "hasAnyAuthority('PERM_FINANCE_INCOME_DELETE')";
    private static final String APPROVE_ACCESS =
            "hasAnyAuthority('PERM_FINANCE_INCOME_APPROVE')";

    @GetMapping
    @PreAuthorize(READ_ACCESS)
    public List<OtherIncomeDtos.IncomeResponse> list(
            @RequestParam(required = false) String from,
            @RequestParam(required = false) String to,
            @RequestParam(required = false) Long categoryId,
            @RequestParam(required = false) String status,
            @RequestParam(required = false) Long storeId) {
        return service.list(from, to, categoryId, status, storeId);
    }

    @GetMapping("/summary")
    @PreAuthorize(READ_ACCESS)
    public OtherIncomeDtos.Summary summary(@RequestParam(required = false) Long storeId) {
        return service.summary(storeId);
    }

    @PostMapping
    @PreAuthorize(CREATE_ACCESS)
    public OtherIncomeDtos.IncomeResponse create(@Valid @RequestBody OtherIncomeDtos.IncomeRequest request) {
        return service.create(request);
    }

    @PutMapping("/{id}")
    @PreAuthorize(EDIT_ACCESS)
    public OtherIncomeDtos.IncomeResponse update(@PathVariable Long id, @Valid @RequestBody OtherIncomeDtos.IncomeRequest request) {
        return service.update(id, request);
    }

    @PostMapping("/{id}/approve")
    @PreAuthorize(APPROVE_ACCESS)
    public OtherIncomeDtos.IncomeResponse approve(@PathVariable Long id) {
        return service.approve(id);
    }

    @PostMapping("/{id}/revert")
    @PreAuthorize(APPROVE_ACCESS)
    public OtherIncomeDtos.IncomeResponse revert(@PathVariable Long id) {
        return service.revertToDraft(id);
    }

    @DeleteMapping("/{id}")
    @PreAuthorize(DELETE_ACCESS)
    public void delete(@PathVariable Long id) {
        service.delete(id);
    }
}
