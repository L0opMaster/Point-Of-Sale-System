package com.kaknnea.pos.dto;

import lombok.Data;

import java.math.BigDecimal;
import java.util.List;

public class ReceiptDtos {
    @Data
    public static class ReceiptLine {
        private Long saleLineId;
        private String nameEn;
        private String nameKm;
        private BigDecimal qty;
        private String unitSymbol;
        private BigDecimal unitPrice;
        private BigDecimal modifierAmount;
        private BigDecimal lineTotal;
        private BigDecimal refundedQty;
        private String modifierSummary;
        /** The rate this line was actually taxed at (fraction; 0 = untaxed) and the tax charged on it — frozen with the sale, never re-derived from the product. */
        private double taxRate;
        private BigDecimal taxAmount;
    }

    /** Everything taxed at one rate on a receipt — one row of its tax summary. */
    @Data
    public static class TaxBreakdownRow {
        private double rate;
        private BigDecimal taxable;
        private BigDecimal tax;
    }

    @Data
    public static class ReceiptPayment {
        private String method;
        private BigDecimal amount;
    }

    @Data
    public static class ReceiptResponse {
        private String businessName;
        private String address;
        private String phone;
        private String website;
        private String currency;
        private String footer;
        /** The store's tax-id line (e.g. "VAT 123"), or null when it has none. */
        private String taxIdLine;
        private Long saleId;
        private String saleNumber;
        private Long shiftId;
        private Long storeId;
        private String createdAt;
        private String cashierName;
        private String storeName;
        private String customerName;
        private String customerPhone;
        private Long tableId;
        private String tableNumber;
        private String orderMode;
        private String deliveryRecipientName;
        private String deliveryPhone;
        private String deliveryAddress;
        private String deliveryLandmark;
        private String deliveryNote;
        private List<ReceiptLine> lines;
        private List<ReceiptPayment> payments;
        private BigDecimal subtotal;
        private BigDecimal taxAmount;
        /** Taxed lines grouped by their frozen rate, lowest first; empty when nothing was taxed. */
        private List<TaxBreakdownRow> taxBreakdown;
        private BigDecimal discountAmount;
        private BigDecimal deliveryCharge;
        private BigDecimal otherCharge;
        private BigDecimal total;
        private BigDecimal paidAmount;
        private BigDecimal changeAmount;
        private BigDecimal refundedAmount;
        private BigDecimal oldBalance;
        private BigDecimal totalBalance;
        private String status;
        /** True when this sale was voided (a completed sale voided by a full refund reads REFUNDED and is also marked voided). */
        private boolean voided;
        private String voidedAt;
        private String voidReason;
        /** Who voided it, and the manager who approved it (full name, else e-mail); the approver is null when the voider held VOID_SALE. */
        private String voidedBy;
        private String voidApprover;
        /** ISO-8601 instant this credit sale is due — null for a non-credit sale. */
        private String creditDueAt;
        /** ISO-8601 instant the credit agreement expires — null if unset/non-credit. */
        private String creditExpiresAt;
        /** OPEN|PARTIALLY_PAID|PAID|OVERDUE|EXPIRED|CANCELLED — null for a non-credit sale. */
        private String creditStatus;
        /** total - paidAmount for THIS sale (not the customer's whole account balance). */
        private BigDecimal remainingBalance;
        private String qrImageData;
        private String logoUrl;

        /** KHR-per-USD rate that was in effect when this sale was created. */
        private BigDecimal exchangeRateKhr;

        // ── Customer loyalty (see LoyaltyService) ──
        private String redeemedRewardName;
        private int pointsRedeemed;
        /** Points earned by this specific sale — 0 if unpaid or no customer attached. */
        private int pointsEarned;
        /** The customer's points balance right after this sale — null if no customer is attached. */
        private Integer customerLoyaltyPoints;
    }
}
