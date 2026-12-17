package com.kaknnea.pos.websocket;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneOffset;
import org.junit.jupiter.api.Test;

/**
 * The three in-memory pieces of the WebSocket hardening, with a clock the test moves: tickets are single-use and live 30 seconds;
 * pairing codes are server-made, tied to their relay, user and device, live 5 minutes until paired and then 12 hours; wrong codes are
 * limited per address.
 */
class PairingAndTicketServicesTest {

    /** A clock the test can move forward. */
    private static final class MovableClock extends Clock {
        private Instant now = Instant.parse("2026-10-28T10:00:00Z");

        void advance(Duration d) {
            now = now.plus(d);
        }

        @Override
        public java.time.ZoneId getZone() {
            return ZoneOffset.UTC;
        }

        @Override
        public Clock withZone(java.time.ZoneId zone) {
            return this;
        }

        @Override
        public Instant instant() {
            return now;
        }
    }

    private static ConnInfo conn(long userId, String terminal) {
        return new ConnInfo(userId, "u" + userId + "@x", terminal, 1L, false, 0, null);
    }

    // ── tickets ─────────────────────────────────────────────────────────

    @Test
    void aTicketIsOpaque_singleUse_andDiesAfterThirtySeconds() {
        MovableClock clock = new MovableClock();
        WsTicketService tickets = new WsTicketService(clock);

        String t = tickets.issue(conn(1, "T-1"), "device");
        assertTrue(t.length() >= 40 && !t.contains("u1@x"), "opaque: nothing of the user in it");
        assertNotEquals(t, tickets.issue(conn(1, "T-1"), "device"));

        WsTicketService.Ticket used = tickets.consume(t);
        assertNotNull(used);
        assertEquals("T-1", used.connection().terminalId());
        assertNull(tickets.consume(t), "a second use is refused");

        String late = tickets.issue(conn(1, "T-1"), "device");
        clock.advance(Duration.ofSeconds(30));
        assertNull(tickets.consume(late), "expired at 30 s");
        assertNull(tickets.consume(null));
        assertNull(tickets.consume("not-a-ticket"));
    }

    // ── pairing codes ───────────────────────────────────────────────────

    @Test
    void aCodeHasTheFormatTheAppsParse_andOpensOnlyItsOwnRelay() {
        PairingCodeService codes = new PairingCodeService(new MovableClock());
        String code = codes.issue(PairingCodeService.Kind.SCANNER, 1L, "T-POS", 7L);
        assertTrue(code.matches("^[A-HJ-NP-Z2-9]{8}$"), code);

        assertNull(codes.joinAsPeer(PairingCodeService.Kind.CUSTOMER_DISPLAY, code), "a scanner code does not open a display room");
        assertNull(codes.joinAsPeer(PairingCodeService.Kind.SCANNER, "ABCDEFGH"), "a code the server never issued");
        assertNotNull(codes.joinAsPeer(PairingCodeService.Kind.SCANNER, code.toLowerCase()), "case does not matter");
    }

    @Test
    void thePosSideMustBeTheSameUserOnTheSameDevice() {
        PairingCodeService codes = new PairingCodeService(new MovableClock());
        String code = codes.issue(PairingCodeService.Kind.CUSTOMER_DISPLAY, 1L, "T-POS", 7L);

        assertNotNull(codes.joinAsPos(PairingCodeService.Kind.CUSTOMER_DISPLAY, code, conn(7, "T-POS")));
        assertNull(codes.joinAsPos(PairingCodeService.Kind.CUSTOMER_DISPLAY, code, conn(8, "T-POS")), "another user");
        assertNull(codes.joinAsPos(PairingCodeService.Kind.CUSTOMER_DISPLAY, code, conn(7, "T-OTHER")), "another device");
        assertNull(codes.joinAsPos(PairingCodeService.Kind.CUSTOMER_DISPLAY, code, null), "no ticket");
    }

    @Test
    void anUnpairedCodeLivesFiveMinutes_aPairedOneTwelveHours() {
        MovableClock clock = new MovableClock();
        PairingCodeService codes = new PairingCodeService(clock);

        String unpaired = codes.issue(PairingCodeService.Kind.SCANNER, 1L, "T-1", 7L);
        clock.advance(Duration.ofMinutes(5));
        assertNull(codes.joinAsPeer(PairingCodeService.Kind.SCANNER, unpaired), "nobody joined within 5 minutes");

        String paired = codes.issue(PairingCodeService.Kind.SCANNER, 1L, "T-1", 7L);
        assertNotNull(codes.joinAsPeer(PairingCodeService.Kind.SCANNER, paired));
        clock.advance(Duration.ofHours(6));
        assertNotNull(codes.joinAsPeer(PairingCodeService.Kind.SCANNER, paired), "the phone reconnects after a drop");
        assertNotNull(codes.joinAsPos(PairingCodeService.Kind.SCANNER, paired, conn(7, "T-1")), "and so does the POS");
    }

    @Test
    void aRevokedDevicesCodesStopWorking() {
        PairingCodeService codes = new PairingCodeService(new MovableClock());
        String mine = codes.issue(PairingCodeService.Kind.SCANNER, 1L, "T-LOST", 7L);
        String other = codes.issue(PairingCodeService.Kind.SCANNER, 1L, "T-OK", 7L);

        codes.revokeTerminal("T-LOST");

        assertNull(codes.joinAsPeer(PairingCodeService.Kind.SCANNER, mine));
        assertNotNull(codes.joinAsPeer(PairingCodeService.Kind.SCANNER, other));
    }

    // ── rate limit ──────────────────────────────────────────────────────

    @Test
    void tenWrongCodesInAMinuteBlockThatAddressOnly_untilTheyAge() {
        MovableClock clock = new MovableClock();
        PairingRateLimiter limiter = new PairingRateLimiter(clock);
        for (int i = 0; i < PairingRateLimiter.MAX_FAILURES; i++) {
            assertTrue(limiter.allowed("10.0.0.1"));
            limiter.recordFailure("10.0.0.1");
        }
        assertFalse(limiter.allowed("10.0.0.1"));
        assertTrue(limiter.allowed("10.0.0.2"), "another address is not affected");

        clock.advance(PairingRateLimiter.WINDOW);
        assertTrue(limiter.allowed("10.0.0.1"), "allowed again once the failures leave the window");
    }
}
