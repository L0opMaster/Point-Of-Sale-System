package com.kaknnea.pos.websocket;

import java.util.Map;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.http.server.ServerHttpRequest;
import org.springframework.http.server.ServerHttpResponse;
import org.springframework.stereotype.Component;
import org.springframework.web.socket.WebSocketHandler;
import org.springframework.web.socket.server.HandshakeInterceptor;
import org.springframework.web.util.UriComponentsBuilder;

/**
 * The handshake of {@code /ws/qr-orders}: {@code ?ticket=} (from {@code POST /api/ws/ticket}) is consumed here and its connection stamped
 * on the session ({@link #TICKET_ATTRIBUTE}) for the handler. Without a ticket the old {@code ?token=<JWT>} is still let through to the
 * handler - which checks it as before - while {@code ws.legacy-token.enabled} is true (the default, so apps not yet updated keep
 * working); switched off, a socket without a valid ticket is refused before it opens.
 */
@Component
public class WsTicketHandshakeInterceptor implements HandshakeInterceptor {

    public static final String TICKET_ATTRIBUTE = "kaknnea.ws.ticket";

    private final WsTicketService tickets;
    private final boolean legacyTokenEnabled;

    public WsTicketHandshakeInterceptor(WsTicketService tickets, @Value("${ws.legacy-token.enabled:false}") boolean legacyTokenEnabled) {
        this.tickets = tickets;
        this.legacyTokenEnabled = legacyTokenEnabled;
    }

    @Override
    public boolean beforeHandshake(ServerHttpRequest request, ServerHttpResponse response, WebSocketHandler wsHandler,
            Map<String, Object> attributes) {
        var params = UriComponentsBuilder.fromUri(request.getURI()).build().getQueryParams();
        String ticket = params.getFirst("ticket");
        if (ticket != null) {
            WsTicketService.Ticket found = tickets.consume(ticket);
            if (found == null) {
                response.setStatusCode(HttpStatus.UNAUTHORIZED);
                return false;
            }
            attributes.put(TICKET_ATTRIBUTE, found);
            return true;
        }
        if (legacyTokenEnabled && params.getFirst("token") != null) {
            return true; // the handler checks the JWT, as it always did
        }
        response.setStatusCode(HttpStatus.UNAUTHORIZED);
        return false;
    }

    @Override
    public void afterHandshake(ServerHttpRequest request, ServerHttpResponse response, WebSocketHandler wsHandler, Exception exception) {
        // nothing to do
    }

    public boolean legacyTokenEnabled() {
        return legacyTokenEnabled;
    }
}
