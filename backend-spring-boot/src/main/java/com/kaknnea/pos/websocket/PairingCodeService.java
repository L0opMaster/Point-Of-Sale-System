package com.kaknnea.pos.websocket;

import java.security.SecureRandom;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.ConcurrentHashMap;
import org.springframework.stereotype.Service;

/**
 * Server-issued pairing codes for the two 1:1 relays: a phone scanner ({@code /ws/scanner}) or a customer display
 * ({@code /ws/customer-display}) joins the POS that asked for the code. The code used to be made up by the POS itself, so any device that
 * knew or guessed one could join (or open the POS side of) any room. Now:
 * <ul>
 *   <li>only a signed-in POS gets a code ({@code POST /api/pairing-codes}), recorded with its store, device and user;</li>
 *   <li>the POS side of the room must come back with a WebSocket ticket of that same user and device;</li>
 *   <li>the phone / display side needs the code while it is valid: 5 minutes to pair; once the other side has joined, the pair may
 *       reconnect for {@link #PAIRED_TTL};</li>
 *   <li>wrong codes are counted per address by {@link PairingRateLimiter}.</li>
 * </ul>
 * Codes keep the format the scanner / display apps already parse (8 characters of A-Z and 2-9, without the look-alikes I, O, 0, 1),
 * so those apps are unchanged. In memory: a restart ends every pairing (the POS asks for a new code).
 */
@Service
public class PairingCodeService {

    public enum Kind {
        SCANNER("scanner"),
        CUSTOMER_DISPLAY("display");

        /** The role the joining (non-POS) side declares on the socket. */
        public final String peerRole;

        Kind(String peerRole) {
            this.peerRole = peerRole;
        }
    }

    public static final Duration UNPAIRED_TTL = Duration.ofMinutes(5);
    public static final Duration PAIRED_TTL = Duration.ofHours(12);
    private static final String ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";

    /** One issued code. {@code paired} once the phone / display joined at least once. */
    public record Pairing(Kind kind, Long storeId, String terminalId, Long userId, Instant expiresAt, boolean paired) {}

    private final Map<String, Pairing> codes = new ConcurrentHashMap<>();
    private final SecureRandom random = new SecureRandom();
    private final Clock clock;

    public PairingCodeService() {
        this(Clock.systemUTC());
    }

    PairingCodeService(Clock clock) {
        this.clock = clock;
    }

    public String issue(Kind kind, Long storeId, String terminalId, Long userId) {
        purgeExpired();
        String code;
        do {
            StringBuilder b = new StringBuilder(8);
            for (int i = 0; i < 8; i++) {
                b.append(ALPHABET.charAt(random.nextInt(ALPHABET.length())));
            }
            code = b.toString();
        } while (codes.putIfAbsent(code, new Pairing(kind, storeId, terminalId, userId, clock.instant().plus(UNPAIRED_TTL), false)) != null);
        return code;
    }

    /** The phone / display side: the code must be a live code of this relay. A first successful join turns it into a long-lived pair. */
    public Pairing joinAsPeer(Kind kind, String code) {
        Pairing p = live(kind, code);
        if (p == null) {
            return null;
        }
        Pairing paired = new Pairing(p.kind(), p.storeId(), p.terminalId(), p.userId(), clock.instant().plus(PAIRED_TTL), true);
        codes.put(normalize(code), paired);
        return paired;
    }

    /** The POS side: a live code of this relay that was issued to the same user on the same device as {@code conn}. */
    public Pairing joinAsPos(Kind kind, String code, ConnInfo conn) {
        Pairing p = live(kind, code);
        if (p == null || conn == null || !Objects.equals(p.userId(), conn.userId()) || !Objects.equals(p.terminalId(), conn.terminalId())) {
            return null;
        }
        return p;
    }

    /** A terminated or moved device's codes stop working at once (no new join; established sockets end with the device's feed). */
    public void revokeTerminal(String terminalId) {
        revokeTerminalAndReturnCodes(terminalId);
    }

    /** Revokes all pairing codes for {@code terminalId} and returns the revoked session codes so live relay sockets can be closed. */
    public java.util.List<String> revokeTerminalAndReturnCodes(String terminalId) {
        if (terminalId == null) {
            return java.util.List.of();
        }
        java.util.List<String> revoked = new java.util.ArrayList<>();
        codes.entrySet().removeIf(entry -> {
            if (terminalId.equals(entry.getValue().terminalId())) {
                revoked.add(entry.getKey());
                return true;
            }
            return false;
        });
        return revoked;
    }

    /** Revokes all pairing codes issued for {@code userId} and returns the revoked session codes so live relay sockets can be closed. */
    public java.util.List<String> revokeUserAndReturnCodes(Long userId) {
        if (userId == null) {
            return java.util.List.of();
        }
        java.util.List<String> revoked = new java.util.ArrayList<>();
        codes.entrySet().removeIf(entry -> {
            if (userId.equals(entry.getValue().userId())) {
                revoked.add(entry.getKey());
                return true;
            }
            return false;
        });
        return revoked;
    }

    /** Returns every active/revoked code whose TTL has elapsed so any orphaned relay rooms can also be swept. */
    public java.util.List<String> purgeExpiredAndReturnCodes() {
        Instant now = clock.instant();
        java.util.List<String> expired = new java.util.ArrayList<>();
        codes.entrySet().removeIf(entry -> {
            if (!entry.getValue().expiresAt().isAfter(now)) {
                expired.add(entry.getKey());
                return true;
            }
            return false;
        });
        return expired;
    }

    private Pairing live(Kind kind, String code) {
        if (code == null) {
            return null;
        }
        Pairing p = codes.get(normalize(code));
        if (p == null || p.kind() != kind || !p.expiresAt().isAfter(clock.instant())) {
            return null;
        }
        return p;
    }

    private static String normalize(String code) {
        return code.trim().toUpperCase(java.util.Locale.ROOT);
    }

    private void purgeExpired() {
        Instant now = clock.instant();
        codes.values().removeIf(p -> !p.expiresAt().isAfter(now));
    }
}
