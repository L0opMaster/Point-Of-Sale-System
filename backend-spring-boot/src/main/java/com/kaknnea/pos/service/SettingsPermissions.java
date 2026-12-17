package com.kaknnea.pos.service;

import com.kaknnea.pos.exception.ActionForbiddenException;
import java.util.List;

/**
 * The Settings rules that are decided in code (a field of a payload, the all-stores scope), not in a {@code @PreAuthorize}: the NEW
 * granular permission. A caller qualifies with ANY name in a list. Names are stored without the {@code PERM_} prefix; the controllers' guards list the same names
 * (annotations need literals). The OWNER role holds all of them.
 *
 * <p>Maintenance has its own permission, {@code SETTINGS_MAINTENANCE_RUN}.
 */
public final class SettingsPermissions {
    private SettingsPermissions() {}

    /** Changing the company defaults every store inherits; with the all-stores scope this is "Top Management". */
    public static final List<String> COMPANY_DEFAULTS_MANAGE = List.of("SETTINGS_COMPANY_DEFAULTS_MANAGE");
    /** The PIN and discount-reason requirements, and the discount presets. */
    public static final List<String> POS_SECURITY_MANAGE = List.of("SETTINGS_POS_SECURITY_MANAGE");
    /** The loyalty options inside the POS settings: the rewards permission of the Customers menu. */
    public static final List<String> REWARDS_MANAGE = List.of("CUSTOMERS_REWARDS_MANAGE");
    /** The approval limits (discount, cash out, refund) of the company or of a store. */
    public static final List<String> LIMITS_MANAGE = List.of("SETTINGS_LIMITS_MANAGE");
    /** An exchange rate. */
    public static final List<String> CURRENCY_RATE_MANAGE = List.of("SETTINGS_CURRENCIES_RATE_MANAGE");

    /** Refuses with 403 and the reason unless the caller holds ANY of {@code permissions}. */
    public static void require(List<String> permissions, String what) {
        if (!ShiftPermissions.callerHoldsAny(permissions)) {
            throw new ActionForbiddenException("You do not have permission to change " + what + ".");
        }
    }
}
