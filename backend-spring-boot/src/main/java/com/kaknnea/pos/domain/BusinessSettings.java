package com.kaknnea.pos.domain;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.Setter;

@Entity
@Table(name = "business_settings")
@Getter
@Setter
public class BusinessSettings extends BaseEntity {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(name = "business_name", nullable = false, length = 150)
    private String businessName;

    @Column(name = "logo_url", columnDefinition = "TEXT")
    private String logoUrl;

    @Column(name = "khqr_image_url", columnDefinition = "TEXT")
    private String khqrImageUrl;

    @Column(length = 255)
    private String address;

    @Column(length = 50)
    private String phone;

    /** Website/link shown at the bottom of printed receipts (e.g. "www.example.com"). */
    @Column(length = 255)
    private String website;

    /**
     * Base URL of the deployed customer QR-menu web app (e.g.
     * "https://menu.kakashi-restaurant.com"), used by the POS/mobile apps to
     * compose each table's QR content as {menuBaseUrl}/table/{qrToken}.
     * Admin-configured — never hardcoded/localhost in the frontends.
     */
    @Column(name = "menu_base_url", length = 255)
    private String menuBaseUrl;

    /**
     * The one flat rate used for every line while {@link #globalTaxModeEnabled}
     * is on (see {@code TaxCalculator.TaxMode#GLOBAL}) — a fraction, e.g. 0.05
     * for 5%. Ignored while that switch is off; each product carries its own
     * rate instead (see {@code Product.taxRate}).
     */
    @Column(name = "tax_rate", nullable = false)
    private double taxRate;

    /**
     * Legacy master switch — superseded by {@link #itemTaxModeEnabled}/
     * {@link #globalTaxModeEnabled} (see {@code TaxCalculator.TaxMode}), kept
     * only so an old caller reading it doesn't break; no longer consulted
     * when pricing a sale.
     */
    @Column(name = "tax_enabled", nullable = false)
    private boolean taxEnabled = true;

    /**
     * One of the two Tax Mode switches — mutually exclusive with {@link
     * #globalTaxModeEnabled} (enforced in {@code SettingsService}, not by the
     * database), though both can be false (no tax charged at all). ON means
     * each product is taxed at its own switch/rate — see {@code
     * TaxCalculator.TaxMode#PER_ITEM}. Only new sales read it; a sale freezes
     * the mode it saw in {@code Sale.taxMode}.
     */
    @Column(name = "item_tax_mode_enabled", nullable = false)
    private boolean itemTaxModeEnabled = true;

    /**
     * The other Tax Mode switch. ON means every line is taxed at {@link
     * #taxRate} (the one flat rate below), regardless of any product's own
     * switch/rate — see {@code TaxCalculator.TaxMode#GLOBAL}.
     */
    @Column(name = "global_tax_mode_enabled", nullable = false)
    private boolean globalTaxModeEnabled = false;

    /** When true, shelf/menu prices already include VAT (M-08, V220): tax = gross * rate / (1 + rate). */
    @Column(name = "tax_inclusive", nullable = false)
    private boolean taxInclusive = false;

    @Column(name = "currency", nullable = false, length = 10)
    private String currency;

    @Column(name = "receipt_footer", length = 255)
    private String receiptFooter;

    @Column(name = "default_language", length = 5)
    private String defaultLanguage;

    @Column(name = "require_shift_for_sales", nullable = false)
    private boolean requireShiftForSales = true;

    /**
     * Super Admin platform policy override (V221):
     * <ul>
     *   <li>{@code null}: inherit {@code app.security.require-device-placement} ({@code true} in prod, {@code false} in dev);</li>
     *   <li>{@code true}: strict multi-store mode — new devices stay unplaced until Admin/Owner assigns their branch;</li>
     *   <li>{@code false}: flexible mode — new devices auto-place into an assigned store (or primary store for global roles).</li>
     * </ul>
     */
    @Column(name = "require_device_placement")
    private Boolean requireDevicePlacement;

    /**
     * Super Admin platform policy override (V222):
     * {@code null} inherits {@code app.security.require-device-register-binding} ({@code true} default);
     * {@code false} enables Zero-Setup Easy Mode (POS and Shifts work without manual device-register binding).
     */
    @Column(name = "require_device_register_binding")
    private Boolean requireDeviceRegisterBinding;

    /**
     * Super Admin platform policy override (V222):
     * {@code null} inherits {@code app.security.show-pos-device-controls} ({@code true} default);
     * {@code false} hides device/register setup screens from the POS app drawer and settings.
     */
    @Column(name = "show_pos_device_controls")
    private Boolean showPosDeviceControls;

    /**
     * Super Admin platform policy override (V222):
     * {@code null} inherits {@code app.security.require-device-secret} ({@code false} default);
     * {@code true} requires new devices to enroll with a one-time code before signing in.
     */
    @Column(name = "require_device_secret")
    private Boolean requireDeviceSecret;

    @Column(name = "show_demo_account", nullable = false)
    private boolean showDemoAccount = true;

    /**
     * Master switch for sending orders to the kitchen display
     * ({@code frontend_flutter_displayscreen_kitchen}). OFF: an order can
     * still be created/accepted/held normally, but no {@code KitchenTicket}
     * is created for it and nothing is broadcast to the kitchen screen — see
     * {@code KitchenTicketService}'s callers. Not having a kitchen ticket yet
     * IS the queue: turning this back on doesn't resend anything by itself —
     * staff press the existing Send to Kitchen action (per order or per
     * table) once it's back on, same action that already catches up any
     * order with no ticket yet.
     */
    @Column(name = "kitchen_send_enabled", nullable = false)
    private boolean kitchenSendEnabled = false;

    @Column(name = "pos_layout_config", columnDefinition = "LONGTEXT")
    private String posLayoutConfig;

    @Column(name = "open_ticket_config", columnDefinition = "LONGTEXT")
    private String openTicketConfig;

    // ── Loyverse-inspired settings ──────────────────────────────────────────

    /** Cash rounding mode: NONE, ROUND_UP, ROUND_DOWN, ROUND_NEAREST */
    @Column(name = "cash_rounding_mode", length = 20)
    private String cashRoundingMode = "NONE";

    /** Rounding interval in smallest currency unit (e.g. 50 for 50 riel) */
    @Column(name = "cash_rounding_interval")
    private int cashRoundingInterval = 0;

    /** Whether to show sale screen favorites */
    @Column(name = "enable_favorites", nullable = false)
    private boolean enableFavorites = false;

    /** Default sale screen layout: GRID, LIST, COMPACT */
    @Column(name = "sale_screen_layout", length = 20)
    private String saleScreenLayout = "GRID";

    /** Number of columns in the product grid */
    @Column(name = "product_grid_columns")
    private int productGridColumns = 4;

    /** Whether receipts auto-print after payment */
    @Column(name = "auto_print_receipt", nullable = false)
    private boolean autoPrintReceipt = false;

    /** Whether connected cash drawer opening is enabled (default OFF) */
    @Column(name = "cash_drawer_enabled", nullable = false)
    private boolean cashDrawerEnabled = false;

    /** When cash drawer opens: ON_PAYMENT (default) or ON_PRINT */
    @Column(name = "cash_drawer_open_mode", nullable = false, length = 20)
    private String cashDrawerOpenMode = "ON_PAYMENT";

    /** Whether to show customer info on receipts */
    @Column(name = "receipt_show_customer", nullable = false)
    private boolean receiptShowCustomer = true;

    /** Whether to show item barcodes on receipts */
    @Column(name = "receipt_show_barcode", nullable = false)
    private boolean receiptShowBarcode = false;

    /** Receipt paper width in mm (58 or 80) */
    @Column(name = "receipt_paper_width")
    private int receiptPaperWidth = 58;

    /** Default discount preset JSON (array of {label, percent, amount}) */
    @Column(name = "discount_presets", columnDefinition = "TEXT")
    private String discountPresets;

    /** Whether discount is required on manager override */
    @Column(name = "require_discount_reason", nullable = false)
    private boolean requireDiscountReason = false;

    /** Whether PIN code is required to open POS */
    @Column(name = "require_pin_for_pos", nullable = false)
    private boolean requirePinForPos = false;

    /** Enable kitchen display integration */
    @Column(name = "enable_kitchen_display", nullable = false)
    private boolean enableKitchenDisplay = false;

    /** Kitchen display printer name/IP */
    @Column(name = "kitchen_printer_name", length = 100)
    private String kitchenPrinterName;

    /** Notify on low stock threshold */
    @Column(name = "low_stock_alert", nullable = false)
    private boolean lowStockAlert = true;

    /** Email address for low stock notifications */
    @Column(name = "low_stock_alert_email", length = 150)
    private String lowStockAlertEmail;

    /**
     * Minutes a confirmed reservation's table is held past its reservation
     * time before staff may mark it NO_SHOW — see ReservationService.
     */
    @Column(name = "reservation_grace_period_minutes", nullable = false)
    private int reservationGracePeriodMinutes = 15;

    // ── Customer loyalty (see LoyaltyService) ────────────────────────────────

    /** Master switch — false blocks new redemptions and stops points being earned, without touching existing balances/history. */
    @Column(name = "loyalty_enabled", nullable = false)
    private boolean loyaltyEnabled = true;

    /** Currency units per 1 point earned on a paid sale's grand total, rounded down. Defaults to the app.loyalty.earn-rate value a fresh install shipped with. */
    @Column(name = "loyalty_earn_rate", nullable = false)
    private int loyaltyEarnRate = 1000;

    /** Customer's points balance must be at least this much before ANY reward can be redeemed, regardless of that reward's own points cost. 0 = no floor. */
    @Column(name = "loyalty_min_redeem_points", nullable = false)
    private int loyaltyMinRedeemPoints = 0;

    /** Whether a combined multi-table payment (SaleService#payCombinedDiningSessionBills) can attach/select a customer, earn points, or redeem a reward at all. False makes a combined payment loyalty-blind even if one of its tables already has a customer on it — single-table payment (payDiningSessionBill) is never affected by this. */
    @Column(name = "loyalty_combined_redeem_enabled", nullable = false)
    private boolean loyaltyCombinedRedeemEnabled = true;

    /** Percent of a line/invoice a till user may discount without a manager's approval (roles release). */
    @Column(name = "discount_limit_percent", nullable = false, precision = 5, scale = 2)
    private java.math.BigDecimal discountLimitPercent = new java.math.BigDecimal("10.00");

    /** A cash-out above this amount, in {@link #currency}, needs a manager's approval (roles release). */
    @Column(name = "cash_out_limit", nullable = false, precision = 18, scale = 2)
    private java.math.BigDecimal cashOutLimit = new java.math.BigDecimal("100.00");

    /** A CASH refund by a holder of POS_REFUND above this amount, in {@link #currency}, needs another POS_REFUND holder's approval (V174); non-cash refunds always do. */
    @Column(name = "refund_approval_limit", nullable = false, precision = 18, scale = 2)
    private java.math.BigDecimal refundApprovalLimit = new java.math.BigDecimal("50.00");

    /**
     * Minutes an IN_PROGRESS held ticket (resumed into a cashier's cart)
     * may go without any hold/resume/edit activity before the scheduled
     * sweep (HeldTicketService#autoReleaseIfStillStale) puts it back on
     * HOLD automatically — recovers a ticket whose resuming terminal
     * disconnected (refresh, crash, network drop) without ever holding,
     * paying, or clearing it. 30 minutes by default: long enough that a
     * cashier genuinely still working a ticket (slow order, stepped away
     * briefly) is never caught by it, short enough that a table doesn't
     * stay invisibly locked for an entire shift.
     */
    @Column(name = "held_ticket_stale_timeout_minutes", nullable = false)
    private int heldTicketStaleTimeoutMinutes = 30;

    /**
     * After this many hours an open ticket that has no store is highlighted in the "Needs a store" list (V177). Such a ticket is never
     * auto-voided: a manager assigns it a store.
     */
    @Column(name = "unassigned_ticket_alert_hours", nullable = false)
    private int unassignedTicketAlertHours = 4;

    /** Default Profit & Loss calculation mode: COGS (accrual inventory cost) or PURCHASES (supplier receipts + daily spend). */
    @Column(name = "profit_calculation_mode", nullable = false, length = 20)
    private String profitCalculationMode = "COGS";
}
