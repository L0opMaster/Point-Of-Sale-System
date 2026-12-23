package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.TicketOperationLog;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.WaiterOrderDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.TableRepository;
import com.kaknnea.pos.repository.TicketOperationLogRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.util.DocumentNumberUtil;
import com.kaknnea.pos.util.SecurityUtil;
import java.math.BigDecimal;
import java.util.Locale;
import java.util.Set;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * Business logic behind the staff-facing waiter-ordering API ({@code
 * POST /api/pos/waiter-orders}, see {@link WaiterOrderController}).
 *
 * <p>Deliberately NOT a copy of {@link QrOrderService}'s "merge every
 * round into one open Sale per table" behavior — a waiter's device always
 * creates a brand-new {@code Sale} row per submission, attached to the
 * table's shared {@link DiningSessionService#getOrOpenActiveSession
 * active dining session}, so a table can have several independent
 * WAITER-sourced orders open at once (e.g. one per course, or one per
 * guest) alongside any CUSTOMER-sourced one — see the "support multiple
 * orders for the same table" requirement this class exists to satisfy.
 * Product/modifier resolution and pricing ({@link QrOrderService#appendLines}/
 * {@link QrOrderService#recalculateTotals}) ARE reused as-is (package-
 * private on that class specifically for this), so those rules can't drift
 * between the customer and waiter submission paths.
 *
 * <p>Every order starts {@code acceptanceStatus = SUBMITTED} — same review
 * workflow as a customer order (see {@link SaleService#accept}/{@link
 * SaleService#reject}, already source-agnostic, and {@link
 * OrderAcceptanceKitchenTicketIntegrationTest}). This class has no accept/
 * reject method of its own and calls no such logic — a waiter's own app
 * must not be able to accept its own submitted order; only POS can, via
 * the existing {@code POST /api/pos/sales/{id}/accept} endpoint.
 */
@Service
public class WaiterOrderService {
    private static final String WAITER_ORDER_ACTION = "WAITER_ORDER_SUBMIT";
    private static final Set<String> TABLE_CANNOT_ORDER_STATUSES = Set.of("OUT_OF_ORDER");

    private final TableRepository tableRepository;
    private final SaleRepository saleRepository;
    private final UserRepository userRepository;
    private final TicketOperationLogRepository ticketOperationLogRepository;
    private final SettingsService settingsService;
    private final QrOrderBroadcastService broadcastService;
    private final SaleService saleService;
    private final DiningSessionService diningSessionService;
    private final QrOrderService qrOrderService;
    private final OrderAuditLogService orderAuditLogService;

    /** Store scope of waiter orders (AUDIT / ENFORCE) and the no-store notice. Optional so plain unit tests can build the service. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private StoreScopeGuard storeScope;
    /** Per-store document numbers (optional so plain unit tests can build the service). */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private DocumentNumberService documentNumbers;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private PolicyGate policyGate;
    public WaiterOrderService(TableRepository tableRepository,
            SaleRepository saleRepository,
            UserRepository userRepository,
            TicketOperationLogRepository ticketOperationLogRepository,
            SettingsService settingsService,
            QrOrderBroadcastService broadcastService,
            SaleService saleService,
            DiningSessionService diningSessionService,
            QrOrderService qrOrderService,
            OrderAuditLogService orderAuditLogService) {
        this.tableRepository = tableRepository;
        this.saleRepository = saleRepository;
        this.userRepository = userRepository;
        this.ticketOperationLogRepository = ticketOperationLogRepository;
        this.settingsService = settingsService;
        this.broadcastService = broadcastService;
        this.saleService = saleService;
        this.diningSessionService = diningSessionService;
        this.qrOrderService = qrOrderService;
        this.orderAuditLogService = orderAuditLogService;
    }

    public WaiterOrderDtos.WaiterOrderResponse submitOrder(WaiterOrderDtos.WaiterOrderSubmitRequest request) {
        try {
            if (transactionManager != null) {
                var tx = new org.springframework.transaction.support.TransactionTemplate(transactionManager);
                return tx.execute(status -> submitOrderInTx(request));
            }
            return submitOrderInTx(request);
        } catch (org.springframework.dao.DataIntegrityViolationException ex) {
            WaiterOrderDtos.WaiterOrderResponse raced = findRacedOrderInNewTx(request);
            if (raced != null) {
                return raced;
            }
            throw ex;
        }
    }

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private org.springframework.transaction.PlatformTransactionManager transactionManager;

    private WaiterOrderDtos.WaiterOrderResponse findRacedOrderInNewTx(WaiterOrderDtos.WaiterOrderSubmitRequest request) {
        java.util.function.Supplier<WaiterOrderDtos.WaiterOrderResponse> lookup = () -> {
            TicketOperationLog replay = ticketOperationLogRepository
                    .findFirstByActionAndIdempotencyKeyOrderByIdDesc(WAITER_ORDER_ACTION, request.getRoundId())
                    .orElse(null);
            if (replay == null) {
                return null;
            }
            Sale replayTicket = replay.getTicket();
            if (replayTicket == null || replayTicket.getTable() == null
                    || !replayTicket.getTable().getId().equals(request.getTableId())) {
                throw new ApiException("Order reference conflict. Please retry.");
            }
            return toResponse(replayTicket);
        };
        if (transactionManager != null) {
            var tx = new org.springframework.transaction.support.TransactionTemplate(transactionManager);
            tx.setPropagationBehavior(org.springframework.transaction.TransactionDefinition.PROPAGATION_REQUIRES_NEW);
            tx.setReadOnly(true);
            return tx.execute(status -> lookup.get());
        }
        return lookup.get();
    }

    private WaiterOrderDtos.WaiterOrderResponse submitOrderInTx(WaiterOrderDtos.WaiterOrderSubmitRequest request) {
        RestaurantTable table = tableRepository.findById(request.getTableId())
                .orElseThrow(() -> new ApiException("Table not found"));
        if (!Boolean.TRUE.equals(table.getIsActive())) {
            throw new ApiException("This table is currently inactive.");
        }
        com.kaknnea.pos.domain.StoreType storeType = table.getStore() == null || table.getStore().getStoreType() == null
                ? com.kaknnea.pos.domain.StoreType.RESTAURANT
                : table.getStore().getStoreType();
        if (!StoreFeaturePolicy.forType(storeType).waiterApp()) {
            throw new com.kaknnea.pos.exception.FeatureDisabledException(
                    "Waiter ordering is not enabled for " + storeType + " stores.");
        }
        String status = table.getStatus() == null ? "" : table.getStatus().toUpperCase(Locale.ROOT);
        if (TABLE_CANNOT_ORDER_STATUSES.contains(status)) {
            throw new ApiException("This table is not accepting orders right now.");
        }

        User waiter = userRepository.findByEmail(SecurityUtil.currentUsername())
                .orElseThrow(() -> new ApiException("Waiter not found"));
        // the waiter must be allowed to work on this table's store (AUDIT logs, ENFORCE 403); a table with no store is for owners and managers
        if (storeScope != null) {
            storeScope.authorizeTicket(table.getStore() == null ? null : table.getStore().getId(), "waiter order, table " + table.getTableNumber());
        }
        // Idempotency: a retried submission (e.g. a flaky connection on the
        // waiter's device) with the same roundId returns the original
        // order instead of creating a duplicate — same convention as
        // QrOrderService.submitOrder.
        TicketOperationLog replay = ticketOperationLogRepository
                .findFirstByActionAndIdempotencyKeyOrderByIdDesc(WAITER_ORDER_ACTION, request.getRoundId())
                .orElse(null);
        if (replay != null) {
            Sale replayTicket = replay.getTicket();
            if (replayTicket == null || replayTicket.getTable() == null
                    || !replayTicket.getTable().getId().equals(table.getId())) {
                throw new ApiException("Order reference conflict. Please retry.");
            }
            return toResponse(replayTicket);
        }

        Sale sale = new Sale();
        sale.setStatus("HOLD");
        sale.setOrderSource("WAITER");
        sale.setOrderMode("DINE_IN");
        sale.setTable(table);
        // the table's store, recorded on arrival; a table with no store keeps today's behaviour and the case is logged
        sale.setStore(table.getStore());
        if (table.getStore() == null && policyGate != null) {
            policyGate.logNoticeDurably(PolicyGate.Rule.TABLE_WITHOUT_STORE, null, "waiter order: table " + table.getTableNumber() + " has no store");
        }
        sale.setCreatedBy(waiter);
        // Always a NEW sale on its shared session — see this class's doc
        // comment for why (unlike QrOrderService, which finds-or-creates
        // one Sale per table and appends to it).
        sale.setDiningSession(diningSessionService.getOrOpenActiveSession(table, waiter));
        // Starts the accept/reject workflow — see Sale.acceptanceStatus.
        sale.setAcceptanceStatus("SUBMITTED");
        sale.setNote(request.getNote());
        sale.setSubtotal(BigDecimal.ZERO);
        sale.setDiscountAmount(BigDecimal.ZERO);
        sale.setTaxAmount(BigDecimal.ZERO);
        sale.setGrandTotal(BigDecimal.ZERO);
        sale.setTotalAmount(BigDecimal.ZERO);
        sale.setPaidAmount(BigDecimal.ZERO);
        sale.setChangeAmount(BigDecimal.ZERO);

        int itemCount = qrOrderService.appendLines(sale, request.getItems(), request.getRoundId());

        // Rejects the whole submission if a tracked product's stock — after
        // subtracting what every OTHER open Sale already claims on it —
        // can't cover this order. See QrOrderService.applyOrder's matching
        // call.
        saleService.validateStockAvailableConsideringOpenOrders(sale);

        qrOrderService.recalculateTotals(sale);

        Sale saved = saleRepository.save(sale);
        if (saved.getSaleNumber() == null || saved.getSaleNumber().isBlank()) {
            final Sale numbered = saved;
            saved.setSaleNumber(documentNumbers == null ? DocumentNumberUtil.heldTicketNumber(numbered)
                    : documentNumbers.saleNumber(numbered, () -> DocumentNumberUtil.heldTicketNumber(numbered)));
            saved = saleRepository.save(saved);
        }

        if ("AVAILABLE".equalsIgnoreCase(table.getStatus())) {
            table.setStatus("OCCUPIED");
            tableRepository.save(table);
        }

        logOperation(saved, waiter, request.getRoundId());
        orderAuditLogService.record(saved, saved.getDiningSession(), waiter, OrderAuditLogService.SOURCE_WAITER_APP);

        // POS notification — the same generic "a new order arrived" event
        // NEW_ORDER already used for customer QR orders (see
        // order_notifications_provider.dart on the POS Flutter app, and
        // QrOrderBroadcastService#broadcast's doc comment: orderSource was
        // added to this payload specifically so this button can label an
        // order CUSTOMER/WAITER/POS). Deliberately NOT NEW_QR_ORDER — that
        // one drives QR-specific banner wording ("New QR order...") that
        // would misdescribe a waiter-submitted order.
        broadcastService.broadcast("NEW_ORDER", saved, itemCount);

        return toResponse(saved, itemCount);
    }

    private void logOperation(Sale sale, User actor, String roundId) {
        TicketOperationLog op = new TicketOperationLog();
        op.setTicket(sale);
        op.setAction(WAITER_ORDER_ACTION);
        op.setIdempotencyKey(roundId);
        op.setActor(actor);
        op.setPayloadJson("{\"saleId\":" + sale.getId() + "}");
        ticketOperationLogRepository.save(op);
    }

    private WaiterOrderDtos.WaiterOrderResponse toResponse(Sale sale) {
        return toResponse(sale, totalItemCount(sale));
    }

    private WaiterOrderDtos.WaiterOrderResponse toResponse(Sale sale, int itemCount) {
        WaiterOrderDtos.WaiterOrderResponse response = new WaiterOrderDtos.WaiterOrderResponse();
        response.setSaleId(sale.getId());
        response.setSaleNumber(sale.getSaleNumber());
        response.setTableId(sale.getTable() == null ? null : sale.getTable().getId());
        response.setTableNumber(sale.getTable() == null ? null : sale.getTable().getTableNumber());
        response.setTicketNumber(DocumentNumberUtil.ticketNumber(sale.getDiningSession()));
        response.setOrderSource(sale.getOrderSource());
        response.setAcceptanceStatus(sale.getAcceptanceStatus());
        response.setItemCount(itemCount);
        response.setGrandTotal(sale.getGrandTotal());
        response.setCurrency(settingsService.get().getCurrency());
        return response;
    }

    private int totalItemCount(Sale sale) {
        return sale.getLines().stream()
                .mapToInt(l -> l.getQuantity().setScale(0, java.math.RoundingMode.HALF_UP).intValue())
                .sum();
    }
}
