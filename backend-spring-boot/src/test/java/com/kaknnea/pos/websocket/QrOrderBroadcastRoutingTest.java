package com.kaknnea.pos.websocket;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.dto.SettingsDtos;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.service.PolicyGate;
import com.kaknnea.pos.service.QrOrderBroadcastService;
import com.kaknnea.pos.service.SettingsService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;

/**
 * The per-store routing of the live feed must be exactly what it was before the registry held {@link ConnInfo} instead of a bare store id:
 * an order event goes to the connections of ITS store and to an all-stores screen; in ENFORCE mode never to a connection whose store is
 * unknown; in AUDIT mode (the old behaviour) it still does.
 */
class QrOrderBroadcastRoutingTest {

    private QrOrderBroadcastService registry;
    private PolicyGate gate;
    private WebSocketSession inA;
    private WebSocketSession inB;
    private WebSocketSession everyStore;
    private WebSocketSession noStore;

    @BeforeEach
    void setUp() {
        SettingsService settings = mock(SettingsService.class);
        when(settings.get()).thenReturn(new SettingsDtos.SettingsResponse());
        registry = new QrOrderBroadcastService(new ObjectMapper(), settings);
        gate = mock(PolicyGate.class);
        StoreRepository stores = mock(StoreRepository.class);
        when(stores.count()).thenReturn(2L); // more than one store: routing applies
        ReflectionTestUtils.setField(registry, "policyGate", gate);
        ReflectionTestUtils.setField(registry, "storeRepository", stores);

        inA = open("A", new ConnInfo(1L, "a@x", "T-A", 10L, false, 0, null));
        inB = open("B", new ConnInfo(2L, "b@x", "T-B", 20L, false, 0, null));
        everyStore = open("ALL", new ConnInfo(3L, "owner@x", null, null, true, 0, null));
        noStore = open("NONE", new ConnInfo(4L, "n@x", null, null, false, 0, null));
    }

    private WebSocketSession open(String id, ConnInfo info) {
        WebSocketSession s = mock(WebSocketSession.class);
        when(s.isOpen()).thenReturn(true);
        when(s.getId()).thenReturn(id);
        registry.register(s, info, "test");
        return s;
    }

    private Sale saleOf(long storeId) {
        Store store = new Store();
        store.setId(storeId);
        Sale sale = new Sale();
        sale.setStore(store);
        return sale;
    }

    @Test
    void enforce_anOrderEventGoesToItsOwnStoreAndToAnAllStoresScreenOnly() throws Exception {
        when(gate.enforcing()).thenReturn(true);

        registry.broadcast("NEW_ORDER", saleOf(10L), 1);

        verify(inA).sendMessage(any(TextMessage.class));
        verify(everyStore).sendMessage(any(TextMessage.class));
        verify(inB, never()).sendMessage(any(TextMessage.class));
        verify(noStore, never()).sendMessage(any(TextMessage.class));
    }

    @Test
    void audit_aConnectionWithNoKnownStoreStillGetsEverything_butAnotherStoreDoesNot() throws Exception {
        when(gate.enforcing()).thenReturn(false);

        registry.broadcast("NEW_ORDER", saleOf(20L), 1);

        verify(inB).sendMessage(any(TextMessage.class));
        verify(everyStore).sendMessage(any(TextMessage.class));
        verify(noStore).sendMessage(any(TextMessage.class));
        verify(inA, never()).sendMessage(any(TextMessage.class));
    }

    @Test
    void heldTicketsUpdated_routesToMatchingStoreAndAllStoresOnly() throws Exception {
        when(gate.enforcing()).thenReturn(true);

        registry.broadcastHeldTicketsUpdated(saleOf(10L), "UPSERT");

        verify(inA).sendMessage(any(TextMessage.class));
        verify(everyStore).sendMessage(any(TextMessage.class));
        verify(inB, never()).sendMessage(any(TextMessage.class));
        verify(noStore, never()).sendMessage(any(TextMessage.class));
    }

    @Test
    void aClosedConnectionIsNoLongerSentAnything() throws Exception {
        when(gate.enforcing()).thenReturn(true);
        registry.close(inA, "Device terminated");

        registry.broadcast("NEW_ORDER", saleOf(10L), 1);

        verify(inA, never()).sendMessage(any(TextMessage.class));
        verify(everyStore).sendMessage(any(TextMessage.class));
    }
}
