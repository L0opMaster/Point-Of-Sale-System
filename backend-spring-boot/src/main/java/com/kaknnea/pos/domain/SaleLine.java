package com.kaknnea.pos.domain;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.Setter;

import java.math.BigDecimal;

@Entity
@Table(name = "sale_lines")
@Getter
@Setter
public class SaleLine {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "sale_id", nullable = false)
    private Sale sale;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "product_id", nullable = false)
    private Product product;

    @Column(nullable = false, precision = 22, scale = 3)
    private BigDecimal quantity;

    @Column(name = "unit_price", nullable = false, precision = 18, scale = 2)
    private BigDecimal unitPrice;

    @Column(name = "line_discount", nullable = false, precision = 18, scale = 2)
    private BigDecimal lineDiscount;

    @Column(name = "line_total", nullable = false, precision = 18, scale = 2)
    private BigDecimal lineTotal;

    /**
     * Frozen tax snapshot. Everything below is captured when the line is
     * priced (see {@code TaxCalculator}) and never re-derived from the
     * product or the global setting afterwards, so a later tax change can't
     * move an already-priced line's bill, receipt, report or refund.
     *
     * <p>The item's own Taxable switch as it was at that moment.
     */
    @Column(name = "tax_enabled", nullable = false)
    private boolean taxEnabled = true;

    /**
     * The rate (fraction, e.g. 0.08) actually applied: 0 when the Global
     * Tax switch or the item's own switch was off, otherwise the item's own
     * rate.
     */
    @Column(name = "tax_rate", nullable = false)
    private double taxRate;

    /** {@code lineTotal} minus this line's share of the invoice discount/reward — the amount {@link #taxRate} was applied to. */
    @Column(name = "taxable_amount", nullable = false, precision = 18, scale = 2)
    private BigDecimal taxableAmount = BigDecimal.ZERO;

    /** {@code taxableAmount * taxRate}, rounded half-up to 2 places; a sale's tax is the sum of these. */
    @Column(name = "tax_amount", nullable = false, precision = 18, scale = 2)
    private BigDecimal taxAmount = BigDecimal.ZERO;

    @Column(name = "refunded_quantity", nullable = false, precision = 22, scale = 3)
    private BigDecimal refundedQuantity = BigDecimal.ZERO;

    @Column(name = "delivered_quantity", nullable = false, precision = 22, scale = 3)
    private BigDecimal deliveredQuantity = BigDecimal.ZERO;

    /**
     * Historical cost snapshot: the cost of ONE SALE UNIT of this line, taken
     * from the weighted-average {@code Product.cost} (or, for an assembled
     * bundle, the sum of its components' costs) at the moment stock was
     * deducted for the sale — see {@code SaleService#applyStockForSale}. It
     * never changes when the product's cost changes afterwards. NULL means
     * the cost was never recorded (rows from before V148, or stock not yet
     * deducted): reports must treat that as "unknown", never substitute
     * today's product cost.
     */
    @Column(name = "cost_price_at_sale", precision = 18, scale = 4)
    private BigDecimal costPriceAtSale;

    @Column(name = "stock_deducted_quantity", nullable = false, precision = 22, scale = 3)
    private BigDecimal stockDeductedQuantity = BigDecimal.ZERO;

    @Column(name = "line_note", length = 500)
    private String lineNote;

    @Column(name = "modifier_summary", length = 512)
    private String modifierSummary;

    @Lob
    @Column(name = "modifier_data", columnDefinition = "LONGTEXT")
    private String modifierData;

    /**
     * Groups lines added in the same customer submission (QR self-order
     * "round"). Populated from the QR order's client-generated roundId
     * (see QrOrderService); null for lines added directly by POS staff.
     */
    @Column(name = "round_id", length = 64)
    private String roundId;
}
