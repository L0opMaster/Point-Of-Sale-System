package com.kaknnea.pos.security;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.AuditLogDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.AuditLogRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.repository.UserStoreRepository;
import com.kaknnea.pos.service.AuditService;
import com.kaknnea.pos.service.QrOrderBroadcastService;
import com.kaknnea.pos.service.SettingsService;
import com.kaknnea.pos.websocket.ConnInfo;
import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.web.context.request.RequestContextHolder;
import org.springframework.web.context.request.ServletRequestAttributes;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

/**
 * Release A regression tests covering:
 * - C-01: User-store intersection with device store prevents cross-store terminal takeover.
 * - C-07: QrOrderBroadcastService isolates per-session send failures so other terminals still receive events.
 * - M-02: AuditService.recordClientEvent rejects forged non-whitelisted actions.
 */
class ReleaseASecurityAndIdempotencyTest {

    @AfterEach
    void tearDown() {
        SecurityContextHolder.clearContext();
        RequestContextHolder.resetRequestAttributes();
    }

    @Test
    void storeAUserCannotUseStoreBDevice_c01IntersectionEnforced() {
        StoreRepository stores = mock(StoreRepository.class);
        RegisterRepository registers = mock(RegisterRepository.class);
        UserRepository users = mock(UserRepository.class);
        UserStoreRepository userStores = mock(UserStoreRepository.class);

        Store store2 = new Store();
        store2.setId(2L);
        store2.setName("Branch B");
        when(stores.findById(2L)).thenReturn(Optional.of(store2));

        User cashierA = new User();
        cashierA.setId(10L);
        cashierA.setEmail("cashierA@store.test");
        cashierA.setActive(true);
        when(users.findByEmail("cashierA@store.test")).thenReturn(Optional.of(cashierA));
        when(userStores.findActiveStoreIdsByUserId(10L)).thenReturn(List.of(1L)); // Only Store 1!

        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken("cashierA@store.test", "n/a",
                        List.of(new SimpleGrantedAuthority("ROLE_CASHIER"))));

        MockHttpServletRequest req = new MockHttpServletRequest();
        req.setAttribute(DeviceContextFilter.DEVICE_STORE_ATTRIBUTE, 2L); // Device placed in Store 2!
        RequestContextHolder.setRequestAttributes(new ServletRequestAttributes(req));

        StoreAccessService access = new StoreAccessService(stores, registers, users, userStores, null);

        assertFalse(access.canUseStore(2L), "Store A cashier must NOT gain Store B access via a Store B device");
        assertEquals(Set.of(), access.permittedStoreIds());
        assertThrows(AccessDeniedException.class, () -> access.requireStoreAccess(2L));
    }

    @Test
    void qrOrderBroadcastIsolatesFailingSession_c07OtherTerminalsStillReceiveEvent() throws Exception {
        ObjectMapper mapper = new ObjectMapper();
        SettingsService settings = mock(SettingsService.class);
        QrOrderBroadcastService service = new QrOrderBroadcastService(mapper, settings);

        WebSocketSession failing = mock(WebSocketSession.class);
        when(failing.getId()).thenReturn("s-fail");
        when(failing.isOpen()).thenReturn(true);
        doThrow(new IllegalStateException("TEXT_FULL_WRITING")).when(failing).sendMessage(any(TextMessage.class));

        WebSocketSession healthy = mock(WebSocketSession.class);
        when(healthy.getId()).thenReturn("s-ok");
        when(healthy.isOpen()).thenReturn(true);

        ConnInfo info = new ConnInfo(1L, "u@test", "POS-1", 1L, true, 0, Instant.now().plusSeconds(3600));
        service.register(failing, info, "test");
        service.register(healthy, info, "test");

        assertDoesNotThrow(service::broadcastCatalogUpdated);
        verify(healthy, atLeastOnce()).sendMessage(any(TextMessage.class));
    }

    @Test
    void clientAuditEventRejectsNonWhitelistedAction_m02() {
        AuditLogRepository repo = mock(AuditLogRepository.class);
        AuditService auditService = new AuditService(repo, new ObjectMapper());

        AuditLogDtos.ClientAuditEventRequest forged = new AuditLogDtos.ClientAuditEventRequest();
        forged.setAction("SALE_VOID");
        forged.setSummary("Forged void event");

        assertThrows(ApiException.class, () -> auditService.recordClientEvent(forged, "127.0.0.1"));
        verify(repo, never()).save(any());
    }
}
