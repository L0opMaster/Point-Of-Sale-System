package com.kaknnea.pos.dto;

import lombok.Data;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;

/**
 * The X Report: a read-only financial snapshot of ONE shift on ONE register. Every figure is calculated by the
 * server; the POS only displays them.
 *
 * <p>Sign convention: every cash-drawer and refund figure is SIGNED as the cash ledger stores it - money leaving
 * the drawer or the business is negative - so {@code openingCash + cashSales + cashRepayments + cashRefunds +
 * cashIn + paidIn + cashOut + paidOut == expectedCash} holds exactly.
 */
public class XReportDtos {

    @Data
    public static class XReportResponse {
        private Instant generatedAt;
        /** Always true: requesting this report changes nothing. */
        private boolean readOnly = true;
        /** True while the shift is the register's active one (OPEN / PENDING_APPROVAL); false for a CLOSED shift. */
        private boolean activeShift;
        private ShiftInfo shift;
        private SalesSection sales;
        private PaymentsSection payments;
        private RefundsSection refunds;
        private RepaymentsSection repayments;
        private CashDrawerSection cashDrawer;
    }

    @Data
    public static class ShiftInfo {
        private Long shiftId;
        private String status;
        private Long storeId;
        private String storeName;
        private Long registerId;
        private String registerCode;
        private String registerName;
        private Long openedById;
        private String openedBy;
        private Instant openedAt;
        private String closedBy;
        private Instant closedAt;
    }

    /**
     * Sales ACTIVITY of the shift: orders whose {@code Sale.shift} is this shift (where the order was created), in
     * status PAID, CREDIT, REFUNDED or PARTIALLY_REFUNDED, using the values frozen on each sale:
     * {@code grossSales = sum(subtotal)}, {@code discounts = sum(discountAmount)}, {@code tax = sum(taxAmount)},
     * {@code netSales = sum(grandTotal)}, and {@code subtotal - discount + tax = grandTotal} per sale. This is NOT
     * money received - see {@link PaymentsSection}. A refund never removes the sale from this section; it shows
     * under {@link RefundsSection}.
     */
    @Data
    public static class SalesSection {
        private long salesCount;
        private BigDecimal grossSales = BigDecimal.ZERO;
        private BigDecimal discounts = BigDecimal.ZERO;
        private BigDecimal tax = BigDecimal.ZERO;
        private BigDecimal netSales = BigDecimal.ZERO;
        /** Part of salesCount/netSales that was sold on credit (status CREDIT): activity, not cash received. */
        private long creditSalesCount;
        private BigDecimal creditSales = BigDecimal.ZERO;
        /** Sales in this section that have since been (partly) refunded. */
        private long refundedSalesCount;
        /** Credit-sale returns already deducted from those sales' grandTotal (stored as creditReturnAmount). */
        private BigDecimal creditReturns = BigDecimal.ZERO;
    }

    /** Money RECEIVED by the shift (Payment.shift = the receiving shift), excluding credit repayments. */
    @Data
    public static class PaymentsSection {
        /** Cash kept in the drawer (the ledger's SALE_CASH, i.e. tendered cash minus change given back). */
        private BigDecimal cash = BigDecimal.ZERO;
        private BigDecimal nonCash = BigDecimal.ZERO;
        private BigDecimal total = BigDecimal.ZERO;
        private List<MethodTotal> byMethod = List.of();
    }

    /** Refunds paid out by the shift (negative), by the refund's own method, not the original sale's. */
    @Data
    public static class RefundsSection {
        private BigDecimal cashRefunds = BigDecimal.ZERO;
        private BigDecimal nonCashRefunds = BigDecimal.ZERO;
        private BigDecimal totalRefunds = BigDecimal.ZERO;
        private List<MethodTotal> byMethod = List.of();
    }

    /** Credit repayments received by the shift - reported apart from sale payments, never in both. */
    @Data
    public static class RepaymentsSection {
        private BigDecimal cashRepayments = BigDecimal.ZERO;
        private BigDecimal nonCashRepayments = BigDecimal.ZERO;
        private BigDecimal totalRepayments = BigDecimal.ZERO;
        private List<MethodTotal> byMethod = List.of();
    }

    @Data
    public static class CashDrawerSection {
        private BigDecimal openingCash = BigDecimal.ZERO;
        private BigDecimal cashSales = BigDecimal.ZERO;
        private BigDecimal cashRepayments = BigDecimal.ZERO;
        private BigDecimal cashRefunds = BigDecimal.ZERO;
        private BigDecimal cashIn = BigDecimal.ZERO;
        private BigDecimal paidIn = BigDecimal.ZERO;
        private BigDecimal cashOut = BigDecimal.ZERO;
        private BigDecimal paidOut = BigDecimal.ZERO;
        /** From ShiftCashService - the one expected-cash calculation. CLOSE_SHIFT is not part of it. */
        private BigDecimal expectedCash = BigDecimal.ZERO;
        /** Only once the shift has been counted: what the cashier counted and the variance stored at close. */
        private BigDecimal closingCash;
        private BigDecimal variance;
    }

    @Data
    public static class MethodTotal {
        private String method;
        private BigDecimal total = BigDecimal.ZERO;
        private long count;
    }
}
