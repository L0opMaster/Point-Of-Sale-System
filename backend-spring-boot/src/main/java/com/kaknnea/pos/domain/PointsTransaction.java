package com.kaknnea.pos.domain;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.Setter;

/**
 * Append-only ledger row for one earn/redeem/adjust event — never mutated
 * after insert, same convention as {@link CustomerAdjustment} for credit.
 * {@link #balanceAfter} snapshots the customer's points balance right after
 * this event so history stays readable without replaying every prior row.
 */
@Entity
@Table(name = "points_transactions")
@Getter
@Setter
public class PointsTransaction extends BaseEntity {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "customer_id", nullable = false)
    private Customer customer;

    /** Null for a manual staff adjustment (type ADJUST) — every EARN/REDEEM row is tied to the sale that caused it. */
    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "sale_id")
    private Sale sale;

    /**
     * EARN, REDEEM, ADJUST, or a reversal of one of the first two —
     * EARN_REVERSE (a refund clawing back previously-earned points) or
     * REDEEM_REVERSE (a full refund restoring points spent on a reward).
     */
    @Column(nullable = false, length = 20)
    private String type;

    /**
     * Signed delta: positive for EARN/REDEEM_REVERSE/a positive ADJUST,
     * negative for REDEEM/EARN_REVERSE/a negative ADJUST — {@link
     * #balanceAfter} is always {@code balanceBefore + points}.
     */
    @Column(nullable = false)
    private int points;

    @Column(name = "balance_after", nullable = false)
    private int balanceAfter;

    @Column(length = 255)
    private String note;

    /** Username of whoever triggered this row — the cashier for EARN/REDEEM (via the sale), or the manager for ADJUST. Null for older rows written before this column existed. */
    @Column(name = "created_by", length = 150)
    private String createdBy;
}
