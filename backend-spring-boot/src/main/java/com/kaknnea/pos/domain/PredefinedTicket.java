package com.kaknnea.pos.domain;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.Setter;

@Entity
@Table(name = "predefined_tickets")
@Getter
@Setter
public class PredefinedTicket extends BaseEntity {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    /** The store this slot belongs to (a real foreign key since V176; NULL until a person assigns a legacy slot). */
    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "store_id")
    private Store store;

    /** What the old free-text store column said before V176 (kept for reference only). */
    @Column(name = "legacy_store_label", length = 80)
    private String legacyStoreLabel;

    @Column(name = "terminal_id", length = 80)
    private String terminalId;

    @Column(name = "name", nullable = false, length = 120)
    private String name;

    @Column(name = "sort_order", nullable = false)
    private Integer sortOrder = 0;

    @Column(name = "active", nullable = false)
    private boolean active = true;
}
