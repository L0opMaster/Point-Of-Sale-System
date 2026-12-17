package com.kaknnea.pos.security;

import java.util.List;

/**
 * Permission groups that several guards share, so a "may read this" rule is written once.
 *
 * <p>The {@code ..._AUTHORITIES} strings are the same lists as quoted {@code PERM_} authorities, ready to be spliced into a
 * {@code hasAnyAuthority(...)} expression: an annotation needs a compile-time constant, which a {@code List} is not. A test keeps each pair in step.
 */
public final class AuthConstants {
    private AuthConstants() {}

    /** The Top Management scope: use and administer every store (V199). The OWNER and SYSTEM_ADMIN roles hold it; nobody is "global" by role name. */
    public static final String SYSTEM_GLOBAL_ACCESS = "SYSTEM_GLOBAL_ACCESS";
    public static final String PERM_SYSTEM_GLOBAL_ACCESS = "PERM_" + SYSTEM_GLOBAL_ACCESS;

    /** Back Office General Staff scope (V210): work in Back Office (reports, finance, purchasing, HR) without a bound POS register. */
    public static final String BACKOFFICE_ACCESS = "BACKOFFICE_ACCESS";
    public static final String PERM_BACKOFFICE_ACCESS = "PERM_" + BACKOFFICE_ACCESS;

    /**
     * Anyone who works at the register: the shared read of the till's catalogue, tables, stores, shift state and the like. These are the four
     * permissions V191 gave the till users, so a till user who can open the register can load what it needs.
     */
    public static final List<String> ANY_POS_REGISTER =
            List.of("POS_REGISTER_VIEW", "POS_REGISTER_SELL", "POS_REGISTER_PAY", "POS_REGISTER_PAY_LATER");
    public static final String ANY_POS_REGISTER_AUTHORITIES =
            "'PERM_POS_REGISTER_VIEW', 'PERM_POS_REGISTER_SELL', 'PERM_POS_REGISTER_PAY', 'PERM_POS_REGISTER_PAY_LATER'";

    /** Anyone who may open a report category: the shared read of what the report screens list (catalogue, payment methods, purchases...). */
    public static final List<String> ANY_REPORT_VIEW = List.of("REPORTS_SALES_VIEW", "REPORTS_STAFF_VIEW", "REPORTS_DAILY_VIEW", "REPORTS_TAXES_VIEW",
            "REPORTS_INVENTORY_VIEW", "REPORTS_FINANCE_VIEW", "REPORTS_PROFIT_VIEW", "REPORTS_AUDIT_VIEW");
    public static final String ANY_REPORT_VIEW_AUTHORITIES = "'PERM_REPORTS_SALES_VIEW', 'PERM_REPORTS_STAFF_VIEW', 'PERM_REPORTS_DAILY_VIEW', "
            + "'PERM_REPORTS_TAXES_VIEW', 'PERM_REPORTS_INVENTORY_VIEW', 'PERM_REPORTS_FINANCE_VIEW', 'PERM_REPORTS_PROFIT_VIEW', 'PERM_REPORTS_AUDIT_VIEW'";
}
