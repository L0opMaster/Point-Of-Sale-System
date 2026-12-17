package com.kaknnea.pos.domain;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.Setter;

import java.math.BigDecimal;

@Entity
@Table(name = "rewards")
@Getter
@Setter
public class Reward extends BaseEntity {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(name = "name_en", nullable = false, length = 150)
    private String nameEn;

    @Column(name = "name_km", length = 150)
    private String nameKm;

    @Column(name = "points_cost", nullable = false)
    private int pointsCost;

    /** FIXED: {@link #discountValue} is a currency amount. PERCENT: a percentage of the sale's subtotal, resolved at redemption time. */
    @Column(name = "discount_type", nullable = false, length = 20)
    private String discountType = "FIXED";

    @Column(name = "discount_value", nullable = false, precision = 18, scale = 2)
    private BigDecimal discountValue = BigDecimal.ZERO;

    /** Minimum current order/cart subtotal required before this reward is redeemable (checked against the sale's own subtotal, same basis a PERCENT reward's discount resolves against) — only enforced while {@link #minOrderRequired} is true. Kept even while disabled so re-enabling doesn't lose the configured number. */
    @Column(name = "min_order_amount", nullable = false, precision = 18, scale = 2)
    private BigDecimal minOrderAmount = BigDecimal.ZERO;

    /** Whether {@link #minOrderAmount} is currently enforced. Decoupled from the amount itself so toggling this off in the management UI doesn't erase the configured number. */
    @Column(name = "min_order_required", nullable = false, columnDefinition = "TINYINT(1) DEFAULT 0")
    private boolean minOrderRequired = false;

    @Column(nullable = false, columnDefinition = "TINYINT(1) DEFAULT 1")
    private boolean active = true;
}
