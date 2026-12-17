package com.kaknnea.pos.websocket;

import org.springframework.context.ApplicationEventPublisher;

/**
 * "These live sockets must end now": published when a device is terminated, a user is disabled, or a user's {@code token_version} is
 * bumped (password change / reset, disable / enable). {@link LiveSessionRevoker} closes the matching {@code /ws/qr-orders}
 * connections with 1008 (policy violation) - after the publishing transaction COMMITS, so a rolled-back termination closes nothing.
 *
 * <p>Two shapes, never mixed:
 * <ul>
 *   <li>a device: every connection opened with that terminal id ({@link #forTerminal});</li>
 *   <li>a user: every connection of that user opened with a token OLDER than {@code minTokenVersion} ({@link #forUserSessionsBefore}) -
 *       a connection opened after the bump carries the new version and stays.</li>
 * </ul>
 *
 * @param userId          the user, for a user event; else null
 * @param terminalId      the device, for a device event; else null
 * @param minTokenVersion the user's NEW token version, for a user event: connections below it end; else null
 * @param reason          short text for the close frame and the log (the protocol allows 123 bytes)
 */
public record LiveSessionRevocationEvent(Long userId, String terminalId, Integer minTokenVersion, String reason) {

    public static LiveSessionRevocationEvent forTerminal(String terminalId, String reason) {
        return new LiveSessionRevocationEvent(null, terminalId, null, reason);
    }

    public static LiveSessionRevocationEvent forUserSessionsBefore(Long userId, int newTokenVersion, String reason) {
        return new LiveSessionRevocationEvent(userId, null, newTokenVersion, reason);
    }

    /** Does this event end the connection described by {@code conn}? */
    public boolean matches(ConnInfo conn) {
        if (terminalId != null) {
            return !terminalId.isBlank() && terminalId.equals(conn.terminalId());
        }
        return userId != null && minTokenVersion != null && userId.equals(conn.userId()) && conn.tokenVersion() < minTokenVersion;
    }

    /** Publishes {@code event} when there is a publisher (a service built by hand in a unit test has none). */
    public static void publish(ApplicationEventPublisher publisher, LiveSessionRevocationEvent event) {
        if (publisher != null) {
            publisher.publishEvent(event);
        }
    }
}
