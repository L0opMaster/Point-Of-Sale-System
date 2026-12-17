package com.kaknnea.pos.domain;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.Setter;

/**
 * Append-only "who placed this order" record, written once per order
 * creation (see OrderAuditLogService#record) — independent of
 * Sale#createdBy, which gets overwritten as a ticket is held/edited/settled.
 */
@Entity
@Table(name = "order_audit_log")
@Getter
@Setter
public class OrderAuditLog extends BaseEntity {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "sale_id", nullable = false)
    private Sale sale;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "dining_session_id")
    private DiningSession diningSession;

    @Column(name = "ticket_number", length = 50)
    private String ticketNumber;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "actor_user_id", nullable = false)
    private User actor;

    @Column(name = "actor_full_name", nullable = false)
    private String actorFullName;

    @Column(name = "actor_email", nullable = false)
    private String actorEmail;

    /** "WAITER_APP" or "POS_APP" — see OrderAuditLogService#record. */
    @Column(name = "source", nullable = false, length = 20)
    private String source;
}
