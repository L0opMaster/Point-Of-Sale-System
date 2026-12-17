package com.kaknnea.pos.websocket;

import com.kaknnea.pos.security.AuthorityService;
import com.kaknnea.pos.security.JwtUtil;
import com.kaknnea.pos.service.QrOrderBroadcastService;
import com.kaknnea.pos.service.RealtimeStoreResolver;
import java.net.URI;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Component;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.WebSocketSession;
import org.springframework.web.socket.handler.TextWebSocketHandler;
import org.springframework.web.util.UriComponentsBuilder;

/**
 * POS-facing feed of QR-order events. Unlike the pairing sockets
 * (CustomerDisplayWebSocketHandler/ScannerRelayWebSocketHandler), this one
 * carries real order/table data, so — even though /ws/** is permitAll at the
 * HTTP security layer — the handshake requires a valid staff JWT passed as
 * ?token=, verified here with the same JwtUtil used for REST auth.
 */
@Slf4j
@Component
@RequiredArgsConstructor
public class QrOrderBroadcastWebSocketHandler extends TextWebSocketHandler {
    private final JwtUtil jwtUtil;
    private final QrOrderBroadcastService broadcastService;
    private final RealtimeStoreResolver storeResolver;
    private final AuthorityService authorityService;

    @Override
    public void afterConnectionEstablished(WebSocketSession session) throws Exception {
        // The normal path: a ticket from POST /api/ws/ticket, checked and consumed by WsTicketHandshakeInterceptor. It was issued under a
        // token that passed JwtAuthFilter at most 30 seconds ago; the device and the user are checked once more here, as on the old path.
        if (session.getAttributes().get(WsTicketHandshakeInterceptor.TICKET_ATTRIBUTE) instanceof WsTicketService.Ticket ticket) {
            ConnInfo info = ticket.connection();
            if (storeResolver.isTerminated(info.terminalId())) {
                session.close(new CloseStatus(1008, "Device terminated"));
                return;
            }
            AuthorityService.AuthState state = info.email() == null ? null : authorityService.authState(info.email()).orElse(null);
            if (state == null || !state.active() || state.tokenVersion() != info.tokenVersion()) {
                session.close(new CloseStatus(1008, "Session no longer valid"));
                return;
            }
            broadcastService.register(session, info, ticket.how());
            return;
        }
        // The legacy path (?token=<JWT>), only while ws.legacy-token.enabled; the interceptor refuses it otherwise.
        String token = extractToken(session.getUri());
        if (token == null || token.isBlank()) {
            session.close(new CloseStatus(1008, "Missing auth token"));
            return;
        }
        JwtUtil.JwtUser user;
        try {
            user = jwtUtil.parse(token);
        } catch (Exception ex) {
            session.close(new CloseStatus(1008, "Invalid or expired token"));
            return;
        }
        if (storeResolver.isTerminated(user.terminalId())) {
            session.close(new CloseStatus(1008, "Device terminated"));
            return;
        }
        // The same test REST applies on every request (JwtAuthFilter): a disabled user, or a token issued before a password change /
        // disable, is not let in. Without it a revoked token could sit on the feed until the next sweep.
        AuthorityService.AuthState state = user.email() == null ? null : authorityService.authState(user.email()).orElse(null);
        if (state == null || !state.active() || state.tokenVersion() != user.tokenVersion()) {
            session.close(new CloseStatus(1008, "Session no longer valid"));
            return;
        }
        // The branch this connection belongs to (device, single membership, only store, or the optional ?storeId=): from now on it is
        // sent only that branch's events. The URL and the apps are unchanged.
        Long sentStoreId = parseStoreId(UriComponentsBuilder.fromUri(session.getUri()).build().getQueryParams().getFirst("storeId"));
        RealtimeStoreResolver.Connection connection = storeResolver.identify(user, sentStoreId);
        ConnInfo info = new ConnInfo(state.userId(), user.email(), blankToNull(user.terminalId()), connection.storeId(), connection.allStores(),
                user.tokenVersion(), user.expiresAt());
        broadcastService.register(session, info, connection.how());
    }

    private static String blankToNull(String value) {
        return value == null || value.isBlank() ? null : value.trim();
    }

    private static Long parseStoreId(String raw) {
        try {
            return raw == null || raw.isBlank() ? null : Long.valueOf(raw.trim());
        } catch (NumberFormatException e) {
            return null;
        }
    }

    @Override
    public void afterConnectionClosed(WebSocketSession session, CloseStatus status) {
        broadcastService.unregister(session);
    }

    @Override
    public void handleTransportError(WebSocketSession session, Throwable exception) throws Exception {
        broadcastService.unregister(session);
        log.debug("QR order broadcast transport error for {}: {}", session.getId(), exception.getMessage());
        if (session.isOpen()) {
            session.close(CloseStatus.SERVER_ERROR);
        }
    }

    private String extractToken(URI uri) {
        if (uri == null) {
            return null;
        }
        return UriComponentsBuilder.fromUri(uri).build().getQueryParams().getFirst("token");
    }
}
