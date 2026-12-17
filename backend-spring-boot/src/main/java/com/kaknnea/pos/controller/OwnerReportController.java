package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.ReportDtos;
import com.kaknnea.pos.util.BusinessTime;
import com.kaknnea.pos.service.ReportService;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;

import java.time.LocalDate;

@RestController
@RequestMapping("/api/owner")
public class OwnerReportController {
    private final ReportService reportService;

    public OwnerReportController(ReportService reportService) {
        this.reportService = reportService;
    }

    @GetMapping("/eod")
    @PreAuthorize("hasAuthority('PERM_OWNER_REPORT_VIEW')")
    public ReportDtos.EodReportResponse getEodReport(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date,
            @RequestParam(required = false) Long storeId) {
        return reportService.getEodReport(date, storeId);
    }

    @PostMapping("/eod/run")
    @PreAuthorize("hasAuthority('PERM_OWNER_REPORT_VIEW')")
    public ReportDtos.EodRunResponse runEodReport(
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date,
            @RequestParam(required = false) Long storeId,
            Authentication authentication) {
        LocalDate eodDate = date != null ? date : BusinessTime.today().minusDays(1);
        String processedBy = authentication.getName();
        return reportService.runEodReport(eodDate, processedBy, storeId);
    }

    @GetMapping("/aging-summary")
    @PreAuthorize("hasAuthority('PERM_OWNER_REPORT_VIEW')")
    public ReportDtos.EodReportResponse getAgingSummary(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date,
            @RequestParam(required = false) Long storeId) {
        return reportService.getEodReport(date, storeId);
    }

    @GetMapping("/customer-credit")
    @PreAuthorize("hasAuthority('PERM_OWNER_REPORT_VIEW')")
    public ReportDtos.EodReportResponse getCustomerCredit(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date,
            @RequestParam(required = false) Long storeId) {
        return reportService.getEodReport(date, storeId);
    }
}