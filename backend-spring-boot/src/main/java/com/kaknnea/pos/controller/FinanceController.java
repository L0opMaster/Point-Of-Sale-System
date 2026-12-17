package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.FinanceDtos;
import com.kaknnea.pos.service.FinanceService;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@RestController
@RequestMapping("/api/finance")
public class FinanceController {
    private final FinanceService financeService;

    public FinanceController(FinanceService financeService) {
        this.financeService = financeService;
    }

    @GetMapping("/ap-summary")
    @PreAuthorize("hasAnyAuthority('PERM_FINANCE_PAYABLES_VIEW', 'PERM_REPORTS_FINANCE_VIEW')")
    public FinanceDtos.PayablesSummaryResponse payablesSummary(@RequestParam(required = false) Long storeId) {
        return financeService.payablesSummary(storeId);
    }

    @GetMapping("/ar-summary")
    @PreAuthorize("hasAnyAuthority('PERM_CUSTOMERS_CREDIT_VIEW', 'PERM_REPORTS_FINANCE_VIEW')")
    public FinanceDtos.ReceivablesSummaryResponse receivablesSummary(@RequestParam(required = false) Long storeId) {
        return financeService.receivablesSummary(storeId);
    }

    @GetMapping("/ap-ledger")
    @PreAuthorize("hasAnyAuthority('PERM_FINANCE_PAYABLES_VIEW', 'PERM_REPORTS_FINANCE_VIEW')")
    public List<FinanceDtos.ApLedgerEntry> apLedger(@RequestParam(defaultValue = "500") int limit, @RequestParam(required = false) Long storeId) {
        return financeService.apLedger(limit, storeId);
    }
}
