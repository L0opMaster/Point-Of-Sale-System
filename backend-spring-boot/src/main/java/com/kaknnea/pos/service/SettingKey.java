package com.kaknnea.pos.service;

/**
 * The settings that can differ per store. {@code key} is the API name and the bean property of {@code StoreSettings}; {@code companyProperty}
 * is the property of {@code BusinessSettings} holding the company value (null: the company has none - the store alone decides).
 */
public enum SettingKey {
    DISCOUNT_LIMIT_PERCENT("discountLimitPercent", Type.DECIMAL, "discountLimitPercent"),
    CASH_OUT_LIMIT("cashOutLimit", Type.DECIMAL, "cashOutLimit"),
    REFUND_APPROVAL_LIMIT("refundApprovalLimit", Type.DECIMAL, "refundApprovalLimit"),
    UNASSIGNED_TICKET_ALERT_HOURS("unassignedTicketAlertHours", Type.INT, "unassignedTicketAlertHours"),
    HELD_TICKET_STALE_TIMEOUT_MINUTES("heldTicketStaleTimeoutMinutes", Type.INT, "heldTicketStaleTimeoutMinutes"),
    REQUIRE_SHIFT_FOR_SALES("requireShiftForSales", Type.BOOL, "requireShiftForSales"),
    DISPLAY_NAME("displayName", Type.TEXT, "businessName"),
    ADDRESS("address", Type.TEXT, "address"),
    PHONE("phone", Type.TEXT, "phone"),
    TAX_ID_LINE("taxIdLine", Type.TEXT, null),
    RECEIPT_FOOTER("receiptFooter", Type.TEXT, "receiptFooter"),
    /** Store-only: the prefix of the store's own document numbers; empty = the current format (see {@code DocumentNumberService}). */
    INVOICE_PREFIX("invoicePrefix", Type.TEXT, null),
    /** Store-only: the store's theme colour, "#RRGGBB"; empty = the app's default teal. */
    PRIMARY_COLOR("primaryColor", Type.TEXT, null);

    public enum Type { DECIMAL, INT, BOOL, TEXT }

    public final String key;
    public final Type type;
    public final String companyProperty;

    SettingKey(String key, Type type, String companyProperty) {
        this.key = key;
        this.type = type;
        this.companyProperty = companyProperty;
    }

    public static SettingKey of(String key) {
        for (SettingKey k : values()) {
            if (k.key.equals(key)) {
                return k;
            }
        }
        throw new com.kaknnea.pos.exception.ApiException("Unknown setting: " + key);
    }
}
