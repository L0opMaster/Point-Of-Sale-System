package com.kaknnea.pos.service;

import java.util.List;

/**
 * The Reports rules that are decided in code rather than in a {@code @PreAuthorize}: the permissions that let a caller reach a store-scoped report
 * (V196). Names are stored without the {@code PERM_} prefix; the controllers' guards list the same names (annotations need literals).
 *
 * <p>The store-scope interceptor ({@code ReportStoreScopeConfig}) resolves the caller's store only for a caller on this list. A permission that can
 * reach a scoped report endpoint but is missing here would run that report UNSCOPED (every store, or whatever {@code storeId} the caller sent), so
 * every permission a report guard accepts belongs here.
 */
public final class ReportPermissions {
    private ReportPermissions() {}

    /** The 8 report categories and 4 exports of V196. */
    public static final List<String> GRANULAR = List.of(
            "REPORTS_SALES_VIEW", "REPORTS_STAFF_VIEW", "REPORTS_DAILY_VIEW", "REPORTS_TAXES_VIEW", "REPORTS_INVENTORY_VIEW",
            "REPORTS_FINANCE_VIEW", "REPORTS_PROFIT_VIEW", "REPORTS_AUDIT_VIEW",
            "REPORTS_SALES_EXPORT", "REPORTS_DAILY_EXPORT", "REPORTS_INVENTORY_EXPORT", "REPORTS_PROFIT_EXPORT");

    /**
     * Whoever may reach a store-scoped report: any report permission, and {@code INV_SUMMARY_VIEW} (the stock-movement
     * and purchase-summary reports have always accepted it, and without it in this list those callers were never store-scoped).
     */
    public static final List<String> SCOPED_CALLERS;

    static {
        java.util.ArrayList<String> all = new java.util.ArrayList<>();
        all.addAll(GRANULAR);
        all.add("INV_SUMMARY_VIEW");
        SCOPED_CALLERS = List.copyOf(all);
    }

    /** True when the signed-in caller may reach a store-scoped report, and so must have the store filter applied. */
    public static boolean callerReachesScopedReports() {
        return ShiftPermissions.callerHoldsAny(SCOPED_CALLERS);
    }
}
