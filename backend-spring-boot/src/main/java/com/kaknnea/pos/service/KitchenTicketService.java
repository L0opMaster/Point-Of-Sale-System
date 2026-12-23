package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.KitchenTicket;
import com.kaknnea.pos.domain.KitchenTicketLine;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.SaleLine;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.KitchenTicketDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.KitchenTicketRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.util.SecurityUtil;
import java.time.Instant;
import java.util.List;
import java.util.Set;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * Creates the kitchen's copy of an accepted order, and drives its status
 * lifecycle: WAITING -&gt; COOKING -&gt; FINISHED, or WAITING/COOKING -&gt;
 * CANCELLED (see KitchenTicket.status's doc comment). No notifications, no
 * Kitchen/Waiter Flutter UI — this is the backend state machine only. See
 * KitchenTicket's doc comment for why lines are snapshotted rather than a
 * live view of Sale.lines.
 */
@Service
public class KitchenTicketService {
    /** Page size for {@link #list(List, Integer, Integer)} when the caller sends a page but no size. */
    private static final int LIST_DEFAULT_PAGE_SIZE = 20;
    /**
     * Upper bound for one page. Generous on purpose: the waiter app re-fetches
     * everything it has scrolled through in ONE request when a ticket changes.
     */
    private static final int LIST_MAX_PAGE_SIZE = 500;

    private final KitchenTicketRepository kitchenTicketRepository;
    private final SaleRepository saleRepository;
    private final UserRepository userRepository;
    private final QrOrderBroadcastService broadcastService;
    private final SettingsService settingsService;

    /** Store scope of kitchen tickets (AUDIT / ENFORCE). Field-injected and optional so plain unit tests can build the service without it. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private StoreScopeGuard storeScope;

    public KitchenTicketService(KitchenTicketRepository kitchenTicketRepository,
            SaleRepository saleRepository,
            UserRepository userRepository,
            QrOrderBroadcastService broadcastService,
            SettingsService settingsService) {
        this.kitchenTicketRepository = kitchenTicketRepository;
        this.saleRepository = saleRepository;
        this.userRepository = userRepository;
        this.broadcastService = broadcastService;
        this.settingsService = settingsService;
    }

    /**
     * What a staff member pressing "Send to Kitchen" (a single order, or the
     * whole-table catch-up in {@link DiningSessionService#sendUnsentOrdersToKitchen})
     * actually calls — unlike {@link #create}'s automatic caller ({@code
     * SaleService#accept}, which silently skips instead), an explicit
     * request while kitchen sending is off gets a clear refusal rather than
     * quietly doing nothing.
     */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private FeatureModuleService featureModuleService;

    @Transactional
    public KitchenTicketDtos.KitchenTicketResponse createForManualSend(Long saleId) {
        if (featureModuleService != null) {
            featureModuleService.requireEnabled(FeatureModuleService.KITCHEN_DISPLAY);
        }
        if (!settingsService.isKitchenSendEnabled()) {
            throw new ApiException("Kitchen sending is currently off");
        }
        return create(saleId);
    }

    /**
     * Creates the kitchen ticket for {@code saleId} and must not already
     * have one (checked here, and again enforced at the DB level by
     * kitchen_tickets' unique `sale_id`, matching this codebase's existing
     * convention of pairing an application-level check with a DB constraint
     * — see e.g. Sale.saleNumber/clientRef).
     *
     * <p>Acceptance gate: rejects SUBMITTED (still awaiting staff review)
     * and REJECTED, but allows ACCEPTED *and* {@code null}. A null
     * acceptanceStatus means the order never entered the waiter/QR review
     * workflow in the first place — a POS-direct order — which
     * {@link DiningSessionService#billableSales} already treats as
     * "implicitly approved" for billing; this mirrors that same rule for
     * kitchen-sending.
     *
     * <p>Deliberately not gated on {@code BusinessSettings#kitchenSendEnabled}
     * itself — callers decide what "kitchen sending is off" should mean for
     * them: {@link #createForManualSend} refuses outright, while {@code
     * SaleService#accept}'s automatic call skips calling this at all rather
     * than let acceptance itself fail.
     */
    @Transactional
    public KitchenTicketDtos.KitchenTicketResponse create(Long saleId) {
        if (featureModuleService != null) {
            featureModuleService.requireEnabled(FeatureModuleService.KITCHEN_DISPLAY);
        }
        Sale sale = saleRepository.findById(saleId).orElseThrow(() -> new ApiException("Sale not found"));
        if (storeScope != null) {
            storeScope.authorizeTicket(SaleStores.idOf(sale), "create kitchen ticket for sale " + saleId);
        }

        if ("VOID".equalsIgnoreCase(sale.getStatus()) || "REFUNDED".equalsIgnoreCase(sale.getStatus())) {
            throw new ApiException("Cannot create a kitchen ticket for a " + sale.getStatus() + " order");
        }
        String acceptance = sale.getAcceptanceStatus();
        if ("SUBMITTED".equals(acceptance) || "REJECTED".equals(acceptance)) {
            throw new ApiException(
                    "Cannot create a kitchen ticket for an order that is not accepted (status: " + acceptance + ")");
        }
        if (kitchenTicketRepository.existsBySaleId(saleId)) {
            throw new ApiException("A kitchen ticket already exists for this order");
        }
        if (sale.getLines().isEmpty()) {
            throw new ApiException("Cannot create a kitchen ticket for an order with no items");
        }

        KitchenTicket ticket = new KitchenTicket();
        ticket.setSale(sale);
        ticket.setCreatedBy(currentActorOrNull());
        ticket.setLines(snapshotLines(sale.getLines(), ticket));

        KitchenTicket saved = kitchenTicketRepository.save(ticket);
        broadcastService.broadcastKitchenEvent("KITCHEN_TICKET_CREATED", saved);
        return toResponse(saved);
    }

    @Transactional(readOnly = true)
    public KitchenTicketDtos.KitchenTicketResponse getBySaleId(Long saleId) {
        KitchenTicket ticket = kitchenTicketRepository.findBySaleId(saleId).orElse(null);
        if (ticket == null) {
            return null;
        }
        if (storeScope != null) {
            storeScope.authorizeTicket(SaleStores.idOf(ticket.getSale()), "kitchen ticket for sale " + saleId);
        }
        return toResponse(ticket);
    }

    /** Auto-cancels an active kitchen ticket when its underlying Sale is voided or deleted (H-07). */
    @Transactional
    public void cancelBySaleIdIfActive(Long saleId) {
        if (saleId == null) return;
        kitchenTicketRepository.findBySaleId(saleId).ifPresent(ticket -> {
            if ("WAITING".equals(ticket.getStatus()) || "COOKING".equals(ticket.getStatus())) {
                ticket.setStatus("CANCELLED");
                ticket.setCancelledAt(Instant.now());
                KitchenTicket saved = kitchenTicketRepository.save(ticket);
                broadcastService.broadcastKitchenEvent("KITCHEN_STATUS_CHANGED", saved);
            }
        });
    }

    /** By the kitchen ticket's own id — what POS/Waiter poll to retrieve current kitchen status. */
    @Transactional(readOnly = true)
    public KitchenTicketDtos.KitchenTicketResponse getById(Long id) {
        return toResponse(requireTicket(id));
    }

    /** WAITING -> COOKING. */
    @Transactional
    public KitchenTicketDtos.KitchenTicketResponse startCooking(Long id) {
        KitchenTicket ticket = requireTicket(id);
        requireStatus(ticket, "WAITING", "start cooking on");
        ticket.setStatus("COOKING");
        ticket.setCookingStartedAt(Instant.now());
        KitchenTicket saved = kitchenTicketRepository.save(ticket);
        broadcastService.broadcastKitchenEvent("KITCHEN_STATUS_CHANGED", saved);
        return toResponse(saved);
    }

    /** COOKING -> FINISHED. */
    @Transactional
    public KitchenTicketDtos.KitchenTicketResponse finish(Long id) {
        KitchenTicket ticket = requireTicket(id);
        requireStatus(ticket, "COOKING", "finish");
        ticket.setStatus("FINISHED");
        ticket.setFinishedAt(Instant.now());
        KitchenTicket saved = kitchenTicketRepository.save(ticket);
        broadcastService.broadcastKitchenEvent("KITCHEN_STATUS_CHANGED", saved);
        return toResponse(saved);
    }

    /** WAITING or COOKING -> CANCELLED. */
    @Transactional
    public KitchenTicketDtos.KitchenTicketResponse cancel(Long id) {
        KitchenTicket ticket = requireTicket(id);
        requireStatusIn(ticket, Set.of("WAITING", "COOKING"), "cancel");
        ticket.setStatus("CANCELLED");
        ticket.setCancelledAt(Instant.now());
        KitchenTicket saved = kitchenTicketRepository.save(ticket);
        broadcastService.broadcastKitchenEvent("KITCHEN_STATUS_CHANGED", saved);
        return toResponse(saved);
    }

    /**
     * FINISHED -&gt; CUSTOMER_RECEIVED — the waiter confirming they've
     * physically delivered the food. Deliberately a separate transition
     * from the kitchen's own three (start-cooking/finish/cancel): the
     * kitchen's job ends at FINISHED, and this never runs on its behalf —
     * it's triggered only by the waiter app, on the same ticket resource.
     * Guarded exactly like the others (current status must be FINISHED),
     * which is what prevents marking an order received before the kitchen
     * has actually finished it, and prevents doing this twice (a ticket
     * already CUSTOMER_RECEIVED is no longer FINISHED, so a repeat call
     * fails the same guard cleanly instead of silently double-processing).
     */
    @Transactional
    public KitchenTicketDtos.KitchenTicketResponse markCustomerReceived(Long id) {
        KitchenTicket ticket = requireTicket(id);
        requireStatus(ticket, "FINISHED", "mark as received by the customer");
        ticket.setStatus("CUSTOMER_RECEIVED");
        ticket.setCustomerReceivedAt(Instant.now());
        KitchenTicket saved = kitchenTicketRepository.save(ticket);
        broadcastService.broadcastKitchenEvent("KITCHEN_STATUS_CHANGED", saved);
        return toResponse(saved);
    }

    /**
     * Lists tickets across the given statuses, oldest first — feeds the
     * waiter app's order-ticket list (grouped/filtered by status). Read-only,
     * same permission as every other endpoint here; doesn't touch the
     * Kitchen Display, which never calls this (it builds its board purely
     * from the live WebSocket feed).
     */
    @Transactional(readOnly = true)
    public List<KitchenTicketDtos.KitchenTicketResponse> list(List<String> statuses) {
        return list(statuses, null, null);
    }

    /** {@link #list(List, Integer, Integer, Long)} with no store filter. */
    @Transactional(readOnly = true)
    public List<KitchenTicketDtos.KitchenTicketResponse> list(List<String> statuses, Integer page, Integer size) {
        return list(statuses, page, size, null);
    }

    /**
     * {@link #list(List)}, optionally one page at a time (the waiter's ticket
     * list loads a first page and fetches more as the waiter scrolls). With
     * neither {@code page} nor {@code size} it is every match, oldest first,
     * exactly as before. With either, the order is the one described on
     * {@link KitchenTicketRepository#findPageByStatusIn}: tickets in play
     * first (oldest on top), delivered ones after (newest first). A page past
     * the end is empty; a page shorter than {@code size} is the last.
     *
     * <p>Store scope: the tickets of the caller's store(s) - AUDIT shows every ticket and logs how many belong to other stores,
     * ENFORCE narrows. An owner / all-stores caller may pass {@code storeFilter}. The narrowing is part of the query, so a page is
     * a full page of the caller's own tickets.
     */
    @Transactional(readOnly = true)
    public List<KitchenTicketDtos.KitchenTicketResponse> list(List<String> statuses, Integer page, Integer size, Long storeFilter) {
        List<String> effectiveStatuses = (statuses == null || statuses.isEmpty())
                ? List.of("WAITING", "COOKING", "FINISHED", "CUSTOMER_RECEIVED")
                : statuses;
        StoreScopeGuard.ListScope scope = storeScope == null ? null : storeScope.listScope(storeFilter, "kitchen ticket");
        StoreScopeGuard.QueryScope q = scope == null ? new StoreScopeGuard.QueryScope(false, java.util.Set.of(-1L), true)
                : storeScope.queryScope(scope);
        List<KitchenTicket> tickets;
        if (page == null && size == null) {
            tickets = kitchenTicketRepository.findScopedByStatusIn(effectiveStatuses, q.restrict(), q.storeIds(), q.includeUnassigned());
        } else {
            int safeSize = Math.min(Math.max(size == null ? LIST_DEFAULT_PAGE_SIZE : size, 1), LIST_MAX_PAGE_SIZE);
            int safePage = Math.max(page == null ? 0 : page, 0);
            tickets = kitchenTicketRepository
                    .findScopedPageByStatusIn(effectiveStatuses, q.restrict(), q.storeIds(), q.includeUnassigned(), PageRequest.of(safePage, safeSize))
                    .getContent();
        }
        if (scope != null) {
            // already narrowed by the query; in AUDIT mode this only counts (and logs) the rows of other stores that were shown
            tickets = storeScope.filterRows(scope, tickets, ticket -> SaleStores.idOf(ticket.getSale()));
        }
        return tickets.stream().map(this::toResponse).toList();
    }

    private KitchenTicket requireTicket(Long id) {
        KitchenTicket ticket = kitchenTicketRepository.findById(id)
                .orElseThrow(() -> new ApiException("Kitchen ticket not found"));
        // the caller may work on this ticket: its store is theirs (AUDIT logs, ENFORCE 403)
        if (storeScope != null) {
            storeScope.authorizeTicket(SaleStores.idOf(ticket.getSale()), "kitchen ticket " + id);
        }
        return ticket;
    }

    private void requireStatus(KitchenTicket ticket, String requiredStatus, String action) {
        if (!requiredStatus.equals(ticket.getStatus())) {
            throw new ApiException("Cannot " + action + " a kitchen ticket with status " + ticket.getStatus());
        }
    }

    private void requireStatusIn(KitchenTicket ticket, Set<String> allowedStatuses, String action) {
        if (!allowedStatuses.contains(ticket.getStatus())) {
            throw new ApiException("Cannot " + action + " a kitchen ticket with status " + ticket.getStatus());
        }
    }

    private List<KitchenTicketLine> snapshotLines(List<SaleLine> saleLines, KitchenTicket ticket) {
        return saleLines.stream().map(saleLine -> {
            KitchenTicketLine line = new KitchenTicketLine();
            line.setTicket(ticket);
            line.setProduct(saleLine.getProduct());
            line.setQuantity(saleLine.getQuantity());
            line.setModifierSummary(saleLine.getModifierSummary());
            line.setModifierData(saleLine.getModifierData());
            line.setNote(saleLine.getLineNote());
            line.setRoundId(saleLine.getRoundId());
            return line;
        }).toList();
    }

    private User currentActorOrNull() {
        return userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
    }

    private KitchenTicketDtos.KitchenTicketResponse toResponse(KitchenTicket ticket) {
        Sale sale = ticket.getSale();
        KitchenTicketDtos.KitchenTicketResponse resp = new KitchenTicketDtos.KitchenTicketResponse();
        resp.setId(ticket.getId());
        resp.setSaleId(sale.getId());
        resp.setSaleNumber(sale.getSaleNumber());
        resp.setTableId(sale.getTable() != null ? sale.getTable().getId() : null);
        resp.setTableNumber(sale.getTable() != null ? sale.getTable().getTableNumber() : null);
        resp.setWaitingNumber(sale.getDisplayName());
        com.kaknnea.pos.domain.Store ticketStore = SaleStores.of(sale);
        resp.setStoreId(ticketStore == null ? null : ticketStore.getId());
        resp.setStoreName(ticketStore == null ? null : ticketStore.getName());
        resp.setOrderSource(sale.getOrderSource());
        resp.setCreatedAt(ticket.getCreatedAt() != null ? ticket.getCreatedAt().toString() : null);
        resp.setCreatedByName(ticket.getCreatedBy() != null ? ticket.getCreatedBy().getFullName() : null);
        resp.setStatus(ticket.getStatus());
        resp.setCookingStartedAt(ticket.getCookingStartedAt() != null ? ticket.getCookingStartedAt().toString() : null);
        resp.setFinishedAt(ticket.getFinishedAt() != null ? ticket.getFinishedAt().toString() : null);
        resp.setCancelledAt(ticket.getCancelledAt() != null ? ticket.getCancelledAt().toString() : null);
        resp.setCustomerReceivedAt(ticket.getCustomerReceivedAt() != null ? ticket.getCustomerReceivedAt().toString() : null);
        resp.setLines(ticket.getLines().stream().map(line -> {
            KitchenTicketDtos.KitchenTicketLineResponse lr = new KitchenTicketDtos.KitchenTicketLineResponse();
            lr.setProductId(line.getProduct().getId());
            lr.setProductNameEn(line.getProduct().getNameEn());
            lr.setProductNameKm(line.getProduct().getNameKm());
            lr.setQuantity(line.getQuantity());
            lr.setModifierSummary(line.getModifierSummary());
            lr.setNote(line.getNote());
            lr.setRoundId(line.getRoundId());
            return lr;
        }).toList());
        return resp;
    }
}
