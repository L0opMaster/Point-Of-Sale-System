package com.kaknnea.pos.domain;

import jakarta.persistence.*;
import lombok.Data;
import lombok.EqualsAndHashCode;

@Data
@EqualsAndHashCode(callSuper = true)
@Entity
@Table(name = "tables", indexes = {
    @Index(name = "idx_tables_table_number", columnList = "table_number"),
    @Index(name = "idx_tables_status", columnList = "status"),
    @Index(name = "idx_tables_qr_token", columnList = "qr_token", unique = true)
})
public class RestaurantTable extends BaseEntity {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    // unique per store, not globally (V177: UNIQUE (store_id, table_number))
    @Column(name = "table_number", nullable = false, length = 20)
    private String tableNumber;

    /** The store this table belongs to (V177); NULL until someone places it (owners and managers see it meanwhile). */
    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "store_id")
    @lombok.ToString.Exclude
    @EqualsAndHashCode.Exclude
    private Store store;

    @Column(name = "display_name", length = 100)
    private String displayName;

    @Column(name = "status", nullable = false, length = 20)
    private String status = "AVAILABLE"; // AVAILABLE, OCCUPIED, RESERVED, OUT_OF_ORDER

    @Column(name = "capacity", nullable = false)
    private Integer capacity = 4;

    @Column(name = "section", length = 50)
    private String section; // e.g., "INDOOR", "OUTDOOR", "VIP"

    @Column(name = "notes", length = 255)
    private String notes;

    @Column(name = "is_active", nullable = false)
    private Boolean isActive = true;

    /**
     * Opaque random identity encoded into this table's printed QR card
     * (see QrMenuController). Never the table's numeric id — a customer
     * must not be able to guess/increment their way onto another table.
     * Null until a "Generate QR" action first issues one.
     */
    @Column(name = "qr_token", length = 64, unique = true)
    private String qrToken;
}