package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.XReportDtos;
import com.kaknnea.pos.service.XReportService;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

/** Read-only X Report endpoints. Nothing here writes anything. */
@RestController
@RequestMapping("/api/shifts")
public class XReportController {
    // Granular permissions (V193) only; the legacy fallbacks were purged.
    private static final String CURRENT = "hasAnyAuthority('PERM_SHIFTS_XREPORT_VIEW')";
    private static final String FOR_SHIFT = "hasAnyAuthority('PERM_SHIFTS_XREPORT_VIEW', 'PERM_SHIFTS_REPORTS_VIEW_ALL')";

    private final XReportService xReportService;

    public XReportController(XReportService xReportService) {
        this.xReportService = xReportService;
    }

    /** The calling device's / register's active shift - the client never has to know a shift id. */
    @GetMapping("/x-report/current")
    @PreAuthorize(CURRENT)
    public XReportDtos.XReportResponse current() {
        return xReportService.current();
    }

    /** A named shift (current or historical); the service checks that the caller may read it. */
    @GetMapping("/{id}/x-report")
    @PreAuthorize(FOR_SHIFT)
    public XReportDtos.XReportResponse forShift(@PathVariable Long id,
            @RequestParam(required = false) Long registerId) {
        return xReportService.forShift(id, registerId);
    }
}
