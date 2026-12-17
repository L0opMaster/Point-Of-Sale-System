package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.SecurityDtos;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.service.AuthService;
import com.kaknnea.pos.service.DeviceService;
import com.kaknnea.pos.service.QrOrderBroadcastService;
import com.kaknnea.pos.websocket.ConnInfo;
import com.kaknnea.pos.websocket.LiveSessionRevocationEvent;
import com.kaknnea.pos.websocket.LiveSessionRevoker;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.WebSocketSession;

/**
 * Live-session revocation against the real services and the real registry. NOT {@code @Transactional}: the close is bound to the commit
 * of the publishing transaction, so each service call must really commit (or really roll back). Everything it creates is deleted again.
 *
 * <p>Covers the three triggers - a device terminated, a user disabled, a password changed (token_version bumped) - that a rolled-back
 * change ends nothing, and that the 60-second sweep catches what changed without an event.
 */
@SpringBootTest
@AutoConfigureMockMvc
@TestPropertySource(locations = "classpath:application-test.properties")
class LiveSessionRevocationIntegrationTest {

    private static final String[] OWNER = {"ROLE_OWNER", "PERM_SYSTEM_GLOBAL_ACCESS", "PERM_SHIFTS_REGISTERS_VIEW", "PERM_DEVICE_TERMINATE",
            "PERM_DEVICE_TERMINATE_ALL", "PERM_USERS_VIEW", "PERM_USERS_STATUS_MANAGE", "PERM_SHIFTS_REGISTERS_BIND_DEVICE"};
    private static final String OLD_PASSWORD = "old-Passw0rd!";

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private DeviceRepository devices;
    @Autowired private UserRepository users;
    @Autowired private DeviceService deviceService;
    @Autowired private AuthService authService;
    @Autowired private QrOrderBroadcastService registry;
    @Autowired private LiveSessionRevoker revoker;
    @Autowired private ApplicationEventPublisher publisher;
    @Autowired private PlatformTransactionManager tm;
    @Autowired private PasswordEncoder encoder;

    private Phase1Fixtures fx;
    private Store store;
    private User owner;
    private User victim;
    private String deviceLost;
    private String deviceOther;
    private final List<WebSocketSession> opened = new ArrayList<>();

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        StoreTerminals terminals = new StoreTerminals(devices, ctx.getBean(com.kaknnea.pos.repository.RegisterRepository.class),
                ctx.getBean(com.kaknnea.pos.repository.StoreRepository.class));
        store = fx.store("Lr");
        owner = fx.user("lrOwner");
        victim = fx.member("lrVictim", store);
        victim.setPasswordHash(encoder.encode(OLD_PASSWORD));
        victim = users.saveAndFlush(victim);
        deviceLost = terminals.forStore(store.getId());
        // a second device of the same store: StoreTerminals gives one per store, so build it by hand
        com.kaknnea.pos.domain.Register register = new com.kaknnea.pos.domain.Register();
        register.setStore(store);
        register.setCode("LR-" + java.util.UUID.randomUUID().toString().substring(0, 8));
        register.setName("Lr second register");
        register = ctx.getBean(com.kaknnea.pos.repository.RegisterRepository.class).saveAndFlush(register);
        com.kaknnea.pos.domain.Device other = new com.kaknnea.pos.domain.Device();
        other.setTerminalId("T-LR-" + java.util.UUID.randomUUID().toString().substring(0, 8));
        other.setName("Lr other device");
        other.setActive(true);
        other.setRegister(register);
        deviceOther = devices.saveAndFlush(other).getTerminalId();
    }

    @AfterEach
    void cleanUp() {
        SecurityContextHolder.clearContext();
        for (WebSocketSession s : opened) {
            registry.close(s, "test over");
        }
        String userIds = "(" + owner.getId() + "," + victim.getId() + ")";
        jdbc.update("delete from audit_logs where actor_id in " + userIds);
        jdbc.update("delete from login_audit_logs where user_id in " + userIds);
        jdbc.update("delete from devices where terminal_id in (?, ?)", deviceLost, deviceOther);
        jdbc.update("delete from registers where store_id = ?", store.getId());
        fx.cleanUp();
    }

    // ── helpers ─────────────────────────────────────────────────────────

    private WebSocketSession connect(User user, String terminal, int tokenVersion) {
        WebSocketSession session = mock(WebSocketSession.class);
        when(session.isOpen()).thenReturn(true);
        when(session.getId()).thenReturn("lr-" + user.getId() + "-" + terminal + "-v" + tokenVersion);
        registry.register(session, new ConnInfo(user.getId(), user.getEmail(), terminal, store.getId(), false, tokenVersion,
                Instant.now().plusSeconds(3600)), "test");
        opened.add(session);
        return session;
    }

    private void assertClosedWith1008(WebSocketSession session, String reason) throws Exception {
        ArgumentCaptor<CloseStatus> status = ArgumentCaptor.forClass(CloseStatus.class);
        verify(session).close(status.capture());
        assertEquals(1008, status.getValue().getCode());
        assertEquals(reason, status.getValue().getReason());
    }

    private void assertStillOpen(WebSocketSession session) throws Exception {
        verify(session, never()).close(any(CloseStatus.class));
        assertTrue(registry.connections().containsKey(session), "still registered");
    }

    private int tokenVersionOf(User user) {
        return jdbc.queryForObject("select token_version from users where id = ?", Integer.class, user.getId());
    }

    // ── a device is terminated ──────────────────────────────────────────

    @Test
    void terminatingADevice_closesItsLiveSocketAtOnce_andOnlyThatDevicesSocket() throws Exception {
        WebSocketSession lost = connect(victim, deviceLost, 0);
        WebSocketSession other = connect(victim, deviceOther, 0);

        long id = devices.findByTerminalId(deviceLost).orElseThrow().getId();
        MvcResult done = mockMvc.perform(post("/api/devices/{id}/terminate", id).with(Phase1Fixtures.as(owner, OWNER))).andReturn();
        assertEquals(200, done.getResponse().getStatus(), done.getResponse().getContentAsString());

        assertClosedWith1008(lost, "Device terminated");
        assertStillOpen(other);
        assertFalse(devices.findByTerminalId(deviceLost).orElseThrow().isActive());
    }

    @Test
    void aTerminationThatRollsBack_endsNothing() throws Exception {
        WebSocketSession lost = connect(victim, deviceLost, 0);
        long id = devices.findByTerminalId(deviceLost).orElseThrow().getId();

        Phase1Fixtures.signInAs(owner, OWNER);
        new TransactionTemplate(tm).execute(status -> {
            deviceService.terminate(id);
            status.setRollbackOnly();
            return null;
        });

        assertStillOpen(lost);
        assertTrue(devices.findByTerminalId(deviceLost).orElseThrow().isActive(), "the termination itself rolled back");
    }

    // ── a device is moved ───────────────────────────────────────────────

    @Test
    void unbindingADevice_andThenGivingItAnotherStore_eachCloseItsOldStoresFeed() throws Exception {
        long id = devices.findByTerminalId(deviceOther).orElseThrow().getId();
        WebSocketSession beforeUnbind = connect(victim, deviceOther, 0);
        WebSocketSession sameUserOtherDevice = connect(victim, deviceLost, 0);

        MvcResult unbound = mockMvc.perform(delete("/api/devices/{id}/register", id).with(Phase1Fixtures.as(owner, OWNER))).andReturn();
        assertEquals(200, unbound.getResponse().getStatus(), unbound.getResponse().getContentAsString());
        assertClosedWith1008(beforeUnbind, "Device unbound from its register");
        assertStillOpen(sameUserOtherDevice);

        // it reconnects (still the old store's scope here), then top management puts it in a different store
        Store elsewhere = fx.store("Lr elsewhere");
        WebSocketSession beforeMove = connect(victim, deviceOther, 0);
        MvcResult moved = mockMvc.perform(put("/api/devices/{id}/store", id).with(Phase1Fixtures.as(owner, OWNER))
                .contentType(MediaType.APPLICATION_JSON).content("{\"storeId\":" + elsewhere.getId() + "}")).andReturn();
        assertEquals(200, moved.getResponse().getStatus(), moved.getResponse().getContentAsString());
        assertClosedWith1008(beforeMove, "Device moved to another store");
        assertStillOpen(sameUserOtherDevice);
    }

    // ── a user is disabled ──────────────────────────────────────────────

    @Test
    void disablingAUser_closesAllTheirSessionsOnEveryDevice_butNotSomeoneElses() throws Exception {
        int before = tokenVersionOf(victim);
        WebSocketSession phone = connect(victim, deviceLost, before);
        WebSocketSession till = connect(victim, deviceOther, before);
        WebSocketSession ownerSocket = connect(owner, deviceOther, tokenVersionOf(owner));

        MvcResult done = mockMvc.perform(put("/api/users/{id}/status", victim.getId()).with(Phase1Fixtures.as(owner, OWNER))
                .contentType(MediaType.APPLICATION_JSON).content("{\"active\":false}")).andReturn();
        assertEquals(200, done.getResponse().getStatus(), done.getResponse().getContentAsString());

        assertEquals(before + 1, tokenVersionOf(victim), "disabling bumps token_version");
        assertClosedWith1008(phone, "Account disabled");
        assertClosedWith1008(till, "Account disabled");
        assertStillOpen(ownerSocket);
    }

    // ── a password is changed (token_version bumped) ────────────────────

    @Test
    void changingAPassword_closesTheOlderSessions_butNotOneOpenedWithTheNewVersion() throws Exception {
        int before = tokenVersionOf(victim);
        WebSocketSession old = connect(victim, deviceLost, before);

        SecurityDtos.PasswordChangeRequest request = new SecurityDtos.PasswordChangeRequest();
        request.setCurrentPassword(OLD_PASSWORD);
        request.setNewPassword("new-Passw0rd!x");
        authService.changePassword(victim.getEmail(), request);

        assertEquals(before + 1, tokenVersionOf(victim));
        assertClosedWith1008(old, "Password changed, sign in again");

        // a socket opened afterwards carries the new version: a later (duplicate) event for the same bump must not touch it
        WebSocketSession fresh = connect(victim, deviceLost, before + 1);
        publisher.publishEvent(LiveSessionRevocationEvent.forUserSessionsBefore(victim.getId(), before + 1, "again"));
        assertStillOpen(fresh);
    }

    // ── the event is bound to the commit ────────────────────────────────

    @Test
    void anEventPublishedInATransactionThatRollsBack_closesNothing_andOneThatCommits_closesIt() throws Exception {
        WebSocketSession s = connect(victim, deviceLost, 0);
        TransactionTemplate tx = new TransactionTemplate(tm);

        tx.execute(status -> {
            publisher.publishEvent(LiveSessionRevocationEvent.forTerminal(deviceLost, "Device terminated"));
            status.setRollbackOnly();
            return null;
        });
        assertStillOpen(s);

        tx.execute(status -> {
            publisher.publishEvent(LiveSessionRevocationEvent.forTerminal(deviceLost, "Device terminated"));
            assertTrue(registry.connections().containsKey(s), "not closed before the commit");
            return null;
        });
        assertClosedWith1008(s, "Device terminated");
    }

    // ── the sweep: what changed without an event ────────────────────────

    @Test
    void theSweepClosesADeviceTerminatedBehindOurBack_andAVersionBumpedBehindOurBack() throws Exception {
        WebSocketSession onDeadDevice = connect(victim, deviceLost, tokenVersionOf(victim));
        WebSocketSession staleVersion = connect(owner, deviceOther, tokenVersionOf(owner));
        WebSocketSession healthy = connect(victim, deviceOther, tokenVersionOf(victim));

        // straight SQL, no service, no event
        jdbc.update("update devices set active = 0 where terminal_id = ?", deviceLost);
        jdbc.update("update users set token_version = token_version + 1 where id = ?", owner.getId());

        int closed = revoker.sweepOnce(Instant.now());

        assertEquals(2, closed);
        assertClosedWith1008(onDeadDevice, "Device terminated");
        assertClosedWith1008(staleVersion, "Session no longer valid");
        assertStillOpen(healthy);
    }

    @Test
    void theSweepClosesAnExpiredToken() throws Exception {
        WebSocketSession s = mock(WebSocketSession.class);
        when(s.isOpen()).thenReturn(true);
        when(s.getId()).thenReturn("lr-expired");
        registry.register(s, new ConnInfo(victim.getId(), victim.getEmail(), deviceLost, store.getId(), false, tokenVersionOf(victim),
                Instant.now().minusSeconds(5)), "test");
        opened.add(s);

        assertEquals(1, revoker.sweepOnce(Instant.now()));
        assertClosedWith1008(s, "Token expired");
    }
}
