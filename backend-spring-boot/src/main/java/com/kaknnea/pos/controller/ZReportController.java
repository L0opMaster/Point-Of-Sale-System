package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.DailyCloseDtos;
import com.kaknnea.pos.dto.ZReportDtos;
import com.kaknnea.pos.service.StoreDailyCloseService;
import org.springframework.format.annotation.DateTimeFormat;
import com.kaknnea.pos.service.ZReportService;
import java.util.List;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

/**
 * The Z Report: read only. A finalized report is created by closing the shift and can never be updated or deleted,
 * so there is intentionally no PUT, POST or DELETE here.
 */
@RestController
@RequestMapping("/api/shifts")
public class ZReportController {
    // Granular permissions (V193) only. WHICH shifts a caller may read is decided in ZReportService (their own, or all with SHIFTS_REPORTS_VIEW_ALL).
    private static final String VIEW = "hasAnyAuthority('PERM_SHIFTS_ZREPORT_VIEW')";
    private static final String DAILY_CLOSE = "hasAnyAuthority('PERM_SHIFTS_ZREPORT_DAILY_CLOSE')";

    private final ZReportService zReportService;
    private final StoreDailyCloseService dailyCloseService;

    public ZReportController(ZReportService zReportService, StoreDailyCloseService dailyCloseService) {
        this.zReportService = zReportService;
        this.dailyCloseService = dailyCloseService;
    }

    /**
     * The store daily close (decision 38): all the store's Z Reports of one business day added up. {@code storeId} optional (see the service).
     */
    @GetMapping("/daily-close")
    @PreAuthorize(DAILY_CLOSE)
    public DailyCloseDtos.DailyClose dailyClose(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) java.time.LocalDate date,
            @RequestParam(required = false) Long storeId) {
        return dailyCloseService.dailyClose(date, storeId);
    }

    /** The stored snapshot, never a recalculation; the service checks that the caller may read this shift's report. */
    @GetMapping("/{id}/z-report")
    @PreAuthorize(VIEW)
    public ZReportDtos.ZReportSnapshot get(@PathVariable Long id) {
        return zReportService.read(id);
    }

    /**
     * The finalized shifts the caller may open as a Z Report (a cashier: their own; a manager, owner, admin, shift
     * manager or SHIFTS_REPORTS_VIEW_ALL holder: any). Read only; it lists stored reports and creates nothing. It is a separate
     * route from {@code /history} on purpose, so Shift Management's own list keeps its stricter permission.
     */
    @GetMapping("/z-report/history")
    @PreAuthorize(VIEW)
    public List<ZReportDtos.ZReportListItem> history(@RequestParam(defaultValue = "100") int limit, @RequestParam(required = false) Long storeId) {
        return zReportService.listAvailable(limit, storeId);
    }
}
