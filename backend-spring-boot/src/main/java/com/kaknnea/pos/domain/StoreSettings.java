package com.kaknnea.pos.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import java.math.BigDecimal;
import lombok.Getter;
import lombok.Setter;

/**
 * One store's own settings (V178). Every value is nullable: NULL means "use the company value" (business_settings), so a store with a
 * row of NULLs - or with no row at all - behaves exactly like the company settings. Read through {@code SettingsResolver}, never directly.
 */
@Entity
@Table(name = "store_settings")
@Getter
@Setter
public class StoreSettings {
    @Id
    @Column(name = "store_id")
    private Long storeId;

    @Column(name = "discount_limit_percent", precision = 5, scale = 2)
    private BigDecimal discountLimitPercent;

    @Column(name = "cash_out_limit", precision = 18, scale = 2)
    private BigDecimal cashOutLimit;

    @Column(name = "refund_approval_limit", precision = 18, scale = 2)
    private BigDecimal refundApprovalLimit;

    @Column(name = "unassigned_ticket_alert_hours")
    private Integer unassignedTicketAlertHours;

    @Column(name = "held_ticket_stale_timeout_minutes")
    private Integer heldTicketStaleTimeoutMinutes;

    @Column(name = "require_shift_for_sales")
    private Boolean requireShiftForSales;

    @Column(name = "display_name", length = 255)
    private String displayName;

    @Column(length = 255)
    private String address;

    @Column(length = 50)
    private String phone;

    @Column(name = "tax_id_line", length = 255)
    private String taxIdLine;

    @Column(name = "receipt_footer", length = 255)
    private String receiptFooter;

    /** The prefix of this store's own document numbers (V179); null = the store keeps the current id-derived format. */
    @Column(name = "invoice_prefix", length = 20)
    private String invoicePrefix;

    /** The store's theme colour as "#RRGGBB" (V184); the app uses it as its primary colour on this store's terminals. */
    @Column(name = "primary_color", length = 20)
    private String primaryColor = "#00897B";

    @Column(name = "updated_at", insertable = false, updatable = false)
    private java.time.Instant updatedAt;
}
