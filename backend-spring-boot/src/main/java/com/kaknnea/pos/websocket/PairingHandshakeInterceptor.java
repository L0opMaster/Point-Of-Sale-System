package com.kaknnea.pos.websocket;

import java.net.InetSocketAddress;
import java.util.Map;
import org.springframework.http.HttpStatus;
import org.springframework.http.server.ServerHttpRequest;
import org.springframework.http.server.ServerHttpResponse;
import org.springframework.web.socket.WebSocketHandler;
import org.springframework.web.socket.server.HandshakeInterceptor;
import org.springframework.web.util.UriComponentsBuilder;

/**
 * The handshake of a pairing relay ({@code /ws/scanner}, {@code /ws/customer-display}): the socket opens only with a server-issued code
 * ({@link PairingCodeService}). The POS side ({@code role=pos}) must also bring a WebSocket ticket of the user and device the code was
 * issued to; the phone / display side brings the code alone. A wrong code counts against the caller's address
 * ({@link PairingRateLimiter}); too many and the address gets 429 for a minute. The handlers keep their own room logic unchanged.
 *
 * <p>{@code ws.legacy-pairing.enabled} (off by default) lets a code the server did not issue through, for POS builds that still make
 * up their own codes - the rate limit still applies.
 */
public class PairingHandshakeInterceptor implements HandshakeInterceptor {

    private final PairingCodeService.Kind kind;
    private final PairingCodeService codes;
    private final WsTicketService tickets;
    private final PairingRateLimiter limiter;
    private final boolean legacyPairingEnabled;

    public PairingHandshakeInterceptor(PairingCodeService.Kind kind, PairingCodeService codes, WsTicketService tickets, PairingRateLimiter limiter,
            boolean legacyPairingEnabled) {
        this.kind = kind;
        this.codes = codes;
        this.tickets = tickets;
        this.limiter = limiter;
        this.legacyPairingEnabled = legacyPairingEnabled;
    }

    @Override
    public boolean beforeHandshake(ServerHttpRequest request, ServerHttpResponse response, WebSocketHandler wsHandler,
            Map<String, Object> attributes) {
        String address = address(request);
        if (!limiter.allowed(address)) {
            response.setStatusCode(HttpStatus.TOO_MANY_REQUESTS);
            return false;
        }
        var params = UriComponentsBuilder.fromUri(request.getURI()).build().getQueryParams();
        String code = params.getFirst("session");
        String role = params.getFirst("role") == null ? "" : params.getFirst("role").trim().toLowerCase(java.util.Locale.ROOT);
        boolean ok;
        if ("pos".equals(role)) {
            WsTicketService.Ticket ticket = tickets.consume(params.getFirst("ticket"));
            ok = ticket != null && codes.joinAsPos(kind, code, ticket.connection()) != null;
            if (!ok && legacyPairingEnabled && ticket == null && params.getFirst("ticket") == null) {
                ok = true;
            }
        } else if (kind.peerRole.equals(role)) {
            ok = codes.joinAsPeer(kind, code) != null || legacyPairingEnabled;
        } else {
            ok = false;
        }
        if (!ok) {
            limiter.recordFailure(address);
            response.setStatusCode(HttpStatus.FORBIDDEN);
        }
        return ok;
    }

    @Override
    public void afterHandshake(ServerHttpRequest request, ServerHttpResponse response, WebSocketHandler wsHandler, Exception exception) {
        // nothing to do
    }

    private static String address(ServerHttpRequest request) {
        InetSocketAddress remote = request.getRemoteAddress();
        return remote == null || remote.getAddress() == null ? "?" : remote.getAddress().getHostAddress();
    }
}
