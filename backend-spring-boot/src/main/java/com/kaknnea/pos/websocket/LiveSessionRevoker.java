package com.kaknnea.pos.websocket;

import com.kaknnea.pos.security.AuthorityService;
import com.kaknnea.pos.service.QrOrderBroadcastService;
import com.kaknnea.pos.service.RealtimeStoreResolver;
import java.time.Instant;
import java.util.HashMap;
import java.util.Map;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.transaction.event.TransactionalEventListener;
import org.springframework.web.socket.WebSocketSession;

/**
 * Ends live {@code /ws/qr-orders} connections whose right to be there is gone. The handshake checks a connection once; this keeps
 * checking it for as long as it stays open, in two ways:
 * <ol>
 *   <li><b>Instantly, on an event</b> - a device terminated, a user disabled, a user's {@code token_version} bumped
 *       ({@link LiveSessionRevocationEvent}). It runs AFTER the publishing transaction commits (or at once when there was no
 *       transaction), so a rolled-back termination closes nothing.</li>
 *   <li><b>Every 60 seconds, by sweep</b> - the safety net for anything that changed without an event (a change made by hand in the
 *       database, an event lost to a restart, a server that restarted while the app kept its socket): it closes a connection whose
 *       token has expired, whose user is gone / disabled / on a newer {@code token_version}, or whose device has been terminated.</li>
 * </ol>
 * Every close is 1008 (policy violation) with a short reason; the apps already treat a close as "reconnect", and the reconnect is
 * then refused by the handshake for the same reason.
 */
@Component
public class LiveSessionRevoker {

    private static final Logger log = LoggerFactory.getLogger(LiveSessionRevoker.class);

    private final QrOrderBroadcastService broadcastService;
    private final AuthorityService authorityService;
    private final RealtimeStoreResolver storeResolver;

    /** Optional (unit tests build the revoker by hand): a device's pairing codes stop working with its feed. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private PairingCodeService pairingCodes;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private CustomerDisplayWebSocketHandler customerDisplayHandler;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private ScannerRelayWebSocketHandler scannerRelayHandler;

    public LiveSessionRevoker(QrOrderBroadcastService broadcastService, AuthorityService authorityService, RealtimeStoreResolver storeResolver) {
        this.broadcastService = broadcastService;
        this.authorityService = authorityService;
        this.storeResolver = storeResolver;
    }

    @TransactionalEventListener(fallbackExecution = true)
    public void onRevocation(LiveSessionRevocationEvent event) {
        int relayClosed = 0;
        if (pairingCodes != null) {
            java.util.List<String> revokedCodes = java.util.List.of();
            if (event.terminalId() != null) {
                revokedCodes = pairingCodes.revokeTerminalAndReturnCodes(event.terminalId());
            } else if (event.userId() != null) {
                revokedCodes = pairingCodes.revokeUserAndReturnCodes(event.userId());
            }
            for (String code : revokedCodes) {
                if (customerDisplayHandler != null) {
                    relayClosed += customerDisplayHandler.closeSession(code, event.reason());
                }
                if (scannerRelayHandler != null) {
                    relayClosed += scannerRelayHandler.closeSession(code, event.reason());
                }
            }
        }
        int closed = broadcastService.closeMatching(event::matches, event.reason()) + relayClosed;
        if (closed > 0) {
            log.info("Live sessions closed ({}): {} connection(s)", event.reason(), closed);
        }
    }

    @Scheduled(fixedDelay = 60_000, initialDelay = 60_000)
    public void sweep() {
        try {
            sweepOnce(Instant.now());
        } catch (RuntimeException e) {
            // never let one bad pass stop the schedule: the next tick tries again
            log.warn("Live-session sweep failed: {}", e.getMessage());
        }
    }

    /** One pass; separate from {@link #sweep()} so a test can run it at a chosen time. @return how many connections were closed */
    public int sweepOnce(Instant now) {
        int closed = 0;
        Map<String, AuthorityService.AuthState> users = new HashMap<>();
        Map<String, Boolean> terminated = new HashMap<>();
        for (Map.Entry<WebSocketSession, ConnInfo> entry : broadcastService.connections().entrySet()) {
            WebSocketSession session = entry.getKey();
            ConnInfo conn = entry.getValue();
            if (!session.isOpen()) {
                broadcastService.close(session, "gone"); // forget a socket that closed without telling us
                continue;
            }
            String why = staleReason(conn, now, users, terminated);
            if (why != null) {
                broadcastService.close(session, why);
                closed++;
            }
        }
        if (pairingCodes != null) {
            for (String code : pairingCodes.purgeExpiredAndReturnCodes()) {
                if (customerDisplayHandler != null) {
                    closed += customerDisplayHandler.closeSession(code, "Pairing expired");
                }
                if (scannerRelayHandler != null) {
                    closed += scannerRelayHandler.closeSession(code, "Pairing expired");
                }
            }
        }
        if (closed > 0) {
            log.info("Live-session sweep closed {} connection(s)", closed);
        }
        return closed;
    }

    /** Why {@code conn} no longer belongs on the feed, or null when it still does. One lookup per distinct user / device per pass. */
    private String staleReason(ConnInfo conn, Instant now, Map<String, AuthorityService.AuthState> users, Map<String, Boolean> terminated) {
        if (conn.expired(now)) {
            return "Token expired";
        }
        if (conn.email() != null) {
            AuthorityService.AuthState state = users.computeIfAbsent(conn.email(), e -> authorityService.authState(e).orElse(null));
            if (state == null || !state.active()) {
                return "User disabled";
            }
            if (state.tokenVersion() != conn.tokenVersion()) {
                return "Session no longer valid";
            }
        }
        if (conn.terminalId() != null && terminated.computeIfAbsent(conn.terminalId(), storeResolver::isTerminated)) {
            return "Device terminated";
        }
        return null;
    }
}
