package com.kaknnea.pos.websocket;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.kaknnea.pos.security.AuthorityService;
import com.kaknnea.pos.service.QrOrderBroadcastService;
import com.kaknnea.pos.service.RealtimeStoreResolver;
import com.kaknnea.pos.service.SettingsService;
import java.time.Instant;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.WebSocketSession;

/**
 * Live-session revocation, without a database or a server: the registry holds {@link ConnInfo}, an event closes exactly the matching
 * sockets with 1008, and the 60-second sweep closes the ones whose token expired, whose user is disabled / on a newer token version,
 * or whose device was terminated - and leaves everyone else alone.
 */
class LiveSessionRevokerTest {

    private static final Instant NOW = Instant.parse("2026-10-28T10:00:00Z");

    private QrOrderBroadcastService registry;
    private AuthorityService authority;
    private RealtimeStoreResolver resolver;
    private LiveSessionRevoker revoker;

    @BeforeEach
    void setUp() {
        registry = new QrOrderBroadcastService(new ObjectMapper(), mock(SettingsService.class));
        authority = mock(AuthorityService.class);
        resolver = mock(RealtimeStoreResolver.class);
        revoker = new LiveSessionRevoker(registry, authority, resolver);
    }

    private WebSocketSession connect(long userId, String email, String terminal, int version, Instant expiresAt) {
        WebSocketSession session = mock(WebSocketSession.class);
        when(session.isOpen()).thenReturn(true);
        when(session.getId()).thenReturn(email + "/" + terminal);
        registry.register(session, new ConnInfo(userId, email, terminal, 1L, false, version, expiresAt), "test");
        return session;
    }

    private void userIs(String email, long id, boolean active, int version) {
        when(authority.authState(email)).thenReturn(Optional.of(new AuthorityService.AuthState(id, active, version)));
    }

    private void assertClosedPolicyViolation(WebSocketSession session) throws Exception {
        ArgumentCaptor<CloseStatus> status = ArgumentCaptor.forClass(CloseStatus.class);
        verify(session).close(status.capture());
        assertEquals(1008, status.getValue().getCode(), "1008 policy violation");
    }

    // ── event-driven closing ────────────────────────────────────────────

    @Test
    void aTerminatedDeviceLosesItsSocketsAndNobodyElsesDo() throws Exception {
        WebSocketSession lost = connect(1, "a@x", "T-LOST", 0, NOW.plusSeconds(600));
        WebSocketSession sameUserOtherDevice = connect(1, "a@x", "T-OTHER", 0, NOW.plusSeconds(600));
        WebSocketSession otherUser = connect(2, "b@x", "T-B", 0, NOW.plusSeconds(600));

        revoker.onRevocation(LiveSessionRevocationEvent.forTerminal("T-LOST", "Device terminated"));

        assertClosedPolicyViolation(lost);
        verify(sameUserOtherDevice, never()).close(any(CloseStatus.class));
        verify(otherUser, never()).close(any(CloseStatus.class));
        assertEquals(2, registry.connections().size(), "the closed socket is forgotten at once");
    }

    @Test
    void aTokenVersionBumpEndsTheUsersOlderSessionsOnEveryDevice_butNotOneOpenedAfterTheBump() throws Exception {
        WebSocketSession phone = connect(1, "a@x", "T-PHONE", 3, NOW.plusSeconds(600));
        WebSocketSession till = connect(1, "a@x", "T-TILL", 3, NOW.plusSeconds(600));
        WebSocketSession afterBump = connect(1, "a@x", "T-NEW", 4, NOW.plusSeconds(600));
        WebSocketSession someoneElse = connect(2, "b@x", "T-B", 3, NOW.plusSeconds(600));

        revoker.onRevocation(LiveSessionRevocationEvent.forUserSessionsBefore(1L, 4, "Password changed, sign in again"));

        assertClosedPolicyViolation(phone);
        assertClosedPolicyViolation(till);
        verify(afterBump, never()).close(any(CloseStatus.class));
        verify(someoneElse, never()).close(any(CloseStatus.class));
    }

    @Test
    void theCloseFrameCarriesTheReason() throws Exception {
        WebSocketSession s = connect(1, "a@x", "T-1", 0, NOW.plusSeconds(60));
        revoker.onRevocation(LiveSessionRevocationEvent.forTerminal("T-1", "Device terminated"));
        ArgumentCaptor<CloseStatus> status = ArgumentCaptor.forClass(CloseStatus.class);
        verify(s).close(status.capture());
        assertEquals("Device terminated", status.getValue().getReason());
    }

    @Test
    void anEventNeverMatchesAConnectionWithoutADevice_orAnEventWithoutATarget() {
        ConnInfo noDevice = new ConnInfo(1L, "a@x", null, 1L, false, 0, null);
        assertFalse(LiveSessionRevocationEvent.forTerminal("T-1", "r").matches(noDevice));
        assertFalse(LiveSessionRevocationEvent.forTerminal("", "r").matches(new ConnInfo(1L, "a@x", "", 1L, false, 0, null)));
        assertFalse(new LiveSessionRevocationEvent(null, null, null, "r").matches(noDevice), "an event with no target closes nothing");
        assertTrue(LiveSessionRevocationEvent.forUserSessionsBefore(1L, 1, "r").matches(noDevice), "a user event reaches a connection with no device");
    }

    // ── the 60-second sweep ─────────────────────────────────────────────

    @Test
    void theSweepClosesAnExpiredTokenAndLeavesAHealthyOneAlone() throws Exception {
        userIs("a@x", 1, true, 0);
        userIs("b@x", 2, true, 0);
        WebSocketSession expired = connect(1, "a@x", "T-1", 0, NOW.minusSeconds(1));
        WebSocketSession healthy = connect(2, "b@x", "T-2", 0, NOW.plusSeconds(600));
        when(resolver.isTerminated(any())).thenReturn(false);

        assertEquals(1, revoker.sweepOnce(NOW));

        assertClosedPolicyViolation(expired);
        verify(healthy, never()).close(any(CloseStatus.class));
    }

    @Test
    void theSweepClosesAVersionStaleSession_aDisabledUser_andADeletedUser() throws Exception {
        userIs("stale@x", 1, true, 5);   // the token carries version 4
        userIs("off@x", 2, false, 4);
        when(authority.authState("gone@x")).thenReturn(Optional.empty());
        WebSocketSession stale = connect(1, "stale@x", "T-1", 4, NOW.plusSeconds(600));
        WebSocketSession off = connect(2, "off@x", "T-2", 4, NOW.plusSeconds(600));
        WebSocketSession gone = connect(3, "gone@x", "T-3", 4, NOW.plusSeconds(600));

        assertEquals(3, revoker.sweepOnce(NOW));

        assertClosedPolicyViolation(stale);
        assertClosedPolicyViolation(off);
        assertClosedPolicyViolation(gone);
        assertTrue(registry.connections().isEmpty());
    }

    @Test
    void theSweepClosesADeviceTerminatedWithoutAnEvent() throws Exception {
        userIs("a@x", 1, true, 0);
        when(resolver.isTerminated("T-DEAD")).thenReturn(true);
        when(resolver.isTerminated("T-OK")).thenReturn(false);
        WebSocketSession dead = connect(1, "a@x", "T-DEAD", 0, NOW.plusSeconds(600));
        WebSocketSession ok = connect(1, "a@x", "T-OK", 0, NOW.plusSeconds(600));

        assertEquals(1, revoker.sweepOnce(NOW));

        assertClosedPolicyViolation(dead);
        verify(ok, never()).close(any(CloseStatus.class));
    }

    @Test
    void theSweepForgetsASocketThatClosedWithoutTellingUs_andNeverTriesToCloseItAgain() throws Exception {
        WebSocketSession dropped = mock(WebSocketSession.class);
        when(dropped.isOpen()).thenReturn(false);
        when(dropped.getId()).thenReturn("dropped");
        registry.register(dropped, new ConnInfo(1L, "a@x", "T-1", 1L, false, 0, null), "test");

        assertEquals(0, revoker.sweepOnce(NOW), "forgetting a dead socket is not a revocation");

        assertTrue(registry.connections().isEmpty());
        verify(dropped, never()).close(any(CloseStatus.class));
    }

    @Test
    void oneSocketThatFailsToCloseDoesNotStopTheOthers() throws Exception {
        WebSocketSession broken = connect(1, "a@x", "T-1", 0, NOW.plusSeconds(600));
        org.mockito.Mockito.doThrow(new java.io.IOException("boom")).when(broken).close(any(CloseStatus.class));
        WebSocketSession fine = connect(2, "b@x", "T-1", 0, NOW.plusSeconds(600));

        revoker.onRevocation(LiveSessionRevocationEvent.forTerminal("T-1", "Device terminated"));

        assertClosedPolicyViolation(fine);
        assertTrue(registry.connections().isEmpty(), "both are forgotten");
    }

    @Test
    void aTokenWithNoExpiryIsNotClosedForExpiry() {
        userIs("a@x", 1, true, 0);
        when(resolver.isTerminated(any())).thenReturn(false);
        connect(1, "a@x", "T-1", 0, null);

        assertEquals(0, revoker.sweepOnce(NOW.plusSeconds(86_400)));
    }
}
