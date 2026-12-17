package com.kaknnea.pos.dto;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotNull;
import lombok.Data;

import java.math.BigDecimal;
import java.util.List;

public class SaleDtos {
    @Data
    public static class SaleLineRequest {
        @NotNull
        private Long productId;
        @NotNull
        private BigDecimal quantity;
        private BigDecimal unitPrice; // nullable — server resolves from price list when omitted
        private BigDecimal lineDiscount = BigDecimal.ZERO;
        private String note;
        private String modifierSummary;
        private String modifierData;
    }

    @Data
    public static class SaleCreateRequest {
        private Long storeId;
        private Long customerId;
        private Long tableId;
        private Long heldTicketId;
        private String terminalId;
        private String idempotencyKey;
        private String displayName;
        private String note;
        private String orderDate;
        private String deliveryDate;
        private String paymentTerms;
        private BigDecimal deliveryCharge = BigDecimal.ZERO;
        private BigDecimal otherCharge = BigDecimal.ZERO;
        private BigDecimal depositAmount = BigDecimal.ZERO;
        private BigDecimal invoiceDiscount = BigDecimal.ZERO;
        /** One-time manager approval tokens (POST /api/approvals) covering a discount over the limit and/or a price override on this sale. */
        private List<String> approvalTokens;
        /** Human-readable label for {@link #invoiceDiscount} — e.g. a named catalog Discount's nameEn — recorded on the SaleDiscount audit row. Null for a manually-typed amount. See SaleService#persistInvoiceDiscount. */
        private String discountReason;
        /** Null clears any previously-applied reward. See LoyaltyService#applyReward. */
        private Long redeemedRewardId;
        private double taxRate = 0.0;
        private String clientRef;
        private String orderMode;
        private String deliveryRecipientName;
        private String deliveryPhone;
        private String deliveryAddress;
        private String deliveryLandmark;
        private String deliveryNote;
        private String estimateExpiryDate; // for estimate/quotation creation
        @Valid
        @NotNull
        private List<SaleLineRequest> lines;
    }

    @Data
    public static class SaleResponse {
        private Long id;
        private String invoiceNumber;
        /** The shared dining-session "Pay Bill" number this Sale was settled under, if any — see {@link com.kaknnea.pos.domain.Sale#getBillNumber()}. */
        private String billNumber;
        /** The shared combined multi-table "Pay Bill" number this Sale was settled under, if any — see {@link com.kaknnea.pos.domain.Sale#getCombinedBillNumber()}. */
        private String combinedBillNumber;
        private String status;
        private String currency;
        private String displayName;
        private BigDecimal subtotal;
        private BigDecimal discountAmount;
        /** Blended effective rate (tax / taxable) — display only; each line carries the rate it was actually taxed at. */
        private double taxRate;
        private BigDecimal taxAmount;
        /** Legacy — superseded by {@link #taxMode}; kept true iff taxMode != "NONE". */
        private boolean globalTaxEnabled;
        /** Which Tax Mode this sale was priced under: "NONE", "PER_ITEM" or "GLOBAL" — frozen with the sale. */
        private String taxMode;
        private BigDecimal grandTotal;
        private BigDecimal paidAmount;
        private Long redeemedRewardId;
        private String redeemedRewardName;
        private int pointsRedeemed;
        /** Points earned by this specific sale — only meaningful once the sale is PAID; 0 before then. Set by SaleService#pay for the receipt. */
        private int pointsEarned;
        /** The customer's points balance right after this sale settled — null if no customer is attached. */
        private Integer customerLoyaltyPoints;
        private BigDecimal deliveryCharge;
        private BigDecimal otherCharge;
        private BigDecimal depositAmount;
        private String note;
        private String orderDate;
        private String deliveryDate;
        private String paymentTerms;
        private String creditDueAt;
        private String creditExpiresAt;
        private String creditStatus;
        private Long customerId;
        private String customerName;
        private Long tableId;
        private String tableNumber;
        private String cashierName;
        private Long shiftId;
        private String createdAt;
        private String endDate;
        private String orderMode;
        private String orderSource;
        // ── Order acceptance (customer/waiter order review) ──
        /** SUBMITTED, ACCEPTED, REJECTED, or null (never went through this flow). */
        private String acceptanceStatus;
        private String acceptedAt;
        private String acceptedByName;
        private String rejectedAt;
        private String rejectedByName;
        private String deliveryRecipientName;
        private String deliveryPhone;
        private String deliveryAddress;
        private String deliveryLandmark;
        private String deliveryNote;
        private List<SaleLineResponse> lines;
        private List<PaymentSummary> payments;
        // ── Estimate/Quotation fields ──
        private String estimateExpiryDate;
        private String estimateSentAt;
        private String estimateAcceptedAt;
        private String estimateDeclinedAt;
        private String estimateDeclineReason;
        private Long convertedFromEstimateId;
        private Boolean isEstimate;
        private String offlineReceiptRef;
        private String clientCreatedAt;
        private Boolean syncedFromOffline;
        private String offlineSyncWarning;
    }

    @Data
    public static class SaleLineResponse {
        private Long id;
        private Long productId;
        private String productNameEn;
        private String productNameKm;
        private BigDecimal quantity;
        private BigDecimal unitPrice;
        private BigDecimal lineDiscount;
        private BigDecimal lineTotal;
        /** Fraction (e.g. 0.08) — the rate actually applied to this line at sale time: 0 when the Global Tax switch or the item's own switch was off. Frozen with the sale. */
        private double taxRate;
        /** The item's own Taxable switch at sale time. */
        private boolean taxEnabled;
        /** {@code lineTotal} less this line's share of the invoice discount/reward — the amount {@link #taxRate} was applied to. */
        private BigDecimal taxableAmount;
        /** This line's tax; the sale's {@code taxAmount} is the sum of these. */
        private BigDecimal taxAmount;
        private String note;
        private String modifierSummary;
        private String modifierData;
        private String roundId;
    }

    @Data
    public static class PaymentRequest {
        @NotNull
        private String method;
        @NotNull
        private BigDecimal amount;
    }

    @Data
    public static class PayRequest {
        @Valid
        @NotNull
        private List<PaymentRequest> payments;

        /** One-time manager approval tokens (POST /api/approvals) for a reward/discount above the limit redeemed on this bill. */
        private List<String> approvalTokens;

        /**
         * Redeems this reward as part of settling a dining-session bill
         * (SaleService#payDiningSessionBill/#payCombinedDiningSessionBills)
         * — ignored by the plain single-sale {@code pay()}, which already
         * resolves redemption earlier, at create/update time (see
         * LoyaltyService#applyReward). Null clears/no-ops.
         */
        private Long redeemedRewardId;

        /**
         * The customer this whole bill is for. When present it is attached
         * to EVERY billable Sale in the bill, replacing whichever customer
         * each ticket already had (see SaleService#applyRewardAcrossBill) —
         * that is how the POS's "customer" button on a table's Pay Bill
         * screen overrides the tickets' own customers. Omit it to leave the
         * tickets as they are. Required alongside redeemedRewardId if none of
         * the billable Sales already has a customer attached. Ignored by the
         * plain single-sale {@code pay()}.
         */
        private Long customerId;

        /** Optional idempotency key (also accepted via Idempotency-Key HTTP header) to prevent duplicate split/partial payments on retry. */
        private String clientRef;
    }

    @Data
    public static class RefundLineRequest {
        @NotNull
        private Long saleLineId;
        @NotNull
        private BigDecimal quantity;
    }

    @Data
    public static class RefundRequest {
        private BigDecimal amount;
        @NotNull
        private String method;
        private String reason;
        private String managerEmail;
        private String managerPassword;
        private String approvalReason;
        /** One-time manager approval token (POST /api/approvals, action POS_REFUND) - an alternative to managerEmail/managerPassword, and the only way for a caller without the refund right. */
        private String approvalToken;
        private Boolean forceApproval = Boolean.FALSE;
        @Valid
        private List<RefundLineRequest> lines;
        /** Optional idempotency key (also accepted via Idempotency-Key HTTP header) to prevent duplicate refunds on retry. */
        private String clientRef;
    }

    /**
     * Reverses a mistaken cancellation of a held ticket — see {@code
     * SaleService#restore}. Requires a manager's own credentials (not the
     * logged-in cashier's), same step-up-approval shape as {@link
     * RefundRequest#managerEmail}/{@link RefundRequest#managerPassword} —
     * un-cancelling an order is sensitive the same way refunding one is.
     */
    @Data
    public static class RestoreRequest {
        /** Either managerEmail + managerPassword, or approvalToken (action RESTORE_SALE) - checked in SaleService. */
        private String managerEmail;
        private String managerPassword;
        private String approvalToken;
    }

    @Data
    public static class PaymentSummary {
        private Long id;
        private String method;
        private BigDecimal amount;
        private String status;
    }

    @Data
    public static class CreditRepaymentRequest {
        @NotNull
        private BigDecimal amount;
        @NotNull
        private String method;
        private String notes;
        /** Optional idempotency key (also accepted via Idempotency-Key HTTP header) to prevent duplicate credit repayments on retry. */
        private String clientRef;
    }

    /**
     * Optional body for POST /{id}/credit. All fields optional so a no-body
     * call keeps the legacy behavior (due date derived from
     * {@code paymentTerms}) — see SaleService.credit().
     */
    @Data
    public static class CreditRequest {
        private String dueDate; // ISO-8601 LocalDate, e.g. "2026-09-16"
        private String expiresAt; // ISO-8601 LocalDate, optional
        private String notes;
        /** Optional idempotency key (also accepted via Idempotency-Key HTTP header) for safe credit retries. */
        private String clientRef;
    }

    @Data
    public static class DeclineEstimateRequest {
        @NotNull
        private String reason;
    }
}
