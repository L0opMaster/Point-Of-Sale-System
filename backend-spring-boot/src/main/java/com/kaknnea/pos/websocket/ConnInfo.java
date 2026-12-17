package com.kaknnea.pos.websocket;

import java.time.Instant;

/**
 * Who a live {@code /ws/qr-orders} connection belongs to, fixed when it connects. The registry used to keep only a store id per
 * socket, which made it impossible to find "the sockets of this device" or "of this user" when that device is terminated or that
 * user is disabled; this is what lets {@link LiveSessionRevoker} close exactly those.
 *
 * @param userId       the signed-in user
 * @param email        the same user, for log lines
 * @param terminalId   the device the token was issued to (claim "tid"); null when the token carries none
 * @param storeId      the one store whose events this connection receives; null when it could not be identified (ENFORCE: it receives nothing)
 * @param allStores    true for an owner's / all-stores user's screen that is not fixed to a store: every store's events
 * @param tokenVersion the user's {@code token_version} in the token (claim "ver"); a later bump makes the connection stale
 * @param expiresAt    when the token expires (claim "exp"); null when unknown, in which case only the other rules close it
 */
public record ConnInfo(Long userId, String email, String terminalId, Long storeId, boolean allStores, int tokenVersion, Instant expiresAt) {

    /** True once the token this connection was opened with has expired. */
    public boolean expired(Instant now) {
        return expiresAt != null && !expiresAt.isAfter(now);
    }
}
