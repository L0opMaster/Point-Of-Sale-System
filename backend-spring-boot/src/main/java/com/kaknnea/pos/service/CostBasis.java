package com.kaknnea.pos.service;

import com.kaknnea.pos.exception.ApiException;
import java.util.Locale;

/**
 * Which supplier figure counts as the COST of supplier purchases in the profit
 * and purchase-cost reports. Only one is ever counted, so the same goods are
 * never costed twice (an order, then its receipt, then its bill).
 */
public enum CostBasis {
    /** What suppliers billed us (supplier invoices) — the default, and what the profit report always used. */
    BILLED,
    /** What actually arrived (goods receipts), whether or not it has been billed yet. */
    RECEIVED;

    /** Reads the request parameter; blank means the default ([BILLED]). */
    public static CostBasis parse(String value) {
        if (value == null || value.isBlank()) {
            return BILLED;
        }
        try {
            return valueOf(value.trim().toUpperCase(Locale.ROOT));
        } catch (IllegalArgumentException e) {
            throw new ApiException("costBasis must be BILLED or RECEIVED");
        }
    }
}
