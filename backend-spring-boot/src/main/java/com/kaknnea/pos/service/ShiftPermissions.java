package com.kaknnea.pos.service;

import com.kaknnea.pos.util.RoleUtil;
import java.util.Collection;
import java.util.List;

/**
 * The Shifts &amp; Cash rules that are decided in code (not in a {@code @PreAuthorize}): the granular permission. A caller qualifies with ANY name
 * in a list. Names are stored without the {@code PERM_} prefix. The controllers' guards list the same names (annotations need literals).
 *
 * <p>No role name is consulted anywhere: "a manager" is whoever holds the permission.
 */
public final class ShiftPermissions {
    private ShiftPermissions() {}

    /** Approving (or sending back) a counted variance; a holder who closes with a big variance closes it without waiting for anyone. */
    public static final List<String> VARIANCE_APPROVE = List.of("SHIFTS_VARIANCE_APPROVE");
    /**
     * Closing ANOTHER cashier's shift, or a shift with tickets still in progress (a manager override), and - as before - acting on any cashier's
     * shift (its tickets, its register lock). A reports user reads shifts, never closes them.
     */
    public static final List<String> FORCE_CLOSE = List.of("SHIFTS_CURRENT_FORCE_CLOSE");
    /** Paying cash out above the store limit without approval; the same right approves someone else's. */
    public static final List<String> CASH_OUT_OVER_LIMIT = List.of("SHIFTS_CASH_OUT_OVER_LIMIT");
    /** Reading the X / Z report of a shift somebody else opened (everyone may read their own). */
    public static final List<String> REPORTS_VIEW_ALL = List.of("SHIFTS_REPORTS_VIEW_ALL");

    /** The manual cash events, one right each: in (cash in, paid in), out (cash out, paid out), open drawer (no sale). CASH_EVENT still opens all three (it is not purged yet). */
    public static final List<String> CASH_IN = List.of("SHIFTS_CASH_IN", "CASH_EVENT");
    public static final List<String> CASH_OUT = List.of("SHIFTS_CASH_OUT", "CASH_EVENT");
    public static final List<String> CASH_OPEN_DRAWER = List.of("SHIFTS_CASH_OPEN_DRAWER", "CASH_EVENT");

    /** True when the signed-in caller holds ANY of [permissions]. The OWNER role holds all of them (its permission rows are explicit). */
    public static boolean callerHoldsAny(Collection<String> permissions) {
        for (String permission : permissions) {
            if (RoleUtil.hasAuthority("PERM_" + permission)) {
                return true;
            }
        }
        return false;
    }

    /** True when [held] (a user's permission names, without the prefix) contains ANY of [required]. */
    public static boolean holdsAny(Collection<String> held, Collection<String> required) {
        for (String permission : required) {
            if (held.contains(permission)) {
                return true;
            }
        }
        return false;
    }
}
