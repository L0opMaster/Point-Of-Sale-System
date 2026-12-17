package com.kaknnea.pos.util;

import com.kaknnea.pos.domain.CustomerAdjustment;
import com.kaknnea.pos.domain.DiningSession;
import com.kaknnea.pos.domain.GoodsReceipt;
import com.kaknnea.pos.domain.Payment;
import com.kaknnea.pos.domain.PurchaseOrder;
import com.kaknnea.pos.domain.Sale;

import java.math.BigDecimal;
import java.util.LinkedHashSet;
import java.util.Locale;
import java.util.Set;

public final class DocumentNumberUtil {
    private static final int DEFAULT_WIDTH = 5;

    private DocumentNumberUtil() {}

    /**
     * Returns the current year as a four-digit string (e.g., "2026").
     */
    private static String currentYear() {
        return String.valueOf(java.time.Year.now(clock).getValue());
    }

    /** The year a number shows: the year of the document's creation day in the shop's time zone; today's year only for a document with no creation date yet. */
    private static String yearOf(java.time.Instant createdAt) {
        return createdAt == null ? currentYear() : String.valueOf(createdAt.atZone(BusinessTime.ZONE).getYear());
    }

    private static String yearOf(java.time.LocalDateTime createdAt) {
        return createdAt == null ? currentYear() : String.valueOf(createdAt.getYear());
    }

    /** The clock behind "now" (the year of a document that has no creation date yet). */
    private static volatile java.time.Clock clock = java.time.Clock.systemDefaultZone();

    /** Tests only: sets the clock {@link #format} falls back on; null restores the system clock. */
    public static void useClockForTests(java.time.Clock testClock) {
        clock = testClock == null ? java.time.Clock.systemDefaultZone() : testClock;
    }

    public static String saleNumber(Sale sale) {
        if (sale == null) {
            return null;
        }
        return normalizeGeneratedNumber(sale.getSaleNumber(), "INV", sale.getId(), Set.of("INV", "SALE"), yearOf(sale.getCreatedAt()));
    }

    public static String saleReceiptNumber(Sale sale) {
        if (sale == null) {
            return null;
        }
        return normalizeGeneratedNumber(sale.getSaleNumber(), "SR", sale.getId(), Set.of("INV", "SALE", "SR"), yearOf(sale.getCreatedAt()));
    }

    /**
     * The number a sale is shown under on screens and reports: SR-… for a
     * fully paid (or refunded/voided) receipt sale, INV-… otherwise. One rule
     * for the Receipts screen and the reports, so the same sale never carries
     * two different numbers.
     */
    public static String displaySaleNumber(Sale sale) {
        return isSaleReceiptSale(sale) ? saleReceiptNumber(sale) : saleNumber(sale);
    }

    public static boolean isSaleReceiptSale(Sale sale) {
        if (sale == null) {
            return false;
        }
        String status = sale.getStatus() == null ? "" : sale.getStatus().toUpperCase(Locale.ROOT);
        String terms = sale.getPaymentTerms() == null ? "" : sale.getPaymentTerms().toUpperCase(Locale.ROOT);
        boolean receiptSource = sale.getShift() != null || "CASH".equals(terms);
        if (!receiptSource || "CREDIT".equals(status) || "DRAFT".equals(status) || "HOLD".equals(status)) {
            return false;
        }
        if ("REFUNDED".equals(status) || "PARTIALLY_REFUNDED".equals(status) || "VOID".equals(status)) {
            return true;
        }
        BigDecimal paid = sale.getPaidAmount() == null ? BigDecimal.ZERO : sale.getPaidAmount();
        BigDecimal total = sale.getGrandTotal() == null ? BigDecimal.ZERO : sale.getGrandTotal();
        return paid.compareTo(BigDecimal.ZERO) > 0 && paid.compareTo(total) >= 0;
    }

    public static String heldTicketNumber(Sale sale) {
        if (sale == null) {
            return null;
        }
        return normalizeGeneratedNumber(sale.getSaleNumber(), "TKT", sale.getId(), Set.of("TKT", "TICKET"), yearOf(sale.getCreatedAt()));
    }

    public static String estimateNumber(Sale sale) {
        if (sale == null) {
            return null;
        }
        String raw = trimToNull(sale.getSaleNumber());
        if (raw != null && raw.toUpperCase(Locale.ROOT).startsWith("EST-")) {
            return raw;
        }
        return format("EST", sale.getId(), yearOf(sale.getCreatedAt()));
    }

    public static String paymentReference(Payment payment) {
        if (payment == null) {
            return null;
        }
        String raw = trimToNull(payment.getReferenceNumber());
        if (raw == null) {
            return format("PAY", payment.getId(), yearOf(payment.getCreatedAt()));
        }
        String normalized = raw.toUpperCase(Locale.ROOT);
        if (normalized.startsWith("PAY-") || normalized.startsWith("COLLECT-")) {
            return format("PAY", payment.getId(), yearOf(payment.getCreatedAt()));
        }
        return raw;
    }

    /** One receipt number per dining-session bill payment, keyed off the session's own id — same convention as every other document here. */
    public static String billNumber(DiningSession session) {
        if (session == null) {
            return null;
        }
        return format("BILL", session.getId(), yearOf(session.getCreatedAt()));
    }

    /**
     * The stable ticket number for a table's whole dining session — keyed
     * off the session's own id, so it stays the same across every order
     * (Sale) placed under it, from the first order until the session
     * closes. This is the number staff should see as "the ticket" (e.g.
     * TK-2026-00007), distinct from each individual order's own {@link
     * #heldTicketNumber(Sale)} (e.g. TKT-2026-00012) — a table with three
     * orders open has one ticketNumber and three held-ticket numbers.
     */
    public static String ticketNumber(DiningSession session) {
        if (session == null) {
            return null;
        }
        return format("TK", session.getId(), yearOf(session.getCreatedAt()));
    }

    /**
     * One receipt number for a combined multi-table payment — keyed off the
     * lowest id among the settled sessions. Safe to reuse as a stable
     * identifier: once a session is paid it's CLOSED forever (see
     * DiningSessionService), so that session's id can anchor at most one
     * combined bill number, ever.
     */
    public static String combinedBillNumber(Long anchorSessionId) {
        return format("CBILL", anchorSessionId);
    }

    /** The combined bill number of an anchor session created at {@code anchorCreatedAt}: it shows the year of that creation. */
    public static String combinedBillNumber(Long anchorSessionId, java.time.Instant anchorCreatedAt) {
        return format("CBILL", anchorSessionId, yearOf(anchorCreatedAt));
    }

    public static String purchaseOrderNumber(PurchaseOrder order) {
        if (order == null) {
            return null;
        }
        return normalizeGeneratedNumber(order.getReferenceNumber(), "PO", order.getId(), Set.of("PO"), yearOf(order.getCreatedAt()));
    }

    public static String goodsReceiptNumber(GoodsReceipt receipt) {
        if (receipt == null) {
            return null;
        }
        return normalizeGeneratedNumber(receipt.getReferenceNumber(), "GRN", receipt.getId(), Set.of("GRN"), yearOf(receipt.getCreatedAt()));
    }

    public static String adjustmentNumber(CustomerAdjustment adjustment) {
        if (adjustment == null) {
            return null;
        }
        return normalizeGeneratedNumber(adjustment.getReferenceNumber(), "ADJ", adjustment.getId(), Set.of("ADJ"), yearOf(adjustment.getCreatedAt()));
    }

    /**
     * Formats a document number with year prefix: PREFIX-YYYY-NNNNN
     * Example: INV-2026-00019
     */
    public static String format(String prefix, Long id) {
        return format(prefix, id, currentYear());
    }

    /** {@code year} is the year of the document's CREATION (see {@link #yearOf}); a number never takes the year of the day it is displayed. */
    public static String format(String prefix, Long id, String year) {
        if (id == null) {
            return null;
        }
        return prefix + "-" + year + "-" + String.format("%0" + DEFAULT_WIDTH + "d", id);
    }

    /** {@link #format(String, Long, String)} for a document created at {@code createdAt}. */
    public static String format(String prefix, Long id, java.time.Instant createdAt) {
        return format(prefix, id, yearOf(createdAt));
    }

    private static String normalizeGeneratedNumber(String rawValue, String targetPrefix, Long id, Set<String> legacyPrefixes, String year) {
        String raw = trimToNull(rawValue);
        if (raw == null) {
            return format(targetPrefix, id, year);
        }
        String normalized = raw.toUpperCase(Locale.ROOT);
        if (normalized.matches("\\d+")) {
            return format(targetPrefix, id != null ? id : Long.valueOf(normalized), year);
        }

        Set<String> allowedPrefixes = new LinkedHashSet<>(legacyPrefixes);
        allowedPrefixes.add(targetPrefix);
        for (String prefix : allowedPrefixes) {
            if (normalized.matches(prefix + "-\\d+")
                    || normalized.matches(prefix + "-\\d{4}-\\d+")) {
                return format(targetPrefix, id, year);
            }
        }

        return raw;
    }

    private static String trimToNull(String value) {
        if (value == null) {
            return null;
        }
        String trimmed = value.trim();
        return trimmed.isEmpty() ? null : trimmed;
    }
}
