package com.kaknnea.pos.domain;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.Setter;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;

@Entity
@Table(name = "sales")
@Getter
@Setter
public class Sale extends BaseEntity {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    // For restaurant/retail ticket workflows
    @Column(name = "display_name", length = 120)
    private String displayName;

    @Column(name = "comment", length = 255)
    private String comment;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "assigned_employee_id")
    private User assignedEmployee;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "predefined_ticket_id")
    private PredefinedTicket predefinedTicket;

    @Column(name = "sale_number", length = 50, unique = true)
    private String saleNumber;

    /**
     * Set only when this Sale was settled as part of a dining-session
     * "Pay Bill" (single or combined-table) — the printed bill number
     * (e.g. "BILL-2026-00001") shared by every Sale that bill covered, so
     * searching Receipts for it finds all of them together. Null for a
     * Sale paid on its own.
     */
    @Column(name = "bill_number", length = 50)
    private String billNumber;

    /**
     * Set when this Sale was settled — paid OR converted to credit — as
     * part of a COMBINED bill covering more than one table's session (see
     * SaleService#payCombinedDiningSessionBills/#creditCombinedDiningSessionBills)
     * — the printed combined bill number (e.g. "CBILL-2026-00048") shared
     * by every Sale across every table that bill covered, distinct from
     * each table's own {@link #billNumber}. Null for a Sale paid/credited
     * on its own or as part of a single-table bill.
     *
     * <p>Also doubles as the marker {@code LoyaltyService#earnOnCreditRepayment}
     * uses (via {@code SaleService#repayCreditSale}) to decide whether a
     * credit repayment against this Sale should earn loyalty points
     * incrementally — only a combined-bill credit sale does; a plain
     * single-table credit sale never earns points on repayment.
     */
    @Column(name = "combined_bill_number", length = 50)
    private String combinedBillNumber;

    @Column(name = "status", nullable = false, length = 20)
    private String status;

    // Added for HeldTicketService compatibility
    @Column(name = "terminal_id", length = 64)
    private String terminalId;

    @Column(name = "closed_reason", length = 255)
    private String closedReason;

    /**
     * Last time this ticket was actually touched by a hold/resume/edit —
     * distinct from {@link #getUpdatedAt()}, which every save on this
     * entity bumps (pay, void, restore, split/merge, ...) regardless of
     * whether it has anything to do with staleness. Only meaningful while
     * {@link #status} is {@code IN_PROGRESS}; the scheduled sweep in
     * HeldTicketService#autoReleaseIfStillStale compares it against the
     * configured timeout to recover a ticket whose resuming terminal
     * disappeared. Cleared (null) whenever the ticket leaves IN_PROGRESS
     * (manual or automatic release, re-hold, pay) so a later resume starts
     * counting fresh instead of inheriting a stale-looking leftover value.
     */
    @Column(name = "last_activity_at")
    private Instant lastActivityAt;

    @Column(name = "credit_term_days")
    private Integer creditTermDays;

    @Column(name = "order_date")
    private LocalDate orderDate;

    @Column(name = "delivery_date")
    private LocalDate deliveryDate;

    @Column(name = "payment_terms", length = 60)
    private String paymentTerms;

    @Column(name = "order_mode", length = 20)
    private String orderMode;

    /**
     * Where this order came from: "POS" (staff-entered), "CUSTOMER"
     * (customer QR self-order), or "WAITER" (reserved for the future
     * waiter-order app — nothing sets this yet). Existing rows are
     * backfilled to "POS" by V100; rows previously written as the old
     * "QR_SELF_ORDER" literal are renamed to "CUSTOMER" by V125 — nothing
     * else about the sale/held-ticket pipeline changes based on this field,
     * it's purely a badge/notification/acceptance-workflow signal for the
     * POS (see Sale.acceptanceStatus).
     */
    @Column(name = "order_source", nullable = false, length = 20)
    private String orderSource = "POS";

    @Column(name = "delivery_recipient_name", length = 150)
    private String deliveryRecipientName;

    @Column(name = "delivery_phone", length = 50)
    private String deliveryPhone;

    @Column(name = "delivery_address", length = 255)
    private String deliveryAddress;

    @Column(name = "delivery_landmark", length = 255)
    private String deliveryLandmark;

    @Column(name = "delivery_note", length = 500)
    private String deliveryNote;

    @Column(name = "delivery_charge", nullable = false, precision = 18, scale = 2)
    private BigDecimal deliveryCharge = BigDecimal.ZERO;

    @Column(name = "other_charge", nullable = false, precision = 18, scale = 2)
    private BigDecimal otherCharge = BigDecimal.ZERO;

    @Column(name = "deposit_amount", nullable = false, precision = 18, scale = 2)
    private BigDecimal depositAmount = BigDecimal.ZERO;

    public String getTerminalId() {
        return terminalId;
    }

    public void setTerminalId(String terminalId) {
        this.terminalId = terminalId;
    }

    public String getClosedReason() {
        return closedReason;
    }

    public void setClosedReason(String closedReason) {
        this.closedReason = closedReason;
    }

    public Integer getCreditTermDays() {
        return creditTermDays;
    }

    public void setCreditTermDays(Integer creditTermDays) {
        this.creditTermDays = creditTermDays;
    }

    @Column(name = "subtotal", nullable = false, precision = 18, scale = 2)
    private BigDecimal subtotal;

    @Column(name = "discount_amount", nullable = false, precision = 18, scale = 2)
    private BigDecimal discountAmount;

    /**
     * Cart-level "invoice" discount amount (already resolved to an absolute
     * amount — never a raw percent; see {@code CartState.discountAmount},
     * frontend) — set by the held-ticket Hold/re-hold path
     * ({@code HeldTicketService#upsert}) so it survives a hold/resume
     * cycle. {@code HeldTicketService#recalculateTotals} also copies this
     * value into {@link #discountAmount} (matching the convention
     * {@code SaleService#create}/{@code #update} already use for a
     * no-table/walk-in sale — see V133 migration for the historical-data
     * backfill this convention fix needed), so every report reading {@link
     * #discountAmount} sees the same number regardless of whether the
     * order went through a table/session or not.
     */
    @Column(name = "invoice_discount", nullable = false, precision = 18, scale = 2)
    private BigDecimal invoiceDiscount = BigDecimal.ZERO;

    /** Blended effective rate (tax / taxable) — display only; each line carries the rate it was actually taxed at. */
    @Column(name = "tax_rate", nullable = false)
    private double taxRate;

    @Column(name = "tax_amount", nullable = false, precision = 18, scale = 2)
    private BigDecimal taxAmount;

    /**
     * Legacy — superseded by {@link #taxMode}; kept computed-equivalent
     * ({@code taxMode != NONE}) so an old caller reading it still gets a
     * sensible answer, but nothing prices or displays a sale from it anymore.
     */
    @Column(name = "global_tax_enabled", nullable = false)
    private boolean globalTaxEnabled = true;

    /**
     * Which Tax Mode this sale was priced under — {@code "NONE"}, {@code
     * "PER_ITEM"} or {@code "GLOBAL"} (see {@code TaxCalculator.TaxMode}),
     * frozen at pricing time. Every line's own {@code taxRate}/{@code
     * taxAmount} already fully captures what was actually charged; this is
     * for a reader to see at a glance why (e.g. "every line the same rate"
     * could be either PER_ITEM coincidence or GLOBAL — this says which).
     */
    @Column(name = "tax_mode", nullable = false, length = 20)
    private String taxMode = "PER_ITEM";

    @Column(name = "grand_total", nullable = false, precision = 18, scale = 2)
    private BigDecimal grandTotal;

    @Column(name = "total_amount", nullable = false, precision = 18, scale = 2)
    private BigDecimal totalAmount;

    @Column(name = "paid_amount", nullable = false, precision = 18, scale = 2)
    private BigDecimal paidAmount;

    @Column(name = "change_amount", nullable = false, precision = 18, scale = 2)
    private BigDecimal changeAmount;

    @Column(name = "note", length = 255)
    private String note;

    @Column(name = "client_ref", length = 64, unique = true)
    private String clientRef;

    /**
     * Goods returned against a CREDIT sale (see V149): the returned value, tax included.
     * {@code grandTotal} is already reduced by it, so every grand-total-minus-paid balance
     * stays right; the original total is {@code grandTotal + creditReturnAmount}.
     */
    @Column(name = "credit_return_amount", nullable = false, precision = 18, scale = 2)
    private BigDecimal creditReturnAmount = BigDecimal.ZERO;

    /** The tax part of {@link #creditReturnAmount}. */
    @Column(name = "credit_return_tax", nullable = false, precision = 18, scale = 2)
    private BigDecimal creditReturnTax = BigDecimal.ZERO;

    /** Cash handed back because the customer had paid more than the reduced total. */
    @Column(name = "credit_return_cash", nullable = false, precision = 18, scale = 2)
    private BigDecimal creditReturnCash = BigDecimal.ZERO;

    @Column(name = "paid_at")
    private Instant paidAt;

    @Column(name = "voided_at")
    private Instant voidedAt;

    @Column(name = "void_reason", length = 500)
    private String voidReason;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "customer_id")
    private Customer customer;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "cashier_id")
    private User createdBy;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "shift_id")
    private Shift shift;

    /**
     * The store this sale / held ticket belongs to (V176). Set when the ticket is created (device -> register -> store first, else the
     * caller's own store, else the shift's store); NULL for a ticket nobody could place (see HeldTicketService), which owners and
     * managers see until it is assigned. Receipts of paid sales still derive their store from the shift as before.
     */
    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "store_id")
    private Store store;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "table_id")
    private RestaurantTable table;

    /**
     * The open dining session this order belongs to, if it was placed for a
     * table with an active session (see DiningSessionService). Null for
     * sales never attached to a table's session — e.g. retail/delivery/
     * takeaway, or a table sale created before this field existed. Multiple
     * Sales can share one dining session (Table 5's Order #101/#102/#103).
     */
    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "dining_session_id")
    private DiningSession diningSession;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "voided_by_id")
    private User voidedBy;

    /** The manager whose approval let the void through; null when the voider held VOID_SALE or needed no approval (V175). */
    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "void_approver_id")
    private User voidApprover;

    /**
     * Staff review of a customer/waiter-submitted order — orthogonal to
     * {@link #status} (still HOLD/etc. throughout), so accepting/rejecting
     * an order never affects table occupancy, the open-ticket list, or the
     * QR-round-append mechanism. SUBMITTED, ACCEPTED, or REJECTED; null for
     * a sale never submitted through that flow (e.g. a POS-created ticket).
     * See SaleService#accept/#reject.
     */
    @Column(name = "acceptance_status", length = 20)
    private String acceptanceStatus;

    @Column(name = "accepted_at")
    private Instant acceptedAt;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "accepted_by_id")
    private User acceptedBy;

    @Column(name = "rejected_at")
    private Instant rejectedAt;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "rejected_by_id")
    private User rejectedBy;

    @OneToMany(mappedBy = "sale", cascade = CascadeType.ALL, orphanRemoval = true)
    private List<SaleLine> lines = new ArrayList<>();

    @OneToMany(mappedBy = "sale", cascade = CascadeType.ALL, orphanRemoval = true)
    private List<Payment> payments = new ArrayList<>();

    @OneToMany(mappedBy = "sale", cascade = CascadeType.ALL, orphanRemoval = true)
    private List<SaleDiscount> discounts = new ArrayList<>();

    @Version
    private Long version;

    @Column(name = "credit_issued_at")
    private Instant creditIssuedAt;

    /**
     * The instant this ticket became a financially recognised sale: the moment it was fully paid (PAID) or the credit
     * was issued (CREDIT). {@code createdAt} is when the ticket was opened; this is when it became a sale, and it is the
     * date the Daily Report counts the sale on. NULL for tickets that are not sales (DRAFT, HOLD, IN_PROGRESS, VOID).
     *
     * <p>Set once and never moved: a later refund, repayment or edit leaves it alone (see {@link #markCompleted}).
     */
    @Column(name = "completed_at")
    private Instant completedAt;

    /** Records the completion instant the first time it is called; any later call (refund, repayment, edit) is a no-op. */
    public void markCompleted(Instant at) {
        if (this.completedAt == null && at != null) {
            this.completedAt = at;
        }
    }

    /**
     * Safety net for every flow that flips the status to PAID / CREDIT (cart payments, credit collection, estimate
     * conversion ...) without calling {@link #markCompleted} itself. It uses the business timestamps those flows already
     * stamped - credit_issued_at first (a repaid credit sale was completed when the credit was issued, not when it was
     * cleared), then paid_at - and only if neither exists falls back to this very save, which is the transition itself.
     * It never overwrites a value, so a refund can never change it.
     */
    @PrePersist
    @PreUpdate
    void stampCompletedAt() {
        if (completedAt != null || status == null) {
            return;
        }
        switch (status) {
            case "PAID", "CREDIT" ->
                completedAt = creditIssuedAt != null ? creditIssuedAt : (paidAt != null ? paidAt : Instant.now());
            case "REFUNDED", "PARTIALLY_REFUNDED" ->
                completedAt = creditIssuedAt != null ? creditIssuedAt
                        : (paidAt != null ? paidAt : (getCreatedAt() != null ? getCreatedAt() : Instant.now()));
            default -> { }
        }
    }

    public Instant getCreditIssuedAt() { return creditIssuedAt; }
    public void setCreditIssuedAt(Instant v) { this.creditIssuedAt = v; }

    /**
     * Guards against double stock deduction.
     * Set to true the first time applyStockForSale() runs for this sale.
     * Checked before every call so split-payment or pay+credit race cannot deduct stock twice.
     */
    @Column(name = "stock_applied", nullable = false)
    private boolean stockApplied = false;

    /** The reward redeemed on this sale, if any — set at hold/create/update time by LoyaltyService#applyReward. */
    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "redeemed_reward_id")
    private Reward redeemedReward;

    /** Points the redeemed reward cost, captured when applied so it survives a later price/cost change to the Reward itself. */
    @Column(name = "points_redeemed", nullable = false)
    private int pointsRedeemed = 0;

    /**
     * Guards against double-processing loyalty points, same convention as
     * {@link #stockApplied}. Set true the first time SaleService#pay
     * settles this sale's points (redeeming pointsRedeemed and/or earning
     * new points) — checked before every call so a split-payment or
     * pay+credit race cannot deduct/earn points twice.
     */
    @Column(name = "points_applied", nullable = false)
    private boolean pointsApplied = false;

    @Column(name = "credit_due_at")
    private Instant creditDueAt;

    public Instant getCreditDueAt() {
        return creditDueAt;
    }

    public void setCreditDueAt(Instant creditDueAt) {
        this.creditDueAt = creditDueAt;
    }

    /**
     * Optional date after which this credit agreement is considered expired.
     * Distinct from {@link #creditDueAt} (when payment is expected) — expiring
     * never changes {@link #status}/{@link #paidAmount} on its own; an expired
     * debt can still carry an outstanding balance.
     */
    @Column(name = "credit_expires_at")
    private Instant creditExpiresAt;

    public Instant getCreditExpiresAt() {
        return creditExpiresAt;
    }

    public void setCreditExpiresAt(Instant creditExpiresAt) {
        this.creditExpiresAt = creditExpiresAt;
    }

    // ── Estimate/Quotation fields ────────────────────────────────────────────

    @Column(name = "estimate_expiry_date")
    private LocalDate estimateExpiryDate;

    @Column(name = "estimate_sent_at")
    private Instant estimateSentAt;

    @Column(name = "estimate_accepted_at")
    private Instant estimateAcceptedAt;

    @Column(name = "estimate_declined_at")
    private Instant estimateDeclinedAt;

    @Column(name = "estimate_decline_reason", length = 500)
    private String estimateDeclineReason;

    @Column(name = "converted_from_estimate_id")
    private Long convertedFromEstimateId;

    /**
     * KHR-per-USD rate in effect when this sale was created, copied from
     * CurrencySetting("KHR").exchangeRate at that moment. Receipts must
     * always convert using this stored value, never the current live rate,
     * so a later rate change in Settings never rewrites an old receipt.
     */
    @Column(name = "exchange_rate_khr", precision = 18, scale = 6)
    private BigDecimal exchangeRateKhr;

    // ── Offline-first sync audit fields (V223) ───────────────────────────────

    @Column(name = "offline_receipt_ref", length = 64)
    private String offlineReceiptRef;

    @Column(name = "client_created_at")
    private Instant clientCreatedAt;

    @Column(name = "synced_from_offline", nullable = false)
    private boolean syncedFromOffline = false;

    @Column(name = "offline_sync_warning", length = 500)
    private String offlineSyncWarning;
}
