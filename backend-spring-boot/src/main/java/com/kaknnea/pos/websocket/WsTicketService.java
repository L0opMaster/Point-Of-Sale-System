package com.kaknnea.pos.websocket;

import java.security.SecureRandom;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.Base64;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import org.springframework.stereotype.Service;

/**
 * Short-lived, single-use tickets for opening a live WebSocket. The app asks for one with its normal bearer token
 * ({@code POST /api/ws/ticket}) and opens the socket with {@code ?ticket=...} instead of putting the long-lived JWT in the URL, where
 * proxies and access logs keep it. A ticket is an opaque random string; everything it stands for stays on the server.
 *
 * <p>Held in memory: a ticket lives 30 seconds and is consumed by the first handshake that presents it, so a restart only costs the
 * app one more request. One server instance only (several instances would need a shared store).
 */
@Service
public class WsTicketService {

    public static final Duration TTL = Duration.ofSeconds(30);

    /**
     * What a ticket stands for: the connection as it was worked out when the ticket was issued.
     *
     * @param connection     who the socket belongs to (user, device, store, token version, token expiry)
     * @param how            how the store was worked out, for the log
     * @param expiresAt      when the ticket itself stops being accepted
     */
    public record Ticket(ConnInfo connection, String how, Instant expiresAt) {}

    private final Map<String, Ticket> tickets = new ConcurrentHashMap<>();
    private final SecureRandom random = new SecureRandom();
    private final Clock clock;

    public WsTicketService() {
        this(Clock.systemUTC());
    }

    WsTicketService(Clock clock) {
        this.clock = clock;
    }

    /** @return the opaque ticket string (43 url-safe characters, 256 random bits) */
    public String issue(ConnInfo connection, String how) {
        purgeExpired();
        byte[] bytes = new byte[32];
        random.nextBytes(bytes);
        String ticket = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
        tickets.put(ticket, new Ticket(connection, how, clock.instant().plus(TTL)));
        return ticket;
    }

    /** The ticket's connection, removing it: a second use, an unknown or an expired ticket gives null. */
    public Ticket consume(String ticket) {
        if (ticket == null || ticket.isBlank()) {
            return null;
        }
        Ticket found = tickets.remove(ticket.trim());
        if (found == null || !found.expiresAt().isAfter(clock.instant())) {
            return null;
        }
        return found;
    }

    private void purgeExpired() {
        Instant now = clock.instant();
        tickets.values().removeIf(t -> !t.expiresAt().isAfter(now));
    }
}
