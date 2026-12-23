package com.kaknnea.pos.service;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.kaknnea.pos.domain.KitchenTicket;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.websocket.ConnInfo;
import java.io.IOException;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;

/**
 * Broadcast room for the /ws/qr-orders feed: every authenticated staff
 * terminal that is connected gets the events — a client filters by its own
 * {@code type} field client-side. Unlike CustomerDisplayWebSocketHandler/
 * ScannerRelayWebSocketHandler (strict 1:1 session-code pairing), this is
 * deliberately many-listeners since any terminal might need to know.
 *
 * <p>Per store (multi-store): each connection belongs to a store (worked out when
 * it connects, see {@link RealtimeStoreResolver}) and an order / kitchen event
 * is sent only to the connections of the store it belongs to (its sale's store,
 * else its table's, else its shift's). Events that are not about an order
 * (catalog changes) still go to everyone. A connection whose store could not be
 * identified, and an event whose store is unknown, are handled by the
 * enforcement mode: AUDIT keeps sending (and logs it), ENFORCE sends nothing
 * (and logs it). In a one-store database nothing is filtered.
 *
 * Originally QR-order-only (hence the class/endpoint name — kept as-is so
 * the already-shipped Flutter POS client, which connects to this exact
 * URL, keeps working with zero changes); now the general order/kitchen
 * event channel too. {@link #broadcast(String, Sale, int)} is the original
 * QR-order-shaped method, untouched, still used by QrOrderService for
 * NEW_QR_ORDER/QR_ORDER_UPDATED. The broadcastXxx methods below are the new
 * ones added for NEW_ORDER/ORDER_ACCEPTED/KITCHEN_TICKET_CREATED/
 * KITCHEN_STATUS_CHANGED — see each method's own doc comment for who
 * publishes it and its payload shape.
 */
@Slf4j
@Service
public class QrOrderBroadcastService {
    private final ObjectMapper objectMapper;
    private final SettingsService settingsService;
    /** Every live connection and who it belongs to (see {@link ConnInfo}); the revoker closes entries by device / user / token state. */
    private final Map<WebSocketSession, ConnInfo> sessions = new ConcurrentHashMap<>();
    /** Thread-safe send decorators for each registered session (C-07: prevents TEXT_FULL_WRITING under concurrent broadcasts). */
    private final Map<WebSocketSession, WebSocketSession> safeSenders = new ConcurrentHashMap<>();

    /** Optional so plain unit tests can build the service: without them every event goes to every connection (the old behaviour). */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private PolicyGate policyGate;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.repository.StoreRepository storeRepository;

    public QrOrderBroadcastService(ObjectMapper objectMapper, SettingsService settingsService) {
        this.objectMapper = objectMapper;
        this.settingsService = settingsService;
    }

    /**
     * Adds a connection. {@code how} says how its store was worked out (for the log only).
     * A connection with no identifiable store (and not an all-stores screen) is logged: AUDIT keeps sending it everything, ENFORCE nothing.
     */
    public void register(WebSocketSession session, ConnInfo info, String how) {
        sessions.put(session, info);
        safeSenders.put(session, session instanceof org.springframework.web.socket.handler.ConcurrentWebSocketSessionDecorator
                ? session
                : new org.springframework.web.socket.handler.ConcurrentWebSocketSessionDecorator(session, 5_000, 64 * 1024));
        if (!info.allStores() && info.storeId() == null && policyGate != null) {
            policyGate.logViolationDurably(PolicyGate.Rule.STORE_SCOPE_VIOLATION, null, null, null,
                    "realtime feed: connection of " + info.email() + " has no identifiable store (" + how + "); "
                            + (policyGate.enforcing() ? "sends it nothing" : "keeps sending it everything"));
        }
    }

    /** A copy of the live connections, for the revoker's sweep (the map keeps changing as clients come and go). */
    public Map<WebSocketSession, ConnInfo> connections() {
        return Map.copyOf(sessions);
    }

    /**
     * Closes every connection {@code matches} says yes to, with 1008 (policy violation) and {@code reason}, and forgets it at once (the
     * container's own close callback may come later). One socket that fails to close never stops the others.
     *
     * @return how many connections were closed
     */
    public int closeMatching(java.util.function.Predicate<ConnInfo> matches, String reason) {
        int closed = 0;
        for (Map.Entry<WebSocketSession, ConnInfo> entry : sessions.entrySet()) {
            if (matches.test(entry.getValue())) {
                close(entry.getKey(), reason);
                closed++;
            }
        }
        return closed;
    }

    /** Closes one connection with 1008 and drops it from the registry; safe on a socket that is already gone. */
    public void close(WebSocketSession session, String reason) {
        sessions.remove(session);
        safeSenders.remove(session);
        try {
            if (session.isOpen()) {
                session.close(CloseStatus.POLICY_VIOLATION.withReason(reason));
            }
        } catch (IOException | RuntimeException e) {
            log.debug("Closing session {} ({}) failed: {}", session.getId(), reason, e.getMessage());
        }
    }

    public void unregister(WebSocketSession session) {
        sessions.remove(session);
        safeSenders.remove(session);
    }

    /** Periodic WebSocket ping keepalive (M-07) so half-open mobile Wi-Fi sockets are detected promptly. */
    @org.springframework.scheduling.annotation.Scheduled(fixedDelay = 30_000, initialDelay = 30_000)
    public void sendKeepalivePings() {
        if (sessions.isEmpty()) return;
        org.springframework.web.socket.PingMessage ping = new org.springframework.web.socket.PingMessage();
        for (WebSocketSession session : sessions.keySet()) {
            WebSocketSession sender = safeSenders.getOrDefault(session, session);
            try {
                if (sender.isOpen()) {
                    sender.sendMessage(ping);
                }
            } catch (Exception e) {
                log.debug("Keepalive ping failed for session {}: {}", session.getId(), e.getMessage());
            }
        }
    }

    /**
     * Original QR-order broadcast shape — see QrOrderService's
     * NEW_QR_ORDER/QR_ORDER_UPDATED calls (unchanged) and, more recently,
     * NEW_ORDER (added alongside NEW_QR_ORDER — see that call site's doc
     * comment). {@code orderSource} was added to the payload specifically
     * for NEW_ORDER's consumer (the POS AppBar's order-notifications
     * button, which needs to label an order CUSTOMER/WAITER/POS) — additive
     * field, no existing consumer reads or is affected by it.
     */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private FeatureModuleService featureModuleService;

    public void broadcast(String type, Sale sale, int deltaItemCount) {
        if (featureModuleService != null
                && !featureModuleService.isEnabled(FeatureModuleService.DINING_WAITER)
                && !featureModuleService.isEnabled(FeatureModuleService.QR_MENU)) {
            return;
        }
        Map<String, Object> payload = orderPayload(type, sale, deltaItemCount, Instant.now());
        send(payload, sale.getId(), SaleStores.idOf(sale), true);
    }

    /**
     * Same wire shape {@link #broadcast} sends live, built without actually
     * sending it — used by {@code SaleController#pendingReviewNotifications}
     * to replay still-SUBMITTED orders to a POS terminal that just
     * (re)connected, so the Flutter {@code QrOrderEvent.fromJson} parser
     * that already handles the live feed can parse these identically. Takes
     * an explicit {@code timestamp} (the Sale's own {@code createdAt}, not
     * "now") so a replayed order shows when it actually happened, not when
     * the cashier happened to open the app.
     */
    public Map<String, Object> orderPayload(String type, Sale sale, int deltaItemCount, Instant timestamp) {
        Map<String, Object> payload = new LinkedHashMap<>();
        payload.put("type", type);
        payload.put("saleId", sale.getId());
        payload.put("saleNumber", sale.getSaleNumber());
        payload.put("tableId", sale.getTable() == null ? null : sale.getTable().getId());
        payload.put("tableNumber", sale.getTable() == null ? null : sale.getTable().getTableNumber());
        payload.put("section", sale.getTable() == null ? null : sale.getTable().getSection());
        payload.put("orderSource", sale.getOrderSource());
        payload.put("storeId", SaleStores.idOf(sale));
        payload.put("itemCount", sale.getLines().stream()
                .mapToInt(line -> line.getQuantity().intValue())
                .sum());
        payload.put("deltaItemCount", deltaItemCount);
        payload.put("grandTotal", sale.getGrandTotal());
        payload.put("currency", settingsService.get().getCurrency());
        payload.put("timestamp", timestamp.toString());
        return payload;
    }

    /**
     * Published by SaleService#accept, right after a SUBMITTED order
     * (customer/waiter) transitions to ACCEPTED. Intended recipients: every
     * other connected POS terminal today (multi-terminal awareness — the
     * accepting terminal already knows via its own response); a future
     * Waiter app, once built, would use this to show "your order was
     * accepted" without polling.
     */
    public void broadcastOrderAccepted(Sale sale) {
        if (featureModuleService != null
                && !featureModuleService.isEnabled(FeatureModuleService.DINING_WAITER)
                && !featureModuleService.isEnabled(FeatureModuleService.QR_MENU)) {
            return;
        }
        Map<String, Object> payload = new LinkedHashMap<>();
        payload.put("type", "ORDER_ACCEPTED");
        payload.put("saleId", sale.getId());
        payload.put("saleNumber", sale.getSaleNumber());
        payload.put("tableId", sale.getTable() == null ? null : sale.getTable().getId());
        payload.put("tableNumber", sale.getTable() == null ? null : sale.getTable().getTableNumber());
        payload.put("orderSource", sale.getOrderSource());
        payload.put("timestamp", Instant.now().toString());
        payload.put("storeId", SaleStores.idOf(sale));
        send(payload, sale.getId(), SaleStores.idOf(sale), true);
    }

    /**
     * Published by SaleService#reject, right after a SUBMITTED order
     * (customer/waiter) transitions to REJECTED — same shape/rationale as
     * {@link #broadcastOrderAccepted}, the counterpart that was missing
     * until now. Intended recipients: every other connected POS terminal,
     * the Waiter app ("order rejected, please try again"), and — since it
     * also reaches every open /ws/qr-orders connection — is the trigger a
     * future customer QR-menu live channel could use instead of polling;
     * today the QR menu app still polls GET .../order-status, which reads
     * this same acceptanceStatus via QrOrderService#mapCustomerStatus.
     */
    public void broadcastOrderRejected(Sale sale) {
        if (featureModuleService != null
                && !featureModuleService.isEnabled(FeatureModuleService.DINING_WAITER)
                && !featureModuleService.isEnabled(FeatureModuleService.QR_MENU)) {
            return;
        }
        Map<String, Object> payload = new LinkedHashMap<>();
        payload.put("type", "ORDER_REJECTED");
        payload.put("saleId", sale.getId());
        payload.put("saleNumber", sale.getSaleNumber());
        payload.put("tableId", sale.getTable() == null ? null : sale.getTable().getId());
        payload.put("tableNumber", sale.getTable() == null ? null : sale.getTable().getTableNumber());
        payload.put("orderSource", sale.getOrderSource());
        payload.put("timestamp", Instant.now().toString());
        payload.put("storeId", SaleStores.idOf(sale));
        send(payload, sale.getId(), SaleStores.idOf(sale), true);
    }

    /**
     * Published by KitchenTicketService for KITCHEN_TICKET_CREATED
     * (ticket.status is WAITING at that point) and KITCHEN_STATUS_CHANGED
     * (ticket.status is whatever it just transitioned to — COOKING/
     * FINISHED/CANCELLED). Intended recipients: today, every connected POS
     * terminal (via the existing generic refresh-on-any-event reaction in
     * the Flutter POS's qr_order_events_provider.dart — see this task's
     * final report for why that reaction isn't yet tailored per event
     * type); once built, a Kitchen Display app (to see new/updated
     * tickets) and a Waiter app (to see live prep status for orders they
     * placed) would connect to this same feed.
     */
    public void broadcastKitchenEvent(String type, KitchenTicket ticket) {
        if (featureModuleService != null && !featureModuleService.isEnabled(FeatureModuleService.KITCHEN_DISPLAY)) {
            return;
        }
        Sale sale = ticket.getSale();
        Map<String, Object> payload = new LinkedHashMap<>();
        payload.put("type", type);
        payload.put("kitchenTicketId", ticket.getId());
        payload.put("saleId", sale.getId());
        payload.put("saleNumber", sale.getSaleNumber());
        payload.put("tableId", sale.getTable() == null ? null : sale.getTable().getId());
        payload.put("tableNumber", sale.getTable() == null ? null : sale.getTable().getTableNumber());
        payload.put("orderSource", sale.getOrderSource());
        payload.put("status", ticket.getStatus());
        payload.put("timestamp", Instant.now().toString());
        payload.put("storeId", SaleStores.idOf(sale));
        send(payload, sale.getId(), SaleStores.idOf(sale), true);
    }

    /**
     * Published by ModifierService/ProductService right after any
     * modifier or product edit (create/update/delete/archive) — see each
     * call site's own comment. No sale/table involved, so the payload is
     * just the type + timestamp; every connected staff terminal (POS,
     * Waiter app) reacts by refetching its own cached catalog rather than
     * trying to patch it in place from this event.
     */
    public void broadcastCatalogUpdated() {
        Map<String, Object> payload = new LinkedHashMap<>();
        payload.put("type", "CATALOG_UPDATED");
        payload.put("timestamp", Instant.now().toString());
        send(payload, null, null, false);
    }

    /**
     * Published by {@link HeldTicketService} after any open-ticket mutation
     * (hold, edit, release, split, merge, move, assign, void, auto-release)
     * so sibling POS / Waiter terminals invalidate their local open-ticket
     * view and refetch from the server without serving stale cache locks.
     */
    public void broadcastHeldTicketsUpdated(Sale sale, String action) {
        Map<String, Object> payload = new LinkedHashMap<>();
        payload.put("type", "HELD_TICKETS_UPDATED");
        payload.put("action", action);
        if (sale != null) {
            payload.put("saleId", sale.getId());
            payload.put("saleNumber", sale.getSaleNumber());
            payload.put("tableId", sale.getTable() == null ? null : sale.getTable().getId());
            payload.put("tableNumber", sale.getTable() == null ? null : sale.getTable().getTableNumber());
            payload.put("storeId", SaleStores.idOf(sale));
        }
        payload.put("timestamp", Instant.now().toString());
        send(payload, sale == null ? null : sale.getId(), sale == null ? null : SaleStores.idOf(sale), true);
    }

    /**
     * Every {@code broadcastXxx} method above funnels through here — and
     * every one of them is called from inside a still-open
     * {@code @Transactional} method (e.g. {@code SaleService#accept},
     * {@code KitchenTicketService#create}), synchronously, well before that
     * transaction actually commits. Sending the WebSocket message
     * immediately let a fast client (this app's own Kitchen Display —
     * see {@code KitchenTicketsNotifier#_handleCreated}) receive
     * KITCHEN_TICKET_CREATED and issue its `GET
     * /api/pos/kitchen-tickets/{id}` follow-up fetch before the row was
     * actually visible to that separate connection/transaction — the fetch
     * would silently fail (caught, logged, never retried) and the ticket
     * would only ever show up via the next reconnect's catch-up fetch, i.e.
     * exactly the "need to refresh to see the order" symptom this fixes.
     * Deferring to {@link TransactionSynchronization#afterCommit()} — when a
     * transaction is actually active — guarantees the row is durably
     * visible before anyone hears about it; a rolled-back transaction
     * correctly sends nothing, matching what {@code SaleService#accept}'s
     * own doc comment already assumed happened.
     */
    private void send(Map<String, Object> payload, Long saleIdForLogging, Long eventStoreId, boolean aboutAnOrder) {
        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                @Override
                public void afterCommit() {
                    doSend(payload, saleIdForLogging, eventStoreId, aboutAnOrder);
                }
            });
        } else {
            doSend(payload, saleIdForLogging, eventStoreId, aboutAnOrder);
        }
    }

    private void doSend(Map<String, Object> payload, Long saleIdForLogging, Long eventStoreId, boolean aboutAnOrder) {
        String json;
        try {
            json = objectMapper.writeValueAsString(payload);
        } catch (JsonProcessingException e) {
            log.warn("Failed to serialize broadcast for sale {}: {}", saleIdForLogging, e.getMessage());
            return;
        }

        TextMessage message = new TextMessage(json);
        // Routing needs the enforcement mode and whether the database has one store only; read them once per event, not per connection.
        boolean route = aboutAnOrder && policyGate != null && storeRepository != null && !sessions.isEmpty();
        boolean enforce = route && policyGate.enforcing();
        boolean singleStore = route && storeRepository.count() == 1;
        boolean eventWithoutStoreCounted = false;
        for (Map.Entry<WebSocketSession, ConnInfo> entry : sessions.entrySet()) {
            WebSocketSession session = entry.getKey();
            if (route && !singleStore && !deliver(entry.getValue(), eventStoreId, enforce)) {
                continue;
            }
            if (route && !singleStore && eventStoreId == null && !eventWithoutStoreCounted) {
                eventWithoutStoreCounted = true;
                policyGate.logViolationDurably(PolicyGate.Rule.STORE_SCOPE_VIOLATION, null, saleIdForLogging, null,
                        "realtime feed: " + payload.get("type") + " has no store; " + (enforce ? "sent to nobody" : "sent to everyone"));
            }
            WebSocketSession sender = safeSenders.getOrDefault(session, session);
            try {
                if (sender.isOpen()) {
                    sender.sendMessage(message);
                }
            } catch (Exception e) {
                log.debug("Failed to deliver broadcast to session {}: {}", session.getId(), e.getMessage());
            }
        }
        if (route && !singleStore && eventStoreId == null && enforce && !eventWithoutStoreCounted) {
            policyGate.logViolationDurably(PolicyGate.Rule.STORE_SCOPE_VIOLATION, null, saleIdForLogging, null,
                    "realtime feed: " + payload.get("type") + " has no store; sent to nobody");
        }
    }

    /** Does {@code connection} get an event of {@code eventStoreId} (null = unknown)? An unidentified connection has no store. */
    private static boolean deliver(ConnInfo connection, Long eventStoreId, boolean enforce) {
        if (connection.allStores()) {
            return true;
        }
        if (connection.storeId() == null || eventStoreId == null) {
            return !enforce; // AUDIT keeps sending everything, ENFORCE sends nothing
        }
        return connection.storeId().equals(eventStoreId);
    }
}
