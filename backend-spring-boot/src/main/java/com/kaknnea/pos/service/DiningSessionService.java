package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Customer;
import com.kaknnea.pos.domain.DiningSession;
import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.SaleLine;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.DiningSessionDtos;
import com.kaknnea.pos.dto.KitchenTicketDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.DiningSessionRepository;
import com.kaknnea.pos.repository.KitchenTicketRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.TableRepository;
import com.kaknnea.pos.util.DocumentNumberUtil;
import java.math.BigDecimal;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * Business logic for a table's dining session — the "one table, many
 * orders, one open tab" grouping described in the printing/ordering design
 * doc. This is the foundation (open, associate, read, manual close) plus
 * one read-side aggregation on top of it: {@link #buildOpenBill}, which
 * combines every unpaid, accepted order's items into one bill without
 * merging or mutating the underlying Sales (see that method's doc
 * comment). This service itself still does NOT touch payment recording —
 * no Sale status transition here ever auto-closes a session, and paying
 * the whole open bill in one shot lives in {@code SaleService#payDiningSessionBill}
 * (it needs the same per-Sale payment machinery as {@code SaleService#pay},
 * so it lives there rather than duplicating it here — this service only
 * exposes {@link #billableSales} and {@link #requireSession} for it to
 * reuse). A single Sale can still be paid on its own via
 * {@code SaleService#pay}; see {@link #closeSession} doc comment for the
 * plain manual-close path.
 *
 * Mirrors ReservationService's shape (constructor DI, readOnly transactions
 * for reads, plain-string status). Unlike Reservation, this service DOES
 * touch RestaurantTable.status — {@link #closeSession} releases a table back
 * to AVAILABLE once its session closes (see that method's doc comment) —
 * since a table must stay OCCUPIED for exactly as long as it has an OPEN
 * session, and every settlement path (payment, credit, combined payment)
 * ends by closing a session through this class. (Marking a table OCCUPIED in
 * the first place still happens at each order-submission call site — see
 * WaiterOrderService/QrOrderService/HeldTicketService — not here.)
 */
@Service
public class DiningSessionService {
    private static final String OPEN = "OPEN";
    private static final String CLOSED = "CLOSED";

    private final DiningSessionRepository diningSessionRepository;
    private final SaleRepository saleRepository;
    private final SettingsService settingsService;
    private final TableRepository tableRepository;

    /** Store scope of dining sessions - a session belongs to its table's store (AUDIT / ENFORCE). Optional so plain unit tests can build the service. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private StoreScopeGuard storeScope;
    private final KitchenTicketRepository kitchenTicketRepository;
    private final KitchenTicketService kitchenTicketService;

    public DiningSessionService(DiningSessionRepository diningSessionRepository,
            SaleRepository saleRepository,
            SettingsService settingsService,
            TableRepository tableRepository,
            KitchenTicketRepository kitchenTicketRepository,
            KitchenTicketService kitchenTicketService) {
        this.diningSessionRepository = diningSessionRepository;
        this.saleRepository = saleRepository;
        this.settingsService = settingsService;
        this.tableRepository = tableRepository;
        this.kitchenTicketRepository = kitchenTicketRepository;
        this.kitchenTicketService = kitchenTicketService;
    }

    /**
     * Returns {@code table}'s currently OPEN dining session, creating one if
     * none exists yet. Called from every place a Sale gets attached to a
     * table (HeldTicketService, QrOrderService, SaleService.create) so every
     * order placed for a table while it has an open session joins that same
     * session. Idempotent — safe to call on every save, not just the first.
     *
     * [openedBy] is null for a session opened by an anonymous QR order (see
     * Sale.orderSource) — matches Sale.createdBy's own nullability for the
     * same reason (V118__qr_self_ordering.sql).
     *
     * <p>Concurrency: the find-then-create below is not atomic on its own —
     * two callers racing for the same table could both find no OPEN session
     * and each create one. {@link TableRepository#findByIdForUpdate} closes
     * that window by taking a pessimistic write lock on the table's row
     * first, for the rest of the caller's transaction, so a second
     * concurrent caller for the same table blocks here until the first
     * commits (and then correctly finds the session the first one just
     * opened) instead of racing it.
     */
    @Transactional
    public DiningSession getOrOpenActiveSession(RestaurantTable table, User openedBy) {
        tableRepository.findByIdForUpdate(table.getId());
        return diningSessionRepository.findFirstByTableIdAndStatusOrderByIdDesc(table.getId(), OPEN)
                .orElseGet(() -> {
                    DiningSession session = new DiningSession();
                    session.setTable(table);
                    session.setStatus(OPEN);
                    session.setOpenedAt(Instant.now());
                    session.setOpenedBy(openedBy);
                    return diningSessionRepository.save(session);
                });
    }

    private static Long storeIdOfSession(DiningSession session) {
        return session.getTable() == null || session.getTable().getStore() == null ? null : session.getTable().getStore().getId();
    }

    /** The caller may work on this session: its table's store is theirs (AUDIT logs, ENFORCE 403); a table with no store is for owners and managers. */
    private void authorizeSession(DiningSession session) {
        if (storeScope != null) {
            storeScope.authorizeTicket(storeIdOfSession(session), "dining session " + session.getId());
        }
    }

    private void authorizeTableId(Long tableId) {
        if (storeScope == null || tableId == null) {
            return;
        }
        tableRepository.findById(tableId).ifPresent(t ->
                storeScope.authorizeTicket(t.getStore() == null ? null : t.getStore().getId(), "table " + tableId));
    }

    @Transactional(readOnly = true)
    public Optional<DiningSession> findActiveSession(Long tableId) {
        return diningSessionRepository.findFirstByTableIdAndStatusOrderByIdDesc(tableId, OPEN);
    }

    @Transactional(readOnly = true)
    public DiningSessionDtos.DiningSessionResponse getActiveSessionResponse(Long tableId) {
        authorizeTableId(tableId);
        return findActiveSession(tableId).map(this::toResponse).orElse(null);
    }

    /**
     * Every table's open bill that's actually eligible to be paid right now
     * — status OPEN and {@code balanceDue > 0} — the candidate pool for the
     * POS's multi-table selection picker (see
     * {@code SaleService#payCombinedDiningSessionBills}). A session can be
     * OPEN with nothing left to pay (every order on it already settled
     * individually via the single-sale flow but no one closed the session
     * yet) — that's excluded here since there's nothing for a combined
     * payment to do with it.
     */
    @Transactional(readOnly = true)
    public List<DiningSessionDtos.DiningSessionResponse> listEligibleOpenBills(Long storeFilter) {
        List<DiningSession> open = diningSessionRepository.findByStatusOrderByIdAsc(OPEN);
        if (storeScope != null) {
            // the caller's stores by default (AUDIT: all, the excess logged); an owner / all-stores caller may filter; a table with no store = owners and managers
            StoreScopeGuard.ListScope scope = storeScope.listScope(storeFilter, "dining session");
            open = storeScope.filterRows(scope, open, DiningSessionService::storeIdOfSession);
            open = storeScope.hideUnassigned(open, DiningSessionService::storeIdOfSession);
        }
        return open.stream()
                .map(this::toResponse)
                .filter(r -> r.getOpenBill() != null
                        && r.getOpenBill().getBalanceDue() != null
                        && r.getOpenBill().getBalanceDue().compareTo(BigDecimal.ZERO) > 0)
                .toList();
    }

    @Transactional(readOnly = true)
    public DiningSessionDtos.DiningSessionResponse getResponseById(Long id) {
        DiningSession session = requireSession(id);
        authorizeSession(session);
        return toResponse(session);
    }

    /**
     * Manually closes a session (status -> CLOSED). Deliberately does NOT
     * validate that every linked order is paid/void first — payment/kitchen
     * integration (when a session should auto-close) is explicitly out of
     * scope for this foundational step; a session can be reopened for the
     * same table simply by placing a new order once this one is closed,
     * since {@link #getOrOpenActiveSession} only ever looks for OPEN rows.
     *
     * <p>Also frees the session's table back to AVAILABLE (see {@link
     * #freeTableIfNoOtherOpenSession}) — every settlement path
     * (payDiningSessionBill, payCombinedDiningSessionBills,
     * creditDiningSessionBill, and SaleService#closeSessionIfFullySettled)
     * closes its session(s) through this exact method, so this is the one
     * place table occupancy needs to be released for all of them.
     */
    @Transactional
    public DiningSessionDtos.DiningSessionResponse closeSession(Long id) {
        DiningSession session = requireSession(id);
        authorizeSession(session);
        if (!OPEN.equals(session.getStatus())) {
            throw new ApiException("Dining session is already closed");
        }
        session.setStatus(CLOSED);
        session.setClosedAt(Instant.now());
        // saveAndFlush (not save): forces the @Version optimistic-lock check
        // to happen right here, synchronously, instead of deferring it to
        // end-of-transaction commit — SaleService#payDiningSessionBill relies
        // on catching the lock failure from this exact call to turn a
        // concurrent double-payment attempt into a clean "already paid"
        // error instead of a raw 500 at commit time.
        DiningSession saved = diningSessionRepository.saveAndFlush(session);
        freeTableIfNoOtherOpenSession(saved.getTable());
        return toResponse(saved);
    }

    /**
     * Moves a table's whole open tab to another table — the customer changes
     * seats. Every order still on the bill (HOLD/DRAFT) and the session itself
     * follow to the new table, so the items, totals and ticket number are kept
     * and nothing becomes a new order; the old table is freed and the new one
     * occupied. Orders already paid stay where they were served.
     *
     * <p>Refused, with nothing changed, when the target isn't a free table
     * (in use, reserved, out of order, or has any open order of its own) —
     * merging two bills is a different operation — or when an order of this
     * tab is currently checked out into a cashier's cart (IN_PROGRESS): that
     * cart still names the old table and would silently move the order back
     * the next time it is held.
     */
    @Transactional
    public DiningSessionDtos.DiningSessionResponse moveTable(Long id, Long targetTableId) {
        DiningSession session = requireSession(id);
        if (!OPEN.equals(session.getStatus())) {
            throw new ApiException("Dining session is already closed");
        }
        authorizeSession(session);
        RestaurantTable source = session.getTable();
        if (source.getId().equals(targetTableId)) {
            throw new ApiException("The order is already on this table");
        }

        // Both rows locked in id order so two concurrent moves can't deadlock.
        RestaurantTable target = null;
        for (Long tableId : List.of(source.getId(), targetTableId).stream().sorted().toList()) {
            RestaurantTable locked = tableRepository.findByIdForUpdate(tableId)
                    .orElseThrow(() -> new ApiException("Table not found"));
            if (tableId.equals(targetTableId)) {
                target = locked;
            }
        }
        // a tab stays in its store: moving it to a table of another store is a different operation
        Long sourceStore = source.getStore() == null ? null : source.getStore().getId();
        Long targetStore = target.getStore() == null ? null : target.getStore().getId();
        if (sourceStore != null && targetStore != null && !sourceStore.equals(targetStore)) {
            throw new ApiException("A tab cannot be moved to a table of another store");
        }
        if ("OCCUPIED".equals(target.getStatus())
                || diningSessionRepository.findFirstByTableIdAndStatusOrderByIdDesc(targetTableId, OPEN).isPresent()
                || saleRepository.countActiveByTableIdExcluding(targetTableId, null) > 0) {
            throw new ApiException("Table " + target.getTableNumber() + " is already in use");
        }
        if (!"AVAILABLE".equals(target.getStatus())) {
            throw new ApiException("Table " + target.getTableNumber() + " is not available");
        }

        List<Sale> sales = saleRepository.findByDiningSessionIdOrderByIdAsc(session.getId());
        if (sales.stream().anyMatch(s -> "IN_PROGRESS".equals(s.getStatus()))) {
            throw new ApiException("An order on this table is open in a cashier's cart. "
                    + "Put it back on hold or finish it, then move the table");
        }
        List<Sale> movable = sales.stream()
                .filter(s -> "HOLD".equals(s.getStatus()) || "DRAFT".equals(s.getStatus()))
                .toList();
        for (Sale sale : movable) {
            sale.setTable(target);
        }
        saleRepository.saveAll(movable);

        session.setTable(target);
        DiningSession saved = diningSessionRepository.saveAndFlush(session);

        target.setStatus("OCCUPIED");
        tableRepository.save(target);
        freeTableIfNoOtherOpenSession(source);
        return toResponse(saved);
    }

    /**
     * Releases {@code table} back to AVAILABLE once its session has just
     * closed — mirrors {@code HeldTicketService#freeTableIfUnused}'s
     * convention (only ever flips OCCUPIED -&gt; AVAILABLE, leaves
     * RESERVED/OUT_OF_ORDER alone since those are staff-manual-only).
     *
     * <p>Checks the same live truth {@code HeldTicketService
     * #freeTableIfUnused}/{@code #assertTableAvailable} already trust —
     * {@link SaleRepository#countActiveByTableIdExcluding}, i.e. any Sale
     * still in HOLD/IN_PROGRESS/DRAFT on this table — rather than just "is
     * there another OPEN DiningSession row." Those aren't the same
     * question: a Sale can be IN_PROGRESS (checked out into a cashier's
     * cart mid-resume, see {@code HeldTicketNotifier.restoreTicket} on the
     * frontend) with no OPEN session of its own at all, e.g. if the
     * session it belonged to was closed out from under it by every OTHER
     * sale on the table getting settled ({@code
     * DiningSessionService#billableSales} only counts HOLD sales as
     * "still owed," so an IN_PROGRESS one is invisible to that check too).
     * Freeing the table on the old, narrower "another open session?" test
     * let exactly that orphaned Sale keep silently claiming a table the
     * picker now shows as available — the fix reported as "table shows
     * available, then Hold fails with 'already in use by another open
     * ticket'."
     */
    void freeTableIfNoOtherOpenSession(RestaurantTable table) {
        if (table == null || !"OCCUPIED".equals(table.getStatus())) {
            return;
        }
        long stillClaimed = saleRepository.countActiveByTableIdExcluding(table.getId(), null);
        if (stillClaimed == 0) {
            table.setStatus("AVAILABLE");
            tableRepository.save(table);
        }
    }

    /**
     * Sends every currently-unsent order in this session to the kitchen —
     * "unsent" meaning it would appear on {@link #buildOpenBill} (see
     * {@link #billableSales}: HOLD, and acceptance-exempt or ACCEPTED) but
     * has no {@link com.kaknnea.pos.domain.KitchenTicket} yet. Operates at
     * the order (Sale) level, never the session level — an order that
     * already has a kitchen ticket is never resent, so a table with e.g.
     * Order #001 already SENT and Order #002 NOT_SENT only ever sends
     * Order #002. Reuses {@link KitchenTicketService#create} unchanged
     * (same duplicate-ticket guard, same snapshot, same broadcast), so this
     * is purely "which sales qualify" orchestration on top of it.
     *
     * <p>Idempotent: a second call with nothing newly unsent simply returns
     * an empty list. Each order's ticket creation is isolated in a
     * try/catch so a race with a concurrent send (or an order that
     * momentarily has no lines) can't fail the rest of the batch — the
     * DB's unique constraint on kitchen_tickets.sale_id is what actually
     * prevents a double-send.
     *
     * <p>This IS the "resend" action: while {@code BusinessSettings#kitchenSendEnabled}
     * was off, every accepted order simply never got a ticket (see {@code
     * SaleService#accept}), so calling this once it's back on picks up
     * everything that piled up, not just what changed since. Refuses
     * outright while still off, rather than quietly sending nothing.
     */
    @Transactional
    public List<KitchenTicketDtos.KitchenTicketResponse> sendUnsentOrdersToKitchen(Long sessionId) {
        if (!settingsService.isKitchenSendEnabled()) {
            throw new ApiException("Kitchen sending is currently off");
        }
        DiningSession session = requireSession(sessionId);
        authorizeSession(session);
        List<Sale> sales = saleRepository.findByDiningSessionIdOrderByIdAsc(session.getId());
        List<Sale> unsent = billableSales(sales).stream()
                .filter(sale -> !kitchenTicketRepository.existsBySaleId(sale.getId()))
                .toList();

        List<KitchenTicketDtos.KitchenTicketResponse> sent = new ArrayList<>();
        for (Sale sale : unsent) {
            try {
                sent.add(kitchenTicketService.create(sale.getId()));
            } catch (ApiException ex) {
                // Race with a concurrent send, or an order with no lines —
                // skip it rather than failing the whole batch.
            }
        }
        return sent;
    }

    /** Package-visible for {@link SaleService#payDiningSessionBill} — same "load or 404" as every other entry point here. */
    DiningSession requireSession(Long id) {
        return diningSessionRepository.findById(id)
                .orElseThrow(() -> new ApiException("Dining session not found"));
    }

    private DiningSessionDtos.DiningSessionResponse toResponse(DiningSession session) {
        DiningSessionDtos.DiningSessionResponse resp = new DiningSessionDtos.DiningSessionResponse();
        resp.setId(session.getId());
        resp.setTableId(session.getTable() == null ? null : session.getTable().getId());
        resp.setTableNumber(session.getTable() == null ? null : session.getTable().getTableNumber());
        resp.setTicketNumber(DocumentNumberUtil.ticketNumber(session));
        resp.setStatus(session.getStatus());
        resp.setOpenedAt(session.getOpenedAt() == null ? null : session.getOpenedAt().toString());
        resp.setClosedAt(session.getClosedAt() == null ? null : session.getClosedAt().toString());
        resp.setOpenedByName(session.getOpenedBy() == null ? null : session.getOpenedBy().getFullName());
        List<Sale> sales = saleRepository.findByDiningSessionIdOrderByIdAsc(session.getId());
        resp.setOrders(toOrderSummaries(sales));
        resp.setOpenBill(buildOpenBill(sales));
        return resp;
    }

    private List<DiningSessionDtos.OrderSummary> toOrderSummaries(List<Sale> sales) {
        return sales.stream().map(sale -> {
            DiningSessionDtos.OrderSummary summary = new DiningSessionDtos.OrderSummary();
            summary.setSaleId(sale.getId());
            summary.setSaleNumber(sale.getSaleNumber());
            summary.setStatus(sale.getStatus());
            summary.setOrderSource(sale.getOrderSource());
            summary.setGrandTotal(sale.getGrandTotal());
            summary.setCreatedAt(sale.getCreatedAt() == null ? null : sale.getCreatedAt().toString());
            summary.setSentToKitchen(kitchenTicketRepository.existsBySaleId(sale.getId()));
            summary.setAcceptanceStatus(sale.getAcceptanceStatus());
            return summary;
        }).toList();
    }

    /**
     * "Table 5 has orders 101/102/103 — they accumulate into one open bill"
     * — combines every currently-unpaid, accepted order's lines in this
     * session, while every order (Sale) stays its own untouched row (see
     * {@link #toOrderSummaries}, called on the exact same {@code sales}
     * list) — nothing here merges, mutates, or copies a Sale/SaleLine row;
     * this only reads them.
     *
     * <p>A Sale contributes here once it is {@code HOLD} (not yet paid,
     * voided, or refunded) AND either has no acceptance workflow
     * ({@link Sale#getAcceptanceStatus()} null — a POS-direct order, always
     * implicitly approved) or has been explicitly {@code ACCEPTED} (see
     * {@link SaleService#accept}). A {@code SUBMITTED} order still awaiting
     * review, or a {@code REJECTED} one, contributes nothing — a guest is
     * never billed for something the kitchen was never told to make. The
     * moment {@code accept()} flips a SUBMITTED order to ACCEPTED, the next
     * read of this bill picks it up automatically — there is no separate
     * "add to bill" step to call.
     *
     * <p>Duplicate-processing safety: this is a pure read over
     * {@code sales} (one row per real Sale, already deduplicated by
     * primary key — see {@link SaleRepository#findByDiningSessionIdOrderByIdAsc}),
     * iterating each Sale's {@code lines} directly rather than via a
     * fan-out join, so it cannot itself introduce a duplicate item.
     * Upstream, an order's items can only ever be submitted once per
     * idempotency key ({@code QrOrderService}/{@code WaiterOrderService}'s
     * replay-log guard) and a Sale can only ever be accepted once
     * ({@code SaleService#accept}'s SUBMITTED-only guard) — so re-processing
     * the same order (a retried submission, or a rejected second accept
     * attempt) never changes what this method sees, and computing it
     * repeatedly always yields the same items exactly once each.
     */
    DiningSessionDtos.OpenBill buildOpenBill(List<Sale> sales) {
        List<Sale> billableSales = billableSales(sales);

        List<DiningSessionDtos.BillItem> items = new ArrayList<>();
        List<DiningSessionDtos.BillTicketSummary> tickets = new ArrayList<>();
        BigDecimal subtotal = BigDecimal.ZERO;
        BigDecimal discountAmount = BigDecimal.ZERO;
        BigDecimal taxAmount = BigDecimal.ZERO;
        BigDecimal grandTotal = BigDecimal.ZERO;
        BigDecimal paidAmount = BigDecimal.ZERO;
        // Same "first billable Sale that already has one" fallback
        // SaleService#applyRewardAcrossBill uses when actually redeeming —
        // kept in sync so what the Pay Bill screen shows before payment
        // matches what payment time resolves.
        Customer billCustomer = billableSales.stream()
                .map(Sale::getCustomer).filter(java.util.Objects::nonNull).findFirst().orElse(null);

        for (Sale sale : billableSales) {
            List<DiningSessionDtos.BillItem> ticketItems = new ArrayList<>();
            for (SaleLine line : sale.getLines()) {
                DiningSessionDtos.BillItem item = new DiningSessionDtos.BillItem();
                item.setSaleId(sale.getId());
                item.setSaleNumber(sale.getSaleNumber());
                item.setOrderSource(sale.getOrderSource());
                item.setProductId(line.getProduct() == null ? null : line.getProduct().getId());
                item.setProductNameEn(line.getProduct() == null ? null : line.getProduct().getNameEn());
                item.setQuantity(line.getQuantity());
                item.setUnitPrice(line.getUnitPrice());
                item.setLineTotal(line.getLineTotal());
                item.setModifierSummary(line.getModifierSummary());
                item.setNote(line.getLineNote());
                items.add(item);
                ticketItems.add(item);
            }
            subtotal = subtotal.add(nullToZero(sale.getSubtotal()));
            discountAmount = discountAmount.add(totalDiscountFor(sale));
            taxAmount = taxAmount.add(nullToZero(sale.getTaxAmount()));
            grandTotal = grandTotal.add(nullToZero(sale.getGrandTotal()));
            paidAmount = paidAmount.add(nullToZero(sale.getPaidAmount()));

            DiningSessionDtos.BillTicketSummary ticket = new DiningSessionDtos.BillTicketSummary();
            ticket.setSaleId(sale.getId());
            ticket.setSaleNumber(sale.getSaleNumber());
            ticket.setItems(ticketItems);
            ticket.setSubtotal(nullToZero(sale.getSubtotal()));
            ticket.setDiscountAmount(totalDiscountFor(sale));
            ticket.setTaxAmount(nullToZero(sale.getTaxAmount()));
            ticket.setGrandTotal(nullToZero(sale.getGrandTotal()));
            tickets.add(ticket);
        }

        DiningSessionDtos.OpenBill bill = new DiningSessionDtos.OpenBill();
        bill.setItems(items);
        bill.setTickets(tickets);
        bill.setSubtotal(subtotal);
        bill.setDiscountAmount(discountAmount);
        bill.setTaxAmount(taxAmount);
        bill.setGrandTotal(grandTotal);
        bill.setPaidAmount(paidAmount);
        bill.setBalanceDue(grandTotal.subtract(paidAmount));
        bill.setCurrency(settingsService.get().getCurrency());
        if (billCustomer != null) {
            bill.setCustomerId(billCustomer.getId());
            bill.setCustomerName(billCustomer.getNameEn());
            bill.setCustomerLoyaltyPoints(billCustomer.getLoyaltyPoints());
        }
        return bill;
    }

    /**
     * The same "unpaid + accepted (or acceptance-exempt)" filter used by
     * {@link #buildOpenBill} — extracted so {@link SaleService#payDiningSessionBill}
     * can settle exactly the set of sales the open bill displays, never more
     * and never less.
     */
    List<Sale> billableSales(List<Sale> sales) {
        return sales.stream()
                .filter(sale -> "HOLD".equals(sale.getStatus()))
                .filter(sale -> sale.getAcceptanceStatus() == null
                        || "ACCEPTED".equals(sale.getAcceptanceStatus()))
                .toList();
    }

    private static BigDecimal nullToZero(BigDecimal value) {
        return value == null ? BigDecimal.ZERO : value;
    }

    /**
     * Total discount to DISPLAY for [sale] on a bill/receipt line — {@link
     * Sale#getDiscountAmount()} alone is now sufficient, on a held ticket
     * as well as any other sale: {@code HeldTicketService#recalculateTotals}
     * sets it equal to {@link Sale#getInvoiceDiscount()} (see that method's
     * doc comment). Do NOT add {@link Sale#getInvoiceDiscount()} on top of
     * this — it's already folded into {@code discountAmount}, so doing so
     * would double-count. Mirrors {@code SaleService#totalDiscountFor} —
     * kept as its own copy here rather than shared, since the two services
     * don't otherwise depend on each other.
     */
    private static BigDecimal totalDiscountFor(Sale sale) {
        return nullToZero(sale.getDiscountAmount());
    }
}
