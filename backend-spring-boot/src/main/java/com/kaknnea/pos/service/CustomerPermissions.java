package com.kaknnea.pos.service;

import com.kaknnea.pos.exception.ActionForbiddenException;
import java.util.List;

/**
 * The Customers & Loyalty rules that are decided in code (a field of a payload): the granular permission. A caller qualifies with ANY name in a list. Names are stored without the {@code PERM_} prefix; the controllers' guards list the same
 * names (annotations need literals). The OWNER role holds all of them.
 */
public final class CustomerPermissions {
    private CustomerPermissions() {}

    /** Setting or changing a customer's credit limit (0 means unlimited credit, so this is the right that lifts a limit). */
    public static final List<String> CREDIT_LIMIT_MANAGE = List.of("CUSTOMERS_CREDIT_LIMIT_MANAGE");
    /** Putting a customer on credit hold, or releasing the hold. */
    public static final List<String> CREDIT_HOLD_MANAGE = List.of("CUSTOMERS_CREDIT_HOLD_MANAGE");

    /** Refuses with 403 and the reason unless the caller holds ANY of {@code permissions}. */
    public static void require(List<String> permissions, String what) {
        if (!ShiftPermissions.callerHoldsAny(permissions)) {
            throw new ActionForbiddenException("You do not have permission to change " + what + ".");
        }
    }
}
