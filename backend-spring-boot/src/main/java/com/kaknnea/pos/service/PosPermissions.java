package com.kaknnea.pos.service;

import java.util.List;

/**
 * The permissions behind each POS rule: the NEW granular permission first, then the legacy one it replaces. A caller (or an approver)
 * qualifies when they hold ANY name in a list, so a role that only holds the legacy permission keeps working. The names are stored
 * without the {@code PERM_} prefix. This is the single place the lists live: {@link PolicyGate} rules, {@link ApprovalService} approver
 * checks and the hand-written checks in {@link SaleService} all read them from here.
 */
public final class PosPermissions {
    private PosPermissions() {}

    /** A manual discount up to the store limit. */
    public static final List<String> DISCOUNT = List.of("POS_REGISTER_DISCOUNT", "DISCOUNT_APPLY");
    /** A discount above the limit without approval; the same right approves someone else's. */
    public static final List<String> DISCOUNT_OVER_LIMIT = List.of("POS_REGISTER_DISCOUNT_OVER_LIMIT", "DISCOUNT_OVER_LIMIT");
    /** A line sold at a price other than the catalog price; the same right approves someone else's. */
    public static final List<String> PRICE_OVERRIDE = List.of("POS_REGISTER_PRICE_OVERRIDE", "PRICE_OVERRIDE");
    /** Voiding a sale; the same right approves someone else's void. */
    public static final List<String> VOID = List.of("POS_RECEIPTS_VOID", "VOID_SALE");
    /** Restoring a voided sale; the same right approves someone else's restore. */
    public static final List<String> RESTORE = List.of("POS_RECEIPTS_RESTORE", "VOID_SALE");
    /** Refunding a sale (cash alone up to the store limit). */
    public static final List<String> REFUND = List.of("POS_RECEIPTS_REFUND", "POS_REFUND");
    /** Approving ANOTHER user's refund (above their limit, or not in cash). Today's POS_REFUND holders hold both. */
    public static final List<String> REFUND_APPROVE = List.of("POS_RECEIPTS_REFUND_APPROVE", "POS_REFUND");
    /** The receipts of every store and every cashier (others see their own store and their own sales). */
    public static final List<String> RECEIPTS_VIEW_ALL = List.of("POS_RECEIPTS_VIEW_ALL");
    /** Reprinting a receipt from any day (others: the current shift or business day only). */
    public static final List<String> RECEIPTS_REPRINT_ANY = List.of("POS_RECEIPTS_REPRINT_ANY");
    /** Paying cash out above the limit without approval (and approving another's): see {@link ShiftPermissions#CASH_OUT_OVER_LIMIT}. */
    public static final List<String> SHIFT_MANAGER = ShiftPermissions.CASH_OUT_OVER_LIMIT;
}
