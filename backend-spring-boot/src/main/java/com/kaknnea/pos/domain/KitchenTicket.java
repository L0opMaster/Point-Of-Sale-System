package com.kaknnea.pos.domain;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.Setter;

import java.time.Instant;
import java.util.ArrayList;
import java.util.List;

/**
 * The kitchen's copy of one accepted order — created via
 * KitchenTicketService#create once {@link Sale#getAcceptanceStatus()} is
 * ACCEPTED. Automatically, as the last step of SaleService#accept for a
 * customer/waiter-submitted order (SUBMITTED -&gt; ACCEPTED); the standalone
 * {@code POST /api/pos/sales/{id}/kitchen-ticket} endpoint still exists as
 * a manual fallback, protected by the same duplicate-prevention check.
 * Exactly one ticket per Sale (enforced by a unique `sale_id` — see the
 * constructor doc comment on KitchenTicketService#create for why: this is
 * also the duplicate-prevention mechanism).
 *
 * {@link #lines} are a point-in-time SNAPSHOT of {@link Sale#getLines()} at
 * ticket-creation time (product/quantity/modifiers/note copied, not a live
 * FK to the SaleLine rows) — the same "freeze this moment, don't let a
 * later edit silently rewrite it" reasoning already used for
 * Sale.exchangeRateKhr. If the order's lines change after the ticket is
 * created (e.g. a later QR round adds more items to the same still-open
 * Sale), those new items are NOT reflected here — no line-resync mechanism
 * exists (deliberately out of scope for this foundation step).
 *
 * {@link #status} lifecycle (see KitchenTicketService's transition
 * methods): WAITING -&gt; COOKING -&gt; FINISHED, or WAITING/COOKING -&gt;
 * CANCELLED. Plain-string status with an explicit legal-transition check
 * rather than a formal state-machine class — same convention as
 * Sale.status/Reservation.status. One timestamp per transition (mirrors
 * Reservation's confirmedAt/arrivedAt/seatedAt/... — {@link #getCreatedAt()}
 * from BaseEntity already covers "entered WAITING", so there's no separate
 * waitingAt field).
 *
 * <p>FINISHED has one further, waiter-only transition: FINISHED -&gt;
 * CUSTOMER_RECEIVED, once the waiter has physically delivered the food (see
 * KitchenTicketService#markCustomerReceived). The kitchen's own board never
 * sets or displays this — it's a delivery confirmation layered on top of the
 * kitchen's WAITING/COOKING/FINISHED flow, not a kitchen state.
 */
@Entity
@Table(name = "kitchen_tickets")
@Getter
@Setter
public class KitchenTicket extends BaseEntity {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @OneToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "sale_id", nullable = false, unique = true)
    private Sale sale;

    /** POS staff who triggered kitchen-ticket creation; null if unresolvable. */
    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "created_by")
    private User createdBy;

    @OneToMany(mappedBy = "ticket", cascade = CascadeType.ALL, orphanRemoval = true)
    private List<KitchenTicketLine> lines = new ArrayList<>();

    /** WAITING, COOKING, FINISHED, or CANCELLED. */
    @Column(name = "status", nullable = false, length = 20)
    private String status = "WAITING";

    @Column(name = "cooking_started_at")
    private Instant cookingStartedAt;

    @Column(name = "finished_at")
    private Instant finishedAt;

    @Column(name = "cancelled_at")
    private Instant cancelledAt;

    /** Set only by KitchenTicketService#markCustomerReceived (FINISHED -> CUSTOMER_RECEIVED); null otherwise. */
    @Column(name = "customer_received_at")
    private Instant customerReceivedAt;

    @Version
    private Long version;
}
