package com.kaknnea.pos.domain;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.Setter;

import java.math.BigDecimal;

/**
 * One item to prepare, snapshotted from a SaleLine at KitchenTicket
 * creation time — see KitchenTicket's doc comment. Field shapes mirror
 * SaleLine's (quantity/modifierSummary/modifierData/lineNote/roundId)
 * exactly, since this is a copy of that data, not a new model.
 */
@Entity
@Table(name = "kitchen_ticket_lines")
@Getter
@Setter
public class KitchenTicketLine {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "kitchen_ticket_id", nullable = false)
    private KitchenTicket ticket;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "product_id", nullable = false)
    private Product product;

    @Column(nullable = false, precision = 22, scale = 3)
    private BigDecimal quantity;

    @Column(name = "modifier_summary", length = 512)
    private String modifierSummary;

    @Lob
    @Column(name = "modifier_data", columnDefinition = "LONGTEXT")
    private String modifierData;

    /** Kitchen-relevant special instructions — copied from SaleLine.lineNote. */
    @Column(name = "note", length = 500)
    private String note;

    /** Copied from SaleLine.roundId — which order-round this item came from. */
    @Column(name = "round_id", length = 64)
    private String roundId;
}
