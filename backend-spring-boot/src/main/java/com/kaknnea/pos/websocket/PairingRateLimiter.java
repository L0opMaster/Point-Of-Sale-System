package com.kaknnea.pos.websocket;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayDeque;
import java.util.Deque;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import org.springframework.stereotype.Component;

/**
 * Brute-force brake for the pairing relays: an address that presented {@link #MAX_FAILURES} wrong codes within {@link #WINDOW} is refused
 * (HTTP 429 on the handshake) until the oldest of those failures leaves the window. With 32^8 codes and at most 10 tries a minute per
 * address, guessing a live code is out of reach. The address is the one the server sees (behind a proxy, configure forwarded headers so
 * it is the client's).
 */
@Component
public class PairingRateLimiter {

    public static final int MAX_FAILURES = 10;
    public static final Duration WINDOW = Duration.ofMinutes(1);

    private final Map<String, Deque<Instant>> failures = new ConcurrentHashMap<>();
    private final Clock clock;

    public PairingRateLimiter() {
        this(Clock.systemUTC());
    }

    PairingRateLimiter(Clock clock) {
        this.clock = clock;
    }

    /** True while {@code address} may still try. */
    public boolean allowed(String address) {
        Deque<Instant> recent = failures.get(key(address));
        if (recent == null) {
            return true;
        }
        synchronized (recent) {
            prune(recent);
            return recent.size() < MAX_FAILURES;
        }
    }

    public void recordFailure(String address) {
        Deque<Instant> recent = failures.computeIfAbsent(key(address), a -> new ArrayDeque<>());
        synchronized (recent) {
            prune(recent);
            recent.addLast(clock.instant());
        }
    }

    private void prune(Deque<Instant> recent) {
        Instant cutoff = clock.instant().minus(WINDOW);
        while (!recent.isEmpty() && !recent.peekFirst().isAfter(cutoff)) {
            recent.pollFirst();
        }
    }

    private static String key(String address) {
        return address == null ? "?" : address;
    }
}
