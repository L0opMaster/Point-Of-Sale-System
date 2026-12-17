package com.kaknnea.pos.domain;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.Setter;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.Instant;

@Entity
@Table(name = "inventory_snapshots", uniqueConstraints = @UniqueConstraint(
        name = "uk_inventory_snapshots_date_store_product", columnNames = {"snapshot_date", "store_id", "product_id"}))
@Getter
@Setter
public class InventorySnapshot {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(name = "snapshot_date", nullable = false)
    private LocalDate snapshotDate;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "product_id", nullable = false)
    private Product product;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "store_id", nullable = false)
    private Store store;

    @Column(nullable = false, precision = 22, scale = 6)
    private BigDecimal quantity;

    /** The physical quantity the employee entered. */
    @Column(name = "counted_quantity", precision = 22, scale = 6)
    private BigDecimal countedQuantity;

    /** When the physical count was submitted. NULL on lines counted before the hybrid count model (legacy). */
    @Column(name = "counted_at")
    private Instant countedAt;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "counted_by_id")
    private User countedBy;

    /**
     * The system quantity at {@link #countedAt}: the stock row read under its row lock at the moment the count was
     * submitted. Frozen - a later sale, refund, stock-in or adjustment never changes it.
     */
    @Column(name = "expected_at_count", precision = 22, scale = 6)
    private BigDecimal expectedAtCount;

    /**
     * counted_quantity - expected_at_count, set when the count is submitted and never changed by posting.
     * (Lines counted before the hybrid model hold the old meaning: counted - snapshot, overwritten at post by counted - live.)
     */
    @Column(name = "variance_quantity", precision = 22, scale = 6)
    private BigDecimal varianceQuantity;

    /** The correction actually added to the live stock when the count was posted (equals variance_quantity). */
    @Column(name = "applied_variance", precision = 22, scale = 6)
    private BigDecimal appliedVariance;

    @Column(name = "count_status", nullable = false, length = 20)
    private String countStatus = "SNAPSHOT";

    @Column(name = "posted_at")
    private Instant postedAt;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "posted_by_id")
    private User postedBy;

    @Column(length = 255)
    private String notes;

    @Column(name = "created_at", nullable = false)
    private Instant createdAt = Instant.now();
}
