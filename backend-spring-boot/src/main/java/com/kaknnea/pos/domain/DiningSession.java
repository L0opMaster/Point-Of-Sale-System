package com.kaknnea.pos.domain;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.Setter;

import java.time.Instant;

/**
 * Groups multiple orders (Sale rows) placed for the same table into one
 * open tab, from the first order until final payment closes it — e.g. Table
 * 5's Order #101/#102/#103 all sharing one active session. See
 * DiningSessionService for the open/associate/close lifecycle.
 *
 * Deliberately does NOT store a back-reference on RestaurantTable (same
 * convention as Reservation — a table's current session is derived by
 * querying the active row, not cached on the table itself).
 */
@Entity
@Table(name = "dining_sessions")
@Getter
@Setter
public class DiningSession extends BaseEntity {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "table_id", nullable = false)
    private RestaurantTable table;

    /** OPEN, CLOSED. */
    @Column(name = "status", nullable = false, length = 20)
    private String status = "OPEN";

    @Column(name = "opened_at")
    private Instant openedAt;

    @Column(name = "closed_at")
    private Instant closedAt;

    /** Staff who started this session; null for a session opened by a customer QR order. */
    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "opened_by")
    private User openedBy;

    @Version
    private Long version;
}
