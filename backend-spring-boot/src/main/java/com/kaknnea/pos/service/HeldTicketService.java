package com.kaknnea.pos.service;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.PredefinedTicket;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.SaleLine;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.TicketOperationLog;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.HeldTicketDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CurrencySettingRepository;
import com.kaknnea.pos.repository.PredefinedTicketRepository;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.TableRepository;
import com.kaknnea.pos.repository.TicketOperationLogRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.util.DocumentNumberUtil;
import com.kaknnea.pos.util.SecurityUtil;
import com.kaknnea.pos.util.TaxCalculator;
import jakarta.transaction.Transactional;
import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.stream.Collectors;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

@Service
public class HeldTicketService {
    private static final Logger log = LoggerFactory.getLogger(HeldTicketService.class);
    private static final Set<String> OPEN_STATUSES = Set.of("HOLD", "IN_PROGRESS", "DRAFT");

    private final SaleRepository saleRepository;
    private final ProductRepository productRepository;
    private final CustomerRepository customerRepository;
    private final ShiftRepository shiftRepository;

    /** Store scope of held tickets (AUDIT / ENFORCE). Field-injected and optional so plain unit tests can build the service without it. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private StoreScopeGuard storeScope;
    private final TableRepository tableRepository;
    private final UserRepository userRepository;
    private final PredefinedTicketRepository predefinedTicketRepository;
    private final TicketOperationLogRepository ticketOperationLogRepository;
    private final DiningSessionService diningSessionService;
    private final CurrencySettingRepository currencySettingRepository;
    private final SaleService saleService;
    private final AuditService auditService;
    private final BusinessSettingsRepository businessSettingsRepository;
    private ObjectMapper objectMapper;

    /** Roles-release policy (optional so hand-built instances keep working without it). */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private PolicyGate policyGate;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.repository.KitchenTicketRepository kitchenTicketRepository;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.repository.PaymentRepository paymentRepository;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private QrOrderBroadcastService qrOrderBroadcastService;

    /**
     * Fallback used only before any {@link BusinessSettings} row exists —
     * same "sane number for a fresh install" role
     * {@code LoyaltyService#defaultEarnRate} plays for the loyalty
     * settings; the live, admin-editable value is
     * {@link BusinessSettings#getHeldTicketStaleTimeoutMinutes()}.
     */
    @Value("${app.held-ticket.stale-timeout-minutes:30}")
    private int defaultStaleTimeoutMinutes;

    public HeldTicketService(SaleRepository saleRepository,
            ProductRepository productRepository,
            CustomerRepository customerRepository,
            ShiftRepository shiftRepository,
            TableRepository tableRepository,
            UserRepository userRepository,
            PredefinedTicketRepository predefinedTicketRepository,
            TicketOperationLogRepository ticketOperationLogRepository,
            DiningSessionService diningSessionService,
            CurrencySettingRepository currencySettingRepository,
            SaleService saleService,
            AuditService auditService,
            BusinessSettingsRepository businessSettingsRepository,
            ObjectMapper objectMapper) {
        this.saleRepository = saleRepository;
        this.productRepository = productRepository;
        this.customerRepository = customerRepository;
        this.shiftRepository = shiftRepository;
        this.tableRepository = tableRepository;
        this.userRepository = userRepository;
        this.predefinedTicketRepository = predefinedTicketRepository;
        this.ticketOperationLogRepository = ticketOperationLogRepository;
        this.diningSessionService = diningSessionService;
        this.currencySettingRepository = currencySettingRepository;
        this.saleService = saleService;
        this.businessSettingsRepository = businessSettingsRepository;
        this.auditService = auditService;
        this.objectMapper = objectMapper;
    }

    public void setObjectMapper(ObjectMapper objectMapper) {
        this.objectMapper = objectMapper;
    }

    /** Test-only hook — {@code @Value} is never resolved outside a Spring context (e.g. plain Mockito unit tests). */
    public void setDefaultStaleTimeoutMinutes(int defaultStaleTimeoutMinutes) {
        this.defaultStaleTimeoutMinutes = defaultStaleTimeoutMinutes;
    }

    @Transactional
    public List<HeldTicketDtos.HeldTicketResponse> list(Long storeFilter, String terminalId, Long shiftId) {
        List<Sale> rows = saleRepository.findOpenTickets(shiftId).stream()
                .filter(sale -> matchesTerminal(sale, terminalId))
                .toList();
        if (storeScope != null) {
            // the caller's stores by default (AUDIT: everything, the excess logged); an owner / all-stores caller may filter or see all;
            // a ticket with no store is for owners and managers (ENFORCE)
            StoreScopeGuard.ListScope scope = storeScope.listScope(storeFilter, "held ticket");
            rows = storeScope.filterRows(scope, rows, HeldTicketService::storeIdOf);
            rows = storeScope.hideUnassigned(rows, HeldTicketService::storeIdOf);
        }
        return rows.stream().map(this::toHeldTicketResponse).toList();
    }

    /**
     * A new ticket records its store - the store sent, else the resolution order (bound device -> register -> store first, then the
     * caller's single store, then the only store); when none can be resolved, the store of its shift; else it stays without one. A
     * ticket that has none yet is given one the same way when it is next saved by someone who can say.
     */
    private void assignStoreIfMissing(Sale sale, Long sentStoreId) {
        if (sale.getStore() != null || storeScope == null) {
            return;
        }
        com.kaknnea.pos.domain.Store store = storeScope.storeForNewTicket(sentStoreId, "held ticket");
        if (store == null && sale.getShift() != null) {
            store = sale.getShift().getStore() != null ? sale.getShift().getStore()
                    : sale.getShift().getRegister() == null ? null : sale.getShift().getRegister().getStore();
        }
        sale.setStore(store);
    }

    /** The table with this number in the ticket's store (a number alone no longer names a table once two stores each have a "1"). */
    private RestaurantTable findTableByName(String name, Sale sale) {
        if (sale.getStore() != null) {
            List<RestaurantTable> inStore = tableRepository.findByStore_IdAndTableNumber(sale.getStore().getId(), name);
            if (!inStore.isEmpty()) {
                return inStore.get(0);
            }
        }
        return tableRepository.findByTableNumber(name).orElse(null);
    }

    /**
     * A ticket on a table belongs to the table's store: the caller must be allowed to use it (AUDIT logs, ENFORCE 403) and the ticket takes it.
     * A table with no store leaves the ticket's own store as it is.
     */
    private void alignStoreWithTable(Sale sale, RestaurantTable table) {
        if (table == null || table.getStore() == null) {
            return;
        }
        if (storeScope != null && !Objects.equals(storeIdOf(sale), table.getStore().getId())) {
            storeScope.authorize(table.getStore().getId(), "ticket on table " + table.getTableNumber());
        }
        sale.setStore(table.getStore());
    }

    private static Long storeIdOf(Sale sale) {
        return sale.getStore() == null ? null : sale.getStore().getId();
    }

    /** The caller may work on this ticket: its store is theirs (AUDIT logs, ENFORCE 403); a ticket with no store is for owners and managers. */
    private void authorizeTicket(Sale sale) {
        if (storeScope != null) {
            storeScope.authorizeTicket(storeIdOf(sale), "held ticket " + sale.getId());
        }
    }

    @Transactional
    public HeldTicketDtos.HeldTicketResponse getById(Long ticketId) {
        return toHeldTicketResponse(requireOpenTicket(ticketId));
    }

    @Transactional
    public HeldTicketDtos.HeldTicketResponse upsert(HeldTicketDtos.UpsertRequest request, Long idOverride) {
        Sale sale = idOverride == null
                ? resolveSaleForUpsert(request)
                : saleRepository.findById(idOverride).orElseThrow(() -> new ApiException("Ticket not found"));
        if (sale.getId() != null) {
            authorizeTicket(sale);
        }
        // Frozen once, only on the very first save of a brand-new ticket —
        // never on a later update to the same one (a ticket held, edited,
        // and re-held must keep showing the rate that was actually in
        // effect when it was first created, not whatever's in Settings by
        // the time it's finally paid). This is the POS product-grid "Hold"
        // path (POST /api/pos/open-tickets) — SaleService#create/
        // #createEstimate already do the equivalent for their own creation
        // paths; before this, a ticket created here never got a rate at
        // all, so its printed receipt/bill silently never showed one.
        if (sale.getId() == null) {
            sale.setExchangeRateKhr(
                    com.kaknnea.pos.util.ExchangeRateUtil.currentKhrRate(currencySettingRepository));
        }
        User currentActor = getCurrentActor();

        if (!OPEN_STATUSES.contains(sale.getStatus()) && sale.getId() != null) {
            throw new ApiException("Only open tickets can be updated");
        }
        // Every save of an existing ticket replaces ALL its lines (syncLinesFromRequest). Lines that stock moved for, or
        // that a delivery note points at, would lose that history (or fail on the delivery-note foreign key), so such a
        // ticket is refused here, before anything on it is changed.
        if (sale.getId() != null) {
            saleService.requireNoStockOrDeliveryHistory(sale.getLines(), "This ticket cannot be changed");
        }
        // A rejected order stays status HOLD (see SaleService#reject) even
        // though it's excluded from the session's billable total, so the
        // OPEN_STATUSES check above alone doesn't catch it once its table's
        // session has since been paid/credited and closed — check the
        // session directly so a closed tab can never receive another edit.
        if (sale.getId() != null && sale.getDiningSession() != null
                && "CLOSED".equals(sale.getDiningSession().getStatus())) {
            throw new ApiException("Cannot update this ticket — its dining session has already been closed");
        }

        sale.setStatus(normalizeOpenStatus(request.getStatus()));
        // Every path that reaches this method — hold, resume, and every
        // item/quantity/modifier edit the client persists (all of them
        // upsert the ticket's full current cart, there's no smaller-grained
        // endpoint) — counts as activity for the stale-ticket sweep (see
        // Sale#lastActivityAt, HeldTicketService#autoReleaseIfStillStale).
        // Harmless to also stamp it on a plain HOLD ticket that was never
        // resumed; the sweep only ever looks at IN_PROGRESS rows.
        sale.setLastActivityAt(Instant.now());
        sale.setDisplayName(request.getDisplayName());
        sale.setComment(request.getComment());
        sale.setTerminalId(request.getTerminalId());
        // Only overwritten when the client actually sends one — a blank
        // orderMode must not wipe whatever a QR/waiter ticket (or an
        // earlier hold) already recorded. Without this a ticket held with
        // no table had no order type at all, so its bill/receipt printed
        // no Dine In / Takeaway / Delivery row.
        if (request.getOrderMode() != null && !request.getOrderMode().isBlank()) {
            sale.setOrderMode(request.getOrderMode());
        }

        if (request.getCashierId() != null) {
            User cashier = userRepository.findById(request.getCashierId())
                    .orElseThrow(() -> new ApiException("Cashier not found"));
            sale.setCreatedBy(cashier);
        } else if (sale.getCreatedBy() == null) {
            sale.setCreatedBy(currentActor);
        }

        if (request.getShiftId() != null) {
            sale.setShift(requireUsableShift(request.getShiftId(), sale.getShift(), currentActor));
        } else if (sale.getShift() == null && currentActor != null) {
            // Informational (where the ticket was made); payment ownership is resolved when it is paid.
            sale.setShift(ShiftResolver.resolveReceivingShift(shiftRepository, currentActor, null, false));
        }

        assignStoreIfMissing(sale, request.getStoreId());

        if (request.getCustomerId() != null) {
            sale.setCustomer(customerRepository.findById(request.getCustomerId())
                    .orElseThrow(() -> new ApiException("Customer not found")));
        } else {
            sale.setCustomer(null);
        }

        if (request.getTableName() != null && !request.getTableName().isBlank()) {
            RestaurantTable newTable = findTableByName(request.getTableName(), sale);
            RestaurantTable previousTable = sale.getTable();
            boolean tableChanged = !Objects.equals(
                    newTable == null ? null : newTable.getId(),
                    previousTable == null ? null : previousTable.getId());

            // Skipped when the table already has an OPEN dining session —
            // that's not a conflict, it's this ticket joining that session
            // as another order (see the "Idempotent per table" comment on
            // getOrOpenActiveSession just below), exactly what the POS
            // "+ New Order" action on an occupied table's session card
            // relies on. Still enforced for a table with no open session,
            // which is the actual race this guards against: two terminals
            // both trying to seat a first order at the same table at once.
            if (tableChanged && newTable != null
                    && diningSessionService.findActiveSession(newTable.getId()).isEmpty()) {
                assertTableAvailable(newTable, sale.getId());
            }

            sale.setTable(newTable);
            alignStoreWithTable(sale, newTable);
            if (newTable != null) {
                // Idempotent per table — joins the table's already-open
                // session if one exists, opens a new one otherwise. Runs on
                // every save (not only tableChanged) so a ticket saved
                // again against the same table stays correctly linked.
                sale.setDiningSession(diningSessionService.getOrOpenActiveSession(newTable, currentActor));
            }

            if (tableChanged) {
                markTableOccupied(newTable);
                freeTableIfUnused(previousTable, sale.getId());
            }
        }
        if (request.getShiftId() == null && sale.getShift() == null && currentActor != null && sale.getStore() != null) {
            sale.setShift(ShiftResolver.resolveReceivingShift(shiftRepository, currentActor, sale.getStore().getId(), false));
        }

        if (request.getAssignedEmployeeId() != null) {
            sale.setAssignedEmployee(userRepository.findById(request.getAssignedEmployeeId())
                    .orElseThrow(() -> new ApiException("Assigned employee not found")));
        } else {
            sale.setAssignedEmployee(null);
        }

        if (request.getPredefinedTicketId() != null) {
            PredefinedTicket slot = predefinedTicketRepository.findById(request.getPredefinedTicketId())
                    .orElseThrow(() -> new ApiException("Predefined ticket not found"));
            assertSlotAvailable(slot.getId(), sale.getId());
            sale.setPredefinedTicket(slot);
        } else {
            sale.setPredefinedTicket(null);
        }

        // What the ticket carried before this save: only a RAISE of the discount needs a manager (see enforceHoldDiscount).
        BigDecimal previousDiscount = sale.getId() == null ? BigDecimal.ZERO : totalDiscountOf(sale);
        sale.setInvoiceDiscount(request.getInvoiceDiscount() == null ? BigDecimal.ZERO : request.getInvoiceDiscount());

        // Captured BEFORE syncLinesFromRequest mutates sale.getLines() —
        // the auto-void check right below needs to tell "you just deleted
        // the last line" apart from "this ticket already had zero lines
        // when this save started." A ticket restored from VOID (see
        // SaleService#restore) always starts at zero lines, and the very
        // first save after resuming it (restoreTicket's in_progress
        // marker, HeldTicketNotifier — frontend) sends back that same
        // empty snapshot before the cashier has added anything. Without
        // this guard, that save alone would immediately auto-void the
        // ticket right back, and the cashier's next Hold would then fail
        // with "Only open tickets can be updated" — before, this branch
        // fired on either case identically.
        boolean hadLinesBefore = sale.getId() != null && !sale.getLines().isEmpty();

        syncLinesFromRequest(sale, resolveRequestItems(request));

        if (hadLinesBefore && sale.getLines().isEmpty()) {
            // Every line was removed from an already-existing ticket (e.g.
            // deleted one by one down to nothing) rather than through the
            // explicit delete action — treat it the same as softDelete
            // instead of persisting an empty ticket that still counts as
            // "active" against its table for assertTableAvailable's
            // purposes, which otherwise leaves the table falsely claimed
            // (table shows AVAILABLE, ticket sits forever as IN_PROGRESS/
            // HOLD with nothing on it).
            RestaurantTable emptiedTable = sale.getTable();
            // Taking every line off a ticket that was sent to the kitchen or paid on is a void: same approval as deleting it.
            Long emptiedApprover = requireVoidApprovalIfGuarded(sale, request.getApprovalTokens());
            saleService.markVoided(sale, "All lines removed", emptiedApprover);
            sale.setStatus("VOID");
            sale.setClosedReason("VOID");
            Sale saved = saleRepository.save(sale);
            freeTableIfUnused(emptiedTable, saved.getId());
            logOperation(saved, "DELETE", null, Map.of("ticketId", saved.getId(), "closedReason", "EMPTIED_AUTO_VOID"));
            return toHeldTicketResponse(saved);
        }

        // Rejects the whole hold/edit (nothing saved yet) if a tracked
        // product's stock — after subtracting what every OTHER open Sale
        // already claims on it — can't cover this ticket's current lines.
        // This is the one order-entry path (unlike QrOrderService/
        // WaiterOrderService) that previously had no stock check at all, so
        // a table could be served food the register would then refuse to
        // ever let anyone pay for. sale.getId() is null for a brand-new
        // ticket and non-null when editing one already held — either way it
        // excludes this ticket's own claim from the "claimed by others"
        // total instead of counting it against itself.
        saleService.validateStockAvailableConsideringOpenOrders(sale);

        enforceHoldDiscount(sale, previousDiscount, request.getApprovalTokens());

        recalculateTotals(sale);

        Sale saved = saleRepository.save(sale);
        if (saved.getSaleNumber() == null || saved.getSaleNumber().isBlank()) {
            saved.setSaleNumber(numberFor(saved));
            saved = saleRepository.save(saved);
        }
        // Same SaleDiscount audit-row bookkeeping SaleService.create/update
        // already do — see recalculateTotals's doc comment for why this was
        // previously skipped for held/table tickets entirely.
        saleService.persistInvoiceDiscount(saved,
                saved.getInvoiceDiscount() == null ? BigDecimal.ZERO : saved.getInvoiceDiscount(),
                request.getDiscountReason());
        logOperation(saved, "UPSERT", null, Map.of("ticketId", saved.getId()));
        broadcastHeldTicketsUpdated(saved, "UPSERT");
        return toHeldTicketResponse(saved);
    }

    @Transactional
    public void softDelete(Long ticketId) {
        softDelete(ticketId, null, null);
    }

    /**
     * Deletes (voids) a held ticket; the row is kept as a voided record (sales.voided_at / voided_by_id / void_reason /
     * void_approver_id), never removed. A ticket that was sent to the kitchen or has a payment needs VOID_SALE or a manager's
     * approval token, plus a reason (ENFORCE refuses without; AUDIT mode lets it through and logs the violation). An empty or
     * never-sent ticket stays free to delete.
     */
    @Transactional
    public void softDelete(Long ticketId, String reason, String approvalToken) {
        Sale sale = requireOpenTicket(ticketId);
        // Voiding never restores stock; with stock or delivery history that would silently leave it deducted.
        saleService.requireNoStockOrDeliveryHistory(sale.getLines(), "This ticket cannot be deleted");
        Long approverId = null;
        if (voidNeedsApproval(sale)) {
            approverId = requireVoidApprovalIfGuarded(sale, approvalToken == null ? null : List.of(approvalToken));
            saleService.requireVoidReason(sale, reason);
        }
        RestaurantTable table = sale.getTable();
        sale.setStatus("VOID");
        sale.setClosedReason("VOID");
        saleService.markVoided(sale, reason, approverId);
        saleRepository.save(sale);
        freeTableIfUnused(table, sale.getId());
        Map<String, Object> after = new HashMap<>(Map.of("ticketId", ticketId, "closedReason", "VOID"));
        if (reason != null && !reason.isBlank()) {
            after.put("reason", reason);
        }
        if (approverId != null) {
            after.put("approverId", approverId);
        }
        logOperation(sale, "DELETE", null, after);
        broadcastHeldTicketsUpdated(sale, "VOID");
    }

    /** Sent to the kitchen (a kitchen ticket that was not cancelled) or paid on (any payment row or a paid amount). */
    boolean voidNeedsApproval(Sale sale) {
        if (sale.getId() == null) {
            return false;
        }
        boolean paid = (sale.getPaidAmount() != null && sale.getPaidAmount().signum() > 0)
                || (paymentRepository != null && paymentRepository.countBySaleId(sale.getId()) > 0);
        boolean sentToKitchen = kitchenTicketRepository != null
                && kitchenTicketRepository.findBySaleId(sale.getId()).filter(t -> !"CANCELLED".equals(t.getStatus())).isPresent();
        return paid || sentToKitchen;
    }

    /** The VOID_SALE rule for a ticket that needs it; returns the approving manager's id, or null. */
    private Long requireVoidApprovalIfGuarded(Sale sale, List<String> tokens) {
        if (policyGate == null || !voidNeedsApproval(sale)) {
            return null;
        }
        // the Dining & Tickets void right (or a legacy void right) lets the caller delete a sent / paid ticket alone
        if (policyGate.callerAny(DiningPermissions.TICKET_VOID)) {
            return null;
        }
        Long storeId = sale.getShift() != null && sale.getShift().getStore() != null ? sale.getShift().getStore().getId() : null;
        return policyGate.require(PolicyGate.Rule.VOID_WITHOUT_APPROVAL, tokens, sale.getId(),
                sale.getGrandTotal() == null ? BigDecimal.ZERO : sale.getGrandTotal(), storeId, sale.getId(),
                "delete of a held ticket that was sent to the kitchen or paid on").orElse(null);
    }

    /** Invoice discount plus every line's discount: the amount the store's discount limit is measured on. */
    private static BigDecimal totalDiscountOf(Sale sale) {
        BigDecimal total = sale.getInvoiceDiscount() == null ? BigDecimal.ZERO : sale.getInvoiceDiscount();
        for (SaleLine line : sale.getLines()) {
            if (line.getLineDiscount() != null) {
                total = total.add(line.getLineDiscount());
            }
        }
        return total;
    }

    /**
     * Holding a ticket is not a way round the discount limit. When this save RAISES the ticket's discount, the same rule as a
     * sale applies (DISCOUNT_APPLY up to the store limit, DISCOUNT_OVER_LIMIT beyond it, or a manager's token bound to the ticket's
     * total discount); a save that keeps or lowers the discount needs nothing, so a ticket approved once is not asked again.
     */
    private void enforceHoldDiscount(Sale sale, BigDecimal previousDiscount, List<String> tokens) {
        if (policyGate == null) {
            return;
        }
        BigDecimal discount = totalDiscountOf(sale).setScale(2, java.math.RoundingMode.HALF_UP);
        if (discount.compareTo(previousDiscount.setScale(2, java.math.RoundingMode.HALF_UP)) <= 0) {
            return;
        }
        BigDecimal gross = BigDecimal.ZERO;
        for (SaleLine line : sale.getLines()) {
            if (line.getUnitPrice() != null && line.getQuantity() != null) {
                gross = gross.add(line.getUnitPrice().multiply(line.getQuantity()));
            }
        }
        Long storeId = sale.getShift() != null && sale.getShift().getStore() != null ? sale.getShift().getStore().getId() : null;
        policyGate.requireDiscount(discount, gross, tokens, storeId, sale.getId(), "held ticket");
    }

    /**
     * Manager/admin recovery for a ticket stuck IN_PROGRESS because the
     * client that resumed it disappeared (refresh, crash, network drop,
     * device switch) before Hold/Pay/Clear ever ran — see the held-ticket
     * audit's "orphaned IN_PROGRESS ticket" failure scenario. Only reverses
     * the checkout marker (IN_PROGRESS -> HOLD); lines, totals and payment
     * state are untouched, so the ticket reappears in every terminal's Held
     * Tickets list exactly as the disappeared client left it. Row-locked
     * (findByIdForUpdate) so this can't race a cashier's own in-flight
     * upsert (e.g. that same terminal reconnecting and re-holding/paying it
     * at the same moment) into an inconsistent state.
     */
    @Transactional
    public HeldTicketDtos.HeldTicketResponse release(Long ticketId, HeldTicketDtos.ReleaseRequest request) {
        Sale sale = saleRepository.findByIdForUpdate(ticketId)
                .orElseThrow(() -> new ApiException("Ticket not found"));
        authorizeTicket(sale);
        if (!"IN_PROGRESS".equals(sale.getStatus())) {
            throw new ApiException(
                    "Only an in-progress ticket can be released — this ticket is " + sale.getStatus());
        }

        String previousStatus = sale.getStatus();
        User actor = getCurrentActor();
        String reason = request == null ? null : request.getReason();

        sale.setStatus("HOLD");
        // Cleared, not left stale — see Sale#lastActivityAt's doc comment:
        // it only means something while IN_PROGRESS, and a stale leftover
        // value here would make a ticket look immediately re-eligible for
        // the automatic sweep the instant it's next resumed.
        sale.setLastActivityAt(null);
        Sale saved = saleRepository.save(sale);

        Map<String, Object> after = new HashMap<>(Map.of("ticketId", saved.getId(), "status", saved.getStatus()));
        if (reason != null && !reason.isBlank()) {
            after.put("reason", reason);
        }
        auditService.log(actor, "RELEASE_IN_PROGRESS_TICKET", "Sale", String.valueOf(saved.getId()),
                Map.of("ticketId", ticketId, "status", previousStatus), after);
        logOperation(saved, "RELEASE", null,
                Map.of("ticketId", saved.getId(), "previousStatus", previousStatus,
                        "reason", reason == null ? "" : reason));
        broadcastHeldTicketsUpdated(saved, "RELEASE");

        return toHeldTicketResponse(saved);
    }

    /**
     * Read-only candidate list for the scheduled sweep
     * ({@link HeldTicketStaleReleaseScheduler}) — deliberately just IDs, not
     * full entities: each candidate is re-verified fresh, under its own row
     * lock, in {@link #autoReleaseIfStillStale} rather than acted on based
     * on this snapshot, which could already be out of date by the time the
     * sweep gets to it.
     */
    @Transactional
    public List<Long> findStaleInProgressTicketIds(Instant cutoff) {
        return saleRepository.findStaleInProgressTicketIds(cutoff);
    }

    /**
     * The configured IN_PROGRESS staleness timeout (Settings -> POS,
     * {@link BusinessSettings#getHeldTicketStaleTimeoutMinutes()}) — same
     * "DB-backed with a sane fresh-install fallback" pattern
     * {@link LoyaltyService#earnRate()} uses, so a brand-new install still
     * gets a safe default before any settings row exists.
     */
    public int staleTimeoutMinutes() {
        BusinessSettings settings = businessSettingsRepository.findFirstByOrderByIdAsc().orElse(null);
        return settings == null ? defaultStaleTimeoutMinutes : settings.getHeldTicketStaleTimeoutMinutes();
    }

    /** Per-store settings (optional so hand-built unit-test instances keep working). */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private SettingsResolver settingsResolver;

    /** The timeout of one store: its own value, else the company's ({@link #staleTimeoutMinutes()}); no store: the company's. */
    public int staleTimeoutMinutes(Long storeId) {
        if (storeId == null || settingsResolver == null) {
            return staleTimeoutMinutes();
        }
        Object own = settingsResolver.storeValue(SettingKey.HELD_TICKET_STALE_TIMEOUT_MINUTES, storeId);
        return own instanceof Number n && n.intValue() > 0 ? n.intValue() : staleTimeoutMinutes();
    }

    /** The shortest timeout any store has: the sweep's first, coarse cut-off (each ticket is then re-checked against its own store's). */
    public int shortestStaleTimeoutMinutes() {
        int shortest = staleTimeoutMinutes();
        if (settingsResolver != null) {
            for (Number n : settingsResolver.allStoreValues(SettingKey.HELD_TICKET_STALE_TIMEOUT_MINUTES)) {
                if (n.intValue() > 0) {
                    shortest = Math.min(shortest, n.intValue());
                }
            }
        }
        return shortest;
    }

    /**
     * Automatic counterpart to {@link #release} — recovers a ticket stuck
     * IN_PROGRESS because the terminal that resumed it disappeared
     * (refresh, crash, network drop, device switch, staff walked away)
     * before Hold/Pay/Clear ever ran, instead of leaving it locked until a
     * manager notices and releases it by hand.
     *
     * <p>Concurrency: [ticketId] is only ever a candidate from {@link
     * #findStaleInProgressTicketIds}'s earlier, unlocked snapshot query —
     * by the time this method actually runs, that snapshot may already be
     * wrong (the cashier reconnected and re-held/edited/paid it, or a
     * manager already released it by hand). {@code findByIdForUpdate} takes
     * the same row lock {@link #release} does, so the two can never
     * interleave into a half-applied state; re-checking both {@code
     * status} and {@code lastActivityAt} again here, AFTER acquiring that
     * lock, is what actually prevents releasing a ticket the cashier just
     * touched — the earlier candidate query result is never trusted on its
     * own. If the ticket is no longer IN_PROGRESS (already paid, held,
     * voided, or already released — manually or by a previous sweep tick)
     * this is a silent, safe no-op, not an error: exactly what "manager
     * release and automatic cleanup happen at the same time" needs to
     * degrade into.
     *
     * @return true if this call actually released the ticket; false for
     *         any no-op (not found, already left IN_PROGRESS, or no longer
     *         actually stale) — lets the scheduler log an accurate count
     *         instead of just "didn't throw".
     */
    @Transactional
    public boolean autoReleaseIfStillStale(Long ticketId, Instant cutoff) {
        Sale sale = saleRepository.findByIdForUpdate(ticketId).orElse(null);
        if (sale == null || !"IN_PROGRESS".equals(sale.getStatus())) {
            return false;
        }
        Instant lastActivityAt = sale.getLastActivityAt();
        // the cut-off the sweep passes is the shortest of all stores'; this ticket's own store may allow longer
        Long ticketStoreId = sale.getStore() == null ? null : sale.getStore().getId();
        int ownTimeout = staleTimeoutMinutes(ticketStoreId);
        if (ownTimeout > shortestStaleTimeoutMinutes() && lastActivityAt != null) {
            cutoff = java.time.Instant.now().minus(java.time.Duration.ofMinutes(ownTimeout));
        }
        if (lastActivityAt == null || !lastActivityAt.isBefore(cutoff)) {
            // Touched again since the candidate query ran (or never had an
            // activity timestamp at all, e.g. mid-resume right now) — no
            // longer actually stale.
            return false;
        }

        sale.setStatus("HOLD");
        sale.setLastActivityAt(null);
        Sale saved = saleRepository.save(sale);

        auditService.log(systemActor(), "AUTO_RELEASE_STALE_TICKET", "Sale", String.valueOf(saved.getId()),
                Map.of("ticketId", ticketId, "status", "IN_PROGRESS"),
                Map.of("ticketId", saved.getId(), "status", saved.getStatus(),
                        "reason", "No activity for " + staleTimeoutMinutes(ticketStoreId) + " minutes"));
        logOperation(saved, "AUTO_RELEASE", null,
                Map.of("ticketId", saved.getId(), "previousStatus", "IN_PROGRESS"));
        broadcastHeldTicketsUpdated(saved, "AUTO_RELEASE");
        return true;
    }

    @Transactional
    public List<Long> findAbandonedDraftIds(Instant cutoff) {
        return saleRepository.findAbandonedDraftIds(cutoff);
    }

    /**
     * Voids an unpaid DRAFT sale that was created by tapping Charge but never
     * paid (payment cancelled, app closed, network drop) and frees its table
     * if nothing else holds it. Re-verified under a row lock — the candidate
     * list may be stale, e.g. the cashier finished paying it meanwhile.
     *
     * @return true if this call voided the sale; false for any safe no-op.
     */
    @Transactional
    public boolean autoVoidAbandonedDraft(Long saleId, Instant cutoff) {
        Sale sale = saleRepository.findByIdForUpdate(saleId).orElse(null);
        if (sale == null || !"DRAFT".equals(sale.getStatus())) {
            return false;
        }
        if (sale.getPaidAmount() != null && sale.getPaidAmount().compareTo(BigDecimal.ZERO) > 0) {
            return false;
        }
        Instant lastTouched = sale.getUpdatedAt() != null ? sale.getUpdatedAt() : sale.getCreatedAt();
        if (lastTouched == null || !lastTouched.isBefore(cutoff)) {
            return false;
        }
        // A draft that stock moved for, or that a delivery note points at, cannot be voided by a background job: the
        // stock could not be restored reliably. Leave it as it is for a person to resolve; the sweep carries on.
        if (saleService.hasStockOrDeliveryHistory(sale.getLines())) {
            log.warn("Abandoned-draft sweep skipped sale #{}: it has stock or delivery history, so it cannot be voided "
                    + "automatically", saleId);
            return false;
        }

        RestaurantTable table = sale.getTable();
        sale.setStatus("VOID");
        sale.setClosedReason("VOID");
        sale.setNote("Voided automatically: unpaid draft abandoned at checkout");
        Sale saved = saleRepository.save(sale);
        freeTableIfUnused(table, saved.getId());

        auditService.log(systemActor(), "AUTO_VOID_ABANDONED_DRAFT", "Sale", String.valueOf(saved.getId()),
                Map.of("ticketId", saleId, "status", "DRAFT"),
                Map.of("ticketId", saved.getId(), "status", saved.getStatus()));
        logOperation(saved, "AUTO_VOID", null, Map.of("ticketId", saved.getId(), "previousStatus", "DRAFT"));
        return true;
    }

    /**
     * Actor recorded for a scheduled (unauthenticated) action's AuditLog
     * entry. {@code audit_logs.actor_id} is a hard {@code NOT NULL} FK in
     * the schema (see V1__init.sql) — unlike {@code ticket_operation_log},
     * which already allows a null actor — so a bare {@code null} here
     * throws a {@code DataIntegrityViolationException} and rolls back the
     * whole release inside the same transaction. Resolves to the
     * SYSTEM_ADMIN account V95__add_system_admin_user.sql already seeds for
     * exactly this kind of platform-level action, rather than adding a new
     * seeding mechanism or relaxing the column.
     */
    private User systemActor() {
        return userRepository.findByEmail("system.admin@kaknnea.local").orElse(null);
    }

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private KitchenTicketService kitchenTicketService;

    @Transactional
    public HeldTicketDtos.SplitResponse split(Long ticketId, HeldTicketDtos.SplitRequest request) {
        if (request.getIdempotencyKey() != null && !request.getIdempotencyKey().isBlank()) {
            TicketOperationLog existing = ticketOperationLogRepository
                    .findFirstByActionAndIdempotencyKeyOrderByIdDesc("SPLIT", request.getIdempotencyKey())
                    .orElse(null);
            if (existing != null) {
                // Full split voids the source ticket, so replay must load by ID rather than requireOpenTicket.
                Sale replayOriginal = saleRepository.findById(ticketId)
                        .orElseThrow(() -> new ApiException("Ticket not found"));
                HeldTicketDtos.SplitResponse replay = new HeldTicketDtos.SplitResponse();
                replay.setOriginalTicket(toHeldTicketResponse(replayOriginal));
                replay.setCreatedTickets(List.of());
                replay.setOperationId(existing.getId());
                return replay;
            }
        }

        Sale source = requireOpenTicket(ticketId);
        BigDecimal originalSourceSubtotal = source.getLines().stream()
                .map(SaleLine::getLineTotal)
                .reduce(BigDecimal.ZERO, BigDecimal::add);
        BigDecimal originalInvoiceDiscount = source.getInvoiceDiscount() == null
                ? BigDecimal.ZERO : source.getInvoiceDiscount();
        BigDecimal remainingInvoiceDiscount = originalInvoiceDiscount;
        // Only the lines this request actually moves are touched, so only they are checked - before anything is changed
        // (the loop below edits the source lines as it goes). An unknown line id is left for the loop to report.
        List<SaleLine> linesToMove = new ArrayList<>();
        for (HeldTicketDtos.SplitTargetRequest targetRequest : request.getTargets()) {
            for (HeldTicketDtos.SplitLineRequest move : targetRequest.getItems()) {
                source.getLines().stream()
                        .filter(line -> Objects.equals(line.getId(), move.getLineId()))
                        .findFirst()
                        .ifPresent(linesToMove::add);
            }
        }
        saleService.requireNoStockOrDeliveryHistory(linesToMove, "This ticket cannot be split");
        List<HeldTicketDtos.HeldTicketResponse> createdTickets = new ArrayList<>();

        for (HeldTicketDtos.SplitTargetRequest targetRequest : request.getTargets()) {
            Sale target = new Sale();
            target.setStatus("HOLD");
            target.setCreatedBy(source.getCreatedBy());
            target.setShift(source.getShift());
            target.setStore(source.getStore());
            target.setCustomer(source.getCustomer());
            target.setTable(source.getTable());
            target.setDiningSession(source.getDiningSession());
            // Preserve acceptanceStatus so splitting a SUBMITTED/REJECTED QR/Waiter order never promotes it to billable (H-08).
            target.setAcceptanceStatus(source.getAcceptanceStatus());
            target.setAcceptedAt(source.getAcceptedAt());
            target.setTaxRate(source.getTaxRate());
            target.setGlobalTaxEnabled(source.isGlobalTaxEnabled());
            target.setTaxMode(source.getTaxMode());
            target.setCreditTermDays(source.getCreditTermDays());
            target.setDisplayName(targetRequest.getNewTicketName());
            target.setTerminalId(source.getTerminalId());
            target.setComment(source.getComment());
            target.setSubtotal(BigDecimal.ZERO);
            target.setDiscountAmount(BigDecimal.ZERO);
            target.setTaxAmount(BigDecimal.ZERO);
            target.setGrandTotal(BigDecimal.ZERO);
            target.setTotalAmount(BigDecimal.ZERO);
            target.setPaidAmount(BigDecimal.ZERO);
            target.setChangeAmount(BigDecimal.ZERO);

            if (targetRequest.getPredefinedTicketId() != null) {
                PredefinedTicket slot = predefinedTicketRepository.findById(targetRequest.getPredefinedTicketId())
                        .orElseThrow(() -> new ApiException("Predefined ticket not found"));
                assertSlotAvailable(slot.getId(), null);
                target.setPredefinedTicket(slot);
            }

            List<SaleLine> targetLines = new ArrayList<>();
            for (HeldTicketDtos.SplitLineRequest move : targetRequest.getItems()) {
                SaleLine sourceLine = source.getLines().stream()
                        .filter(line -> Objects.equals(line.getId(), move.getLineId()))
                        .findFirst()
                        .orElseThrow(() -> new ApiException("Source line not found: " + move.getLineId()));

                if (move.getQty().compareTo(BigDecimal.ZERO) <= 0 || move.getQty().compareTo(sourceLine.getQuantity()) > 0) {
                    throw new ApiException("Invalid split quantity for line " + move.getLineId());
                }
                // Same rule as every user-entered quantity: at most 3 decimals (never rounded), and the sale unit's
                // whole-number rule.
                QuantityMath.requireEntryQuantity(move.getQty(), "Split quantity for line " + move.getLineId(), true, null);
                QuantityMath.requireUnitQuantity(move.getQty(), "Split quantity for line " + move.getLineId(),
                        ProductUnitRules.saleAllowsFraction(sourceLine.getProduct()));

                BigDecimal originalQty = sourceLine.getQuantity();
                BigDecimal ratio = move.getQty().divide(originalQty, 8, RoundingMode.HALF_UP);
                BigDecimal moveDiscount = sourceLine.getLineDiscount().multiply(ratio).setScale(2, RoundingMode.HALF_UP);

                SaleLine moved = new SaleLine();
                moved.setSale(target);
                moved.setProduct(sourceLine.getProduct());
                moved.setQuantity(move.getQty());
                moved.setUnitPrice(sourceLine.getUnitPrice());
                moved.setLineDiscount(moveDiscount);
                moved.setTaxEnabled(sourceLine.isTaxEnabled());
                moved.setTaxRate(sourceLine.getTaxRate());
                moved.setLineNote(sourceLine.getLineNote());
                moved.setModifierSummary(sourceLine.getModifierSummary());
                moved.setModifierData(sourceLine.getModifierData());
                moved.setRoundId(sourceLine.getRoundId());
                moved.setLineTotal(sourceLine.getUnitPrice().multiply(move.getQty()).subtract(moveDiscount));
                targetLines.add(moved);

                BigDecimal remainingQty = originalQty.subtract(move.getQty());
                if (remainingQty.compareTo(BigDecimal.ZERO) == 0) {
                    source.getLines().remove(sourceLine);
                } else {
                    sourceLine.setQuantity(remainingQty);
                    sourceLine.setLineDiscount(sourceLine.getLineDiscount().subtract(moveDiscount));
                    sourceLine.setLineTotal(sourceLine.getUnitPrice().multiply(remainingQty)
                            .subtract(sourceLine.getLineDiscount()));
                }
            }

            target.getLines().clear();
            target.getLines().addAll(targetLines);
            if (originalInvoiceDiscount.signum() > 0 && originalSourceSubtotal.signum() > 0
                    && remainingInvoiceDiscount.signum() > 0) {
                BigDecimal targetSub = targetLines.stream()
                        .map(SaleLine::getLineTotal)
                        .reduce(BigDecimal.ZERO, BigDecimal::add);
                BigDecimal share = source.getLines().isEmpty()
                        ? remainingInvoiceDiscount
                        : originalInvoiceDiscount.multiply(targetSub)
                                .divide(originalSourceSubtotal, 2, RoundingMode.HALF_UP)
                                .min(remainingInvoiceDiscount);
                target.setInvoiceDiscount(share);
                remainingInvoiceDiscount = remainingInvoiceDiscount.subtract(share);
            }
            recalculateTotals(target);
            Sale created = saleRepository.save(target);
            created.setSaleNumber(numberFor(created));
            created = saleRepository.save(created);
            createdTickets.add(toHeldTicketResponse(created));
        }

        if (source.getLines().isEmpty()) {
            source.setInvoiceDiscount(BigDecimal.ZERO);
            source.setStatus("VOID");
            source.setClosedReason("VOID");
            if (kitchenTicketService != null) {
                kitchenTicketService.cancelBySaleIdIfActive(source.getId());
            }
        } else if (originalInvoiceDiscount.signum() > 0) {
            source.setInvoiceDiscount(remainingInvoiceDiscount);
        }
        recalculateTotals(source);
        Sale sourceSaved = saleRepository.save(source);
        Long operationId = logOperation(sourceSaved, "SPLIT", request.getIdempotencyKey(),
                Map.of("ticketId", ticketId, "createdCount", createdTickets.size()));
        broadcastHeldTicketsUpdated(sourceSaved, "SPLIT");

        HeldTicketDtos.SplitResponse response = new HeldTicketDtos.SplitResponse();
        response.setOriginalTicket(toHeldTicketResponse(sourceSaved));
        response.setCreatedTickets(createdTickets);
        response.setOperationId(operationId);
        return response;
    }

    @Transactional
    public HeldTicketDtos.MergeResponse merge(HeldTicketDtos.MergeRequest request) {
        if (request.getIdempotencyKey() != null && !request.getIdempotencyKey().isBlank()) {
            TicketOperationLog existing = ticketOperationLogRepository
                    .findFirstByActionAndIdempotencyKeyOrderByIdDesc("MERGE", request.getIdempotencyKey())
                    .orElse(null);
            if (existing != null) {
                Sale target = requireOpenTicket(request.getTargetTicketId());
                HeldTicketDtos.MergeResponse replay = new HeldTicketDtos.MergeResponse();
                replay.setTargetTicket(toHeldTicketResponse(target));
                replay.setMergedSourceIds(List.of());
                replay.setOperationId(existing.getId());
                return replay;
            }
        }

        Sale target = requireOpenTicket(request.getTargetTicketId());
        Set<Long> dedup = new HashSet<>(request.getSourceTicketIds());
        dedup.remove(target.getId());
        if (dedup.isEmpty()) {
            throw new ApiException("At least one source ticket is required");
        }

        // Merging empties every source ticket (its lines are cleared and it is voided), so every source is checked before
        // the first one is touched. The target only receives new lines and is not at risk.
        Long targetStoreId = SaleStores.idOf(target);
        String targetAcceptance = target.getAcceptanceStatus() == null ? "" : target.getAcceptanceStatus().trim().toUpperCase();
        for (Long sourceId : dedup) {
            Sale source = requireOpenTicket(sourceId);
            Long sourceStoreId = SaleStores.idOf(source);
            if (targetStoreId != null && sourceStoreId != null && !targetStoreId.equals(sourceStoreId)) {
                throw new ApiException("Cannot merge tickets from different stores");
            }
            String sourceAcceptance = source.getAcceptanceStatus() == null ? "" : source.getAcceptanceStatus().trim().toUpperCase();
            if ("SUBMITTED".equals(sourceAcceptance) || "REJECTED".equals(sourceAcceptance)) {
                throw new ApiException("Cannot merge an unaccepted or rejected order (ticket #" + sourceId + ")");
            }
            if ("SUBMITTED".equals(targetAcceptance) || "REJECTED".equals(targetAcceptance)) {
                throw new ApiException("Cannot merge into an unaccepted or rejected order");
            }
            saleService.requireNoStockOrDeliveryHistory(source.getLines(),
                    "These tickets cannot be merged");
        }

        List<Long> mergedIds = new ArrayList<>();
        BigDecimal mergedInvoiceDiscount = target.getInvoiceDiscount() == null ? BigDecimal.ZERO : target.getInvoiceDiscount();
        for (Long sourceId : dedup) {
            Sale source = requireOpenTicket(sourceId);
            if (source.getInvoiceDiscount() != null && source.getInvoiceDiscount().signum() > 0) {
                mergedInvoiceDiscount = mergedInvoiceDiscount.add(source.getInvoiceDiscount());
            }
            for (SaleLine line : source.getLines()) {
                SaleLine moved = new SaleLine();
                moved.setSale(target);
                moved.setProduct(line.getProduct());
                moved.setQuantity(line.getQuantity());
                moved.setUnitPrice(line.getUnitPrice());
                moved.setLineDiscount(line.getLineDiscount());
                moved.setTaxEnabled(line.isTaxEnabled());
                moved.setTaxRate(line.getTaxRate());
                moved.setLineNote(line.getLineNote());
                moved.setModifierSummary(line.getModifierSummary());
                moved.setModifierData(line.getModifierData());
                moved.setRoundId(line.getRoundId());
                moved.setLineTotal(line.getLineTotal());
                target.getLines().add(moved);
            }
            source.getLines().clear();
            source.setInvoiceDiscount(BigDecimal.ZERO);
            source.setStatus("VOID");
            source.setClosedReason("MERGED");
            if (kitchenTicketService != null) {
                kitchenTicketService.cancelBySaleIdIfActive(source.getId());
            }
            recalculateTotals(source);
            saleRepository.save(source);
            mergedIds.add(sourceId);
        }

        target.setInvoiceDiscount(mergedInvoiceDiscount);
        recalculateTotals(target);
        Sale savedTarget = saleRepository.save(target);
        Long operationId = logOperation(savedTarget, "MERGE", request.getIdempotencyKey(),
                Map.of("targetTicketId", target.getId(), "sourceTicketIds", mergedIds));
        broadcastHeldTicketsUpdated(savedTarget, "MERGE");

        HeldTicketDtos.MergeResponse response = new HeldTicketDtos.MergeResponse();
        response.setTargetTicket(toHeldTicketResponse(savedTarget));
        response.setMergedSourceIds(mergedIds);
        response.setOperationId(operationId);
        return response;
    }

    @Transactional
    public HeldTicketDtos.MoveResponse move(Long ticketId, HeldTicketDtos.MoveRequest request) {
        Sale ticket = requireOpenTicket(ticketId);
        PredefinedTicket slot = predefinedTicketRepository.findById(request.getTargetPredefinedTicketId())
                .orElseThrow(() -> new ApiException("Predefined ticket not found"));
        assertSlotAvailable(slot.getId(), ticketId);
        ticket.setPredefinedTicket(slot);
        Sale saved = saleRepository.save(ticket);
        Long operationId = logOperation(saved, "MOVE", null,
                Map.of("ticketId", ticketId, "predefinedTicketId", slot.getId()));
        broadcastHeldTicketsUpdated(saved, "MOVE");

        HeldTicketDtos.MoveResponse response = new HeldTicketDtos.MoveResponse();
        response.setTicket(toHeldTicketResponse(saved));
        response.setOperationId(operationId);
        return response;
    }

    @Transactional
    public HeldTicketDtos.AssignResponse assign(Long ticketId, HeldTicketDtos.AssignRequest request) {
        Sale ticket = requireOpenTicket(ticketId);
        User assignee = null;
        if (request.getAssignedEmployeeId() != null) {
            assignee = userRepository.findById(request.getAssignedEmployeeId())
                    .orElseThrow(() -> new ApiException("Assigned employee not found"));
        }
        ticket.setAssignedEmployee(assignee);
        Sale saved = saleRepository.save(ticket);
        Long operationId = logOperation(saved, "ASSIGN", null,
                Map.of("ticketId", ticketId, "assignedEmployeeId", request.getAssignedEmployeeId()));
        broadcastHeldTicketsUpdated(saved, "ASSIGN");

        HeldTicketDtos.AssignResponse response = new HeldTicketDtos.AssignResponse();
        response.setTicket(toHeldTicketResponse(saved));
        response.setOperationId(operationId);
        return response;
    }

    private void broadcastHeldTicketsUpdated(Sale sale, String action) {
        if (qrOrderBroadcastService != null) {
            qrOrderBroadcastService.broadcastHeldTicketsUpdated(sale, action);
        }
    }

    @Transactional
    public List<HeldTicketDtos.PredefinedTicketResponse> listPredefined(Long storeFilter, String terminalId) {
        return scopedSlots(storeFilter, terminalId).stream().map(this::toPredefinedResponse).toList();
    }

    /** The active slots of the caller's stores (an owner / all-stores caller: all, or the one filtered), for one terminal if given. */
    private List<PredefinedTicket> scopedSlots(Long storeFilter, String terminalId) {
        List<PredefinedTicket> rows = predefinedTicketRepository.findByActiveTrueOrderBySortOrderAscIdAsc().stream()
                .filter(slot -> terminalId == null || terminalId.isBlank() || terminalId.equals(slot.getTerminalId()))
                .toList();
        if (storeScope != null) {
            StoreScopeGuard.ListScope scope = storeScope.listScope(storeFilter, "predefined ticket");
            rows = storeScope.filterRows(scope, rows, HeldTicketService::slotStoreId);
            rows = storeScope.hideUnassigned(rows, HeldTicketService::slotStoreId);
        } else if (storeFilter != null) {
            rows = rows.stream().filter(slot -> storeFilter.equals(slotStoreId(slot))).toList();
        }
        return rows;
    }

    private static Long slotStoreId(PredefinedTicket slot) {
        return slot.getStore() == null ? null : slot.getStore().getId();
    }

    @Transactional
    public HeldTicketDtos.PredefinedTicketResponse createPredefined(HeldTicketDtos.PredefinedTicketRequest request) {
        PredefinedTicket slot = new PredefinedTicket();
        slot.setStore(slotStore(request));
        slot.setTerminalId(request.getTerminalId());
        slot.setName(request.getName());
        slot.setSortOrder(request.getSortOrder());
        slot.setActive(request.getActive() == null || request.getActive());
        return toPredefinedResponse(predefinedTicketRepository.save(slot));
    }

    @Transactional
    public HeldTicketDtos.PredefinedTicketResponse updatePredefined(Long id, HeldTicketDtos.PredefinedTicketRequest request) {
        PredefinedTicket slot = predefinedTicketRepository.findById(id)
                .orElseThrow(() -> new ApiException("Predefined ticket not found"));
        if (storeScope != null) {
            storeScope.authorizeTicket(slotStoreId(slot), "predefined ticket " + id);
        }
        slot.setStore(slotStore(request));
        slot.setTerminalId(request.getTerminalId());
        slot.setName(request.getName());
        slot.setSortOrder(request.getSortOrder());
        slot.setActive(request.getActive() == null || request.getActive());
        return toPredefinedResponse(predefinedTicketRepository.save(slot));
    }

    /** The store a slot is saved for: the one sent, authorized for the caller (AUDIT logs, ENFORCE 403). */
    private com.kaknnea.pos.domain.Store slotStore(HeldTicketDtos.PredefinedTicketRequest request) {
        if (storeScope == null) {
            throw new ApiException("Store scope is not available");
        }
        return storeScope.resolveForWrite(request.getStoreId(), "predefined ticket");
    }

    @Transactional
    public void deletePredefined(Long id) {
        PredefinedTicket slot = predefinedTicketRepository.findById(id)
                .orElseThrow(() -> new ApiException("Predefined ticket not found"));
        if (storeScope != null) {
            storeScope.authorizeTicket(slotStoreId(slot), "predefined ticket " + id);
        }
        long count = saleRepository.countActiveByPredefinedTicketId(slot.getId());
        if (count > 0) {
            throw new ApiException("Cannot delete occupied predefined ticket");
        }
        predefinedTicketRepository.delete(slot);
    }

    @Transactional
    public List<HeldTicketDtos.OccupancyResponse> occupancy(Long storeFilter, String terminalId) {
        List<PredefinedTicket> slots = scopedSlots(storeFilter, terminalId);
        List<Sale> activeTickets = saleRepository.findOpenTickets(null).stream()
                .filter(sale -> sale.getPredefinedTicket() != null)
                .toList();

        Map<Long, Sale> occupied = activeTickets.stream()
                .collect(Collectors.toMap(s -> s.getPredefinedTicket().getId(), s -> s, (a, b) -> a));

        return slots.stream().map(slot -> {
            Sale ticket = occupied.get(slot.getId());
            HeldTicketDtos.OccupancyResponse row = new HeldTicketDtos.OccupancyResponse();
            row.setPredefinedTicketId(slot.getId());
            row.setName(slot.getName());
            row.setOccupied(ticket != null);
            row.setTicketId(ticket == null ? null : ticket.getId());
            row.setTicketCode(ticket == null ? null : defaultCode(ticket));
            return row;
        }).toList();
    }

    private Sale resolveSaleForUpsert(HeldTicketDtos.UpsertRequest request) {
        if (request.getId() != null) {
            return saleRepository.findById(request.getId()).orElseThrow(() -> new ApiException("Ticket not found"));
        }
        Sale sale = new Sale();
        sale.setStatus(normalizeOpenStatus(request.getStatus()));
        sale.setSubtotal(BigDecimal.ZERO);
        sale.setDiscountAmount(BigDecimal.ZERO);
        sale.setTaxRate(0);
        sale.setTaxAmount(BigDecimal.ZERO);
        sale.setGrandTotal(BigDecimal.ZERO);
        sale.setTotalAmount(BigDecimal.ZERO);
        sale.setPaidAmount(BigDecimal.ZERO);
        sale.setChangeAmount(BigDecimal.ZERO);
        return sale;
    }

    /** The terminal filter of the list (the store is scoped by the ticket's own store, see {@link #list}). */
    private boolean matchesTerminal(Sale sale, String terminalId) {
        if (terminalId == null || terminalId.isBlank()) {
            return true;
        }
        if (sale.getTerminalId() != null) {
            return sale.getTerminalId().equals(terminalId);
        }
        String scopedTerminal = sale.getPredefinedTicket() == null ? null : sale.getPredefinedTicket().getTerminalId();
        return scopedTerminal == null || scopedTerminal.equals(terminalId);
    }

    private void syncLinesFromRequest(Sale sale, List<HeldTicketDtos.LineRequest> items) {
        List<SaleLine> updatedLines = new ArrayList<>();
        // Every line is stamped with, and the sale records, the Global Tax
        // switch as it is right now — see TaxCalculator#stampFromProduct.
        TaxCalculator.TaxContext taxContext = TaxCalculator.TaxContext.resolve(businessSettingsRepository);
        sale.setGlobalTaxEnabled(taxContext.mode() != TaxCalculator.TaxMode.NONE);
        sale.setTaxMode(taxContext.mode().name());
        for (HeldTicketDtos.LineRequest req : items) {
            Product product = productRepository.findById(req.getProduct().getId())
                    .orElseThrow(() -> new ApiException("Product not found: " + req.getProduct().getId()));
            // M-05: enforce unit-quantity rules and block unauthorized price overrides on held-ticket sync.
            if (req.getQty() == null || req.getQty().compareTo(BigDecimal.ZERO) <= 0) {
                throw new ApiException("Quantity must be greater than zero for " + product.getNameEn());
            }
            boolean allowsFraction = product.getSaleUnit() == null || product.getSaleUnit().isAllowsFraction();
            QuantityMath.requireUnitQuantity(req.getQty(), product.getNameEn(), allowsFraction);
            SaleLine line = new SaleLine();
            line.setSale(sale);
            line.setProduct(product);
            line.setQuantity(req.getQty());
            BigDecimal catalogPrice = product.getPrice() != null ? product.getPrice() : BigDecimal.ZERO;
            BigDecimal baseUnitPrice = catalogPrice;
            if (req.getUnitPrice() != null && req.getUnitPrice().compareTo(catalogPrice) != 0) {
                boolean canOverride = com.kaknnea.pos.util.RoleUtil.hasRole("OWNER")
                        || ShiftPermissions.callerHoldsAny(PosPermissions.PRICE_OVERRIDE);
                if (!canOverride) {
                    throw new org.springframework.security.access.AccessDeniedException(
                            "You do not have permission to override item price on held tickets");
                }
                baseUnitPrice = req.getUnitPrice();
            }
            BigDecimal unitPrice = baseUnitPrice.add(modifierPriceDelta(req.getSelectedModifiers()));
            line.setUnitPrice(unitPrice);
            TaxCalculator.stampFromProduct(line, product, taxContext);
            // `discount` is the line total; `discountAmount` (the apps' per-unit name) is accepted too and scaled by the quantity.
            BigDecimal discount = req.getDiscount() != null
                    ? req.getDiscount()
                    : (req.getDiscountAmount() != null ? req.getDiscountAmount().multiply(req.getQty()) : BigDecimal.ZERO);
            line.setLineDiscount(discount);
            line.setLineNote(req.getNote());
            line.setModifierSummary(buildModifierSummary(req.getSelectedModifiers()));
            line.setModifierData(modifierDataJson(req.getSelectedModifiers()));
            line.setLineTotal(unitPrice.multiply(req.getQty()).subtract(discount));
            line.setRoundId(req.getRoundId());
            updatedLines.add(line);
        }
        sale.getLines().clear();
        sale.getLines().addAll(updatedLines);
    }

    /** Sums the `priceDelta` of every selected modifier option on a held-ticket line. */
    private BigDecimal modifierPriceDelta(List<HeldTicketDtos.SelectedModifierPayload> selections) {
        if (selections == null || selections.isEmpty()) {
            return BigDecimal.ZERO;
        }
        BigDecimal total = BigDecimal.ZERO;
        for (HeldTicketDtos.SelectedModifierPayload selection : selections) {
            if (selection != null && selection.getPriceDelta() != null) {
                total = total.add(selection.getPriceDelta());
            }
        }
        return total;
    }

    /** Builds a human-readable summary like `"Sugar Level: 50%"`, grouped by modifier group. */
    private String buildModifierSummary(List<HeldTicketDtos.SelectedModifierPayload> selections) {
        if (selections == null || selections.isEmpty()) {
            return null;
        }
        Map<String, List<String>> byGroup = new LinkedHashMap<>();
        for (HeldTicketDtos.SelectedModifierPayload selection : selections) {
            if (selection == null) {
                continue;
            }
            String groupName = selection.getGroupName() == null ? "" : selection.getGroupName();
            byGroup.computeIfAbsent(groupName, key -> new ArrayList<>())
                    .add(selection.getOptionName() == null ? "" : selection.getOptionName());
        }
        return byGroup.entrySet().stream()
                .map(entry -> entry.getKey() + ": " + String.join(", ", entry.getValue()))
                .collect(Collectors.joining(", "));
    }

    /** Serializes selected modifiers to the same JSON contract `SaleLine.modifierData` uses elsewhere. */
    private String modifierDataJson(List<HeldTicketDtos.SelectedModifierPayload> selections) {
        if (selections == null || selections.isEmpty()) {
            return null;
        }
        try {
            return objectMapper.writeValueAsString(selections);
        } catch (JsonProcessingException e) {
            return null;
        }
    }

    /** Reverses [modifierDataJson] for the response side, so resuming a ticket restores the same selections. */
    private List<HeldTicketDtos.SelectedModifierPayload> parseModifierData(String modifierDataJson) {
        if (modifierDataJson == null || modifierDataJson.isBlank()) {
            return null;
        }
        try {
            return objectMapper.readValue(modifierDataJson,
                    objectMapper.getTypeFactory().constructCollectionType(
                            List.class, HeldTicketDtos.SelectedModifierPayload.class));
        } catch (Exception e) {
            return null;
        }
    }

    private void recalculateTotals(Sale sale) {
        // subtotal sums each line's already-net-of-its-own-lineDiscount
        // lineTotal (set at construction time in syncLinesFromRequest/
        // split/merge above) — same convention SaleService.create/update
        // use, so TaxCalculator's per-line proration behaves identically
        // here. invoiceDiscount (a separate, whole-cart discount; see
        // Sale.invoiceDiscount's doc comment) is what actually still needs
        // subtracting here, same as SaleService.create/update already do —
        // and, as of the fix below, discountAmount is set to this same
        // invoiceDiscount value, matching create/update's own convention
        // (previously this set discountAmount to the line-discount sum
        // instead, which is already baked into subtotal and not what
        // create/update mean by "discountAmount" — every report that reads
        // Sale.discountAmount, e.g. Sales Summary/Discount/Profit & Loss,
        // was reading the wrong number for any ticket that went through a
        // combined-table "Pay Bill" settlement instead of an individual
        // create/update, since that settlement path never recomputes this
        // field itself — it pays the Sale exactly as already held).
        BigDecimal subtotal = sale.getLines().stream()
                .map(SaleLine::getLineTotal)
                .reduce(BigDecimal.ZERO, BigDecimal::add)
                .setScale(2, RoundingMode.HALF_UP);
        BigDecimal invoiceDiscount = sale.getInvoiceDiscount() == null ? BigDecimal.ZERO : sale.getInvoiceDiscount();
        BigDecimal taxable = subtotal.subtract(invoiceDiscount);
        boolean inclusive = TaxCalculator.TaxContext.resolve(businessSettingsRepository).inclusive();
        BigDecimal tax = TaxCalculator.applyLineTaxes(sale.getLines(), invoiceDiscount, inclusive);
        BigDecimal grandTotal = (inclusive ? taxable : taxable.add(tax)).setScale(2, RoundingMode.HALF_UP);

        sale.setSubtotal(subtotal);
        sale.setDiscountAmount(invoiceDiscount);
        sale.setTaxAmount(tax);
        sale.setTaxRate(TaxCalculator.blendedTaxRate(taxable, tax));
        sale.setGrandTotal(grandTotal);
        sale.setTotalAmount(grandTotal);
        if (sale.getPaidAmount() == null) {
            sale.setPaidAmount(BigDecimal.ZERO);
        }
        if (sale.getPaidAmount().compareTo(grandTotal) > 0) {
            sale.setPaidAmount(grandTotal);
        }
        if (sale.getChangeAmount() == null) {
            sale.setChangeAmount(BigDecimal.ZERO);
        }
    }

    private HeldTicketDtos.HeldTicketResponse toHeldTicketResponse(Sale sale) {
        HeldTicketDtos.HeldTicketResponse response = new HeldTicketDtos.HeldTicketResponse();
        response.setId(sale.getId());
        response.setCode(defaultCode(sale));
        response.setStatus(sale.getStatus());
        response.setTotal(sale.getGrandTotal() == null ? BigDecimal.ZERO : sale.getGrandTotal());
        response.setSubtotal(sale.getSubtotal() == null ? BigDecimal.ZERO : sale.getSubtotal());
        response.setTaxAmount(sale.getTaxAmount() == null ? BigDecimal.ZERO : sale.getTaxAmount());
        response.setInvoiceDiscount(sale.getInvoiceDiscount() == null ? BigDecimal.ZERO : sale.getInvoiceDiscount());
        // sale.getDiscounts() holds 0 or 1 row — persistInvoiceDiscount
        // clears and re-adds exactly one per save — so its reason (if any)
        // is this ticket's current discount label.
        response.setDiscountReason(
                sale.getDiscounts().isEmpty() ? null : sale.getDiscounts().get(0).getReason());
        response.setVoidNeedsApproval(voidNeedsApproval(sale));
        response.setCreatedAt(sale.getCreatedAt() == null ? Instant.now().toString() : sale.getCreatedAt().toString());
        response.setUpdatedAt(sale.getUpdatedAt() == null
                ? response.getCreatedAt()
                : sale.getUpdatedAt().toString());
        List<HeldTicketDtos.LineResponse> lines = sale.getLines().stream().map(this::toLineResponse).toList();
        response.setItems(lines);
        response.setCart(lines);
        response.setTableName(sale.getTable() == null ? null : sale.getTable().getTableNumber());
        response.setOrderMode(sale.getOrderMode());
        response.setStoreId(storeIdOf(sale));
        response.setTerminalId(sale.getTerminalId() != null
                ? sale.getTerminalId()
                : (sale.getPredefinedTicket() == null ? null : sale.getPredefinedTicket().getTerminalId()));
        response.setShiftId(sale.getShift() == null ? null : sale.getShift().getId());
        response.setCashierId(sale.getCreatedBy() == null ? null : sale.getCreatedBy().getId());
        response.setCustomerId(sale.getCustomer() == null ? null : sale.getCustomer().getId());
        response.setLockedBy(null);
        response.setLockExpiresAt(null);
        response.setVersion(sale.getVersion());
        response.setDisplayName(sale.getDisplayName());
        response.setComment(sale.getComment());
        response.setAssignedEmployeeId(sale.getAssignedEmployee() == null ? null : sale.getAssignedEmployee().getId());
        response.setPredefinedTicketId(sale.getPredefinedTicket() == null ? null : sale.getPredefinedTicket().getId());
        response.setClosedReason(sale.getClosedReason());
        response.setOrderSource(sale.getOrderSource());
        response.setAcceptanceStatus(sale.getAcceptanceStatus());
        response.setRejectedAt(sale.getRejectedAt() == null ? null : sale.getRejectedAt().toString());
        return response;
    }

    private HeldTicketDtos.LineResponse toLineResponse(SaleLine line) {
        HeldTicketDtos.LineResponse row = new HeldTicketDtos.LineResponse();
        row.setId(String.valueOf(line.getId()));
        row.setQty(line.getQuantity().setScale(0, RoundingMode.HALF_UP).intValue());
        row.setDiscount(line.getLineDiscount() == null ? 0d : line.getLineDiscount().doubleValue());
        row.setDiscountAmount(line.getLineDiscount() == null || line.getQuantity().signum() == 0
                ? 0d
                : line.getLineDiscount().divide(line.getQuantity(), 4, RoundingMode.HALF_UP).doubleValue());
        row.setUnitPrice(line.getUnitPrice().doubleValue());
        row.setNote(line.getLineNote());
        row.setAddedAt(Instant.now().toEpochMilli());
        row.setRoundId(line.getRoundId());
        row.setSelectedModifiers(parseModifierData(line.getModifierData()));

        HeldTicketDtos.ProductResponse product = new HeldTicketDtos.ProductResponse();
        product.setId(line.getProduct().getId());
        product.setSku(line.getProduct().getSku());
        product.setBarcode(line.getProduct().getBarcode());
        product.setNameEn(line.getProduct().getNameEn());
        product.setNameKm(line.getProduct().getNameKm());
        // Base catalog price only — NOT line.getUnitPrice(), which already has the
        // modifier delta baked in. The POS frontend's CartItem.unitPrice getter
        // adds selectedModifiers' priceDelta on top of product.price everywhere
        // (add-to-cart, cart totals, receipts, ...); resuming a ticket must follow
        // the same rule, or the modifier surcharge would be counted twice here.
        product.setPrice(line.getProduct().getPrice() != null ? line.getProduct().getPrice().doubleValue() : 0d);
        // The line's own frozen tax, not the product's current setting — a
        // resumed ticket must keep pricing (and previewing) the way it was
        // priced, and the client has no other way to learn each line's rate.
        product.setTaxRate(line.getTaxRate());
        product.setTaxEnabled(line.isTaxEnabled());
        product.setEffectiveTaxRate(line.getTaxRate());
        row.setProduct(product);
        return row;
    }

    private HeldTicketDtos.PredefinedTicketResponse toPredefinedResponse(PredefinedTicket slot) {
        HeldTicketDtos.PredefinedTicketResponse response = new HeldTicketDtos.PredefinedTicketResponse();
        response.setId(slot.getId());
        response.setStoreId(slotStoreId(slot));
        response.setTerminalId(slot.getTerminalId());
        response.setName(slot.getName());
        response.setSortOrder(slot.getSortOrder());
        response.setActive(slot.isActive());
        return response;
    }

    private Sale requireOpenTicket(Long id) {
        Sale sale = saleRepository.findById(id).orElseThrow(() -> new ApiException("Ticket not found"));
        if (!OPEN_STATUSES.contains(sale.getStatus())) {
            throw new ApiException("Ticket is not open");
        }
        authorizeTicket(sale);
        return sale;
    }

    private void assertSlotAvailable(Long predefinedTicketId, Long excludeTicketId) {
        long occupied = saleRepository.countActiveByPredefinedTicketIdExcluding(predefinedTicketId, excludeTicketId);
        if (occupied > 0) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Predefined ticket slot is occupied");
        }
    }

    /**
     * Guards against two open tickets holding the same table at once — only
     * called (see the call site above) when the table has no open dining
     * session yet, i.e. this would be its *first* order. Backs up the
     * client-side check in the table picker (which already hides
     * non-AVAILABLE tables) for races between terminals both trying to seat
     * a first order at the same table simultaneously. Once a table has an
     * open session, adding further orders to it is expected (multiple
     * orders per table/session is the whole point of dining sessions — see
     * WaiterOrderService, and the POS "+ New Order" session-card action),
     * so this is deliberately not called for that case.
     */
    private void assertTableAvailable(RestaurantTable table, Long excludeSaleId) {
        long occupied = saleRepository.countActiveByTableIdExcluding(table.getId(), excludeSaleId);
        if (occupied > 0) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Table is already in use by another open ticket");
        }
    }

    /** Marks a table OCCUPIED once a ticket starts holding it. Leaves RESERVED/OUT_OF_ORDER alone. */
    private void markTableOccupied(RestaurantTable table) {
        if (table != null && "AVAILABLE".equals(table.getStatus())) {
            table.setStatus("OCCUPIED");
            tableRepository.save(table);
        }
    }

    /**
     * Frees a table back to AVAILABLE once no other open ticket still holds
     * it (voided/paid tickets don't count — see OPEN_STATUSES). Leaves
     * RESERVED/OUT_OF_ORDER alone since those are set manually, not by this
     * occupancy tracking.
     */
    private void freeTableIfUnused(RestaurantTable table, Long excludeSaleId) {
        if (table == null || !"OCCUPIED".equals(table.getStatus())) {
            return;
        }
        long stillActive = saleRepository.countActiveByTableIdExcluding(table.getId(), excludeSaleId);
        if (stillActive == 0) {
            table.setStatus("AVAILABLE");
            tableRepository.save(table);
        }
    }

    private Long logOperation(Sale ticket, String action, String idempotencyKey, Object payload) {
        TicketOperationLog op = new TicketOperationLog();
        op.setTicket(ticket);
        op.setAction(action);
        op.setIdempotencyKey(idempotencyKey);
        op.setActor(getCurrentActor());
        op.setPayloadJson(toJson(payload));
        return ticketOperationLogRepository.save(op).getId();
    }

    private String toJson(Object payload) {
        try {
            return objectMapper.writeValueAsString(payload);
        } catch (JsonProcessingException e) {
            Map<String, String> fallback = new HashMap<>();
            fallback.put("error", "serialization_failed");
            fallback.put("message", e.getMessage());
            return fallback.toString();
        }
    }

    /**
     * A shift a client names explicitly (the field is optional and the apps do not send it): it must exist, be OPEN, and
     * be the caller's own or one a manager may act on ({@link ShiftResolver#canManageAnyShift()}). When the ticket is
     * already on a shift whose store is known (its own store, else its register's), the named shift must be in that
     * same store - there is no cross-store exception, not even for a manager.
     */
    private Shift requireUsableShift(Long shiftId, Shift currentShift, User actor) {
        Shift requested = shiftRepository.findById(shiftId)
                .orElseThrow(() -> new ApiException("Shift not found"));
        if (!"OPEN".equals(requested.getStatus())) {
            throw new ApiException("Shift #" + shiftId + " is not open");
        }
        boolean opener = actor != null && actor.getId() != null && requested.getOpenedBy() != null
                && actor.getId().equals(requested.getOpenedBy().getId());
        if (!opener && !ShiftResolver.canManageAnyShift()) {
            throw new ApiException("Shift #" + shiftId + " belongs to another cashier");
        }
        Long currentStore = shiftStoreId(currentShift);
        Long requestedStore = shiftStoreId(requested);
        if (currentStore != null && requestedStore != null && !currentStore.equals(requestedStore)) {
            throw new ApiException("Shift #" + shiftId + " belongs to a different store than this ticket");
        }
        return requested;
    }

    /** A shift's own store, else its register's store; null when neither is known. */
    private static Long shiftStoreId(Shift shift) {
        if (shift == null) {
            return null;
        }
        if (shift.getStore() != null) {
            return shift.getStore().getId();
        }
        return shift.getRegister() != null && shift.getRegister().getStore() != null
                ? shift.getRegister().getStore().getId() : null;
    }

    private User getCurrentActor() {
        String username = SecurityUtil.currentUsername();
        return userRepository.findByEmail(username).orElse(null);
    }

    private String normalizeOpenStatus(String status) {
        if (status == null || status.isBlank()) {
            return "HOLD";
        }
        String normalized = status.trim().toUpperCase();
        if (!OPEN_STATUSES.contains(normalized)) {
            return "HOLD";
        }
        return normalized;
    }

    private String defaultCode(Sale sale) {
        return DocumentNumberUtil.heldTicketNumber(sale);
    }

    /** Per-store document numbers (optional so hand-built unit-test instances keep working). */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private DocumentNumberService documentNumbers;

    /** The ticket's number: its store's own next number when the store has a prefix, else today's TKT number. */
    private String numberFor(Sale sale) {
        return documentNumbers == null ? defaultCode(sale) : documentNumbers.saleNumber(sale, () -> defaultCode(sale));
    }

    private List<HeldTicketDtos.LineRequest> resolveRequestItems(HeldTicketDtos.UpsertRequest request) {
        if (request.getItems() != null) {
            return request.getItems();
        }
        if (request.getCart() != null) {
            return request.getCart();
        }
        return Collections.emptyList();
    }
}
