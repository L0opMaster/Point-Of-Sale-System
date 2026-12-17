package com.kaknnea.pos.service;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.io.IOException;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;

/**
 * Broadcast room for the public /ws/catalog feed — the QR-menu app's
 * counterpart to {@link QrOrderBroadcastService}'s staff-only
 * /ws/qr-orders. Deliberately a SEPARATE session set/service, not a second
 * broadcast method reusing that one: {@code QrOrderBroadcastWebSocketHandler}
 * requires a staff JWT at handshake (customers never have one), and keeping
 * the two session sets physically apart means a future staff-only event
 * added to that channel can never accidentally reach an anonymous customer
 * connection here.
 *
 * <p>Menu/catalog data is already fully public via {@code /api/public/qr/**}
 * with no auth (see {@code QrMenuController}), so this channel needing no
 * auth either exposes nothing new — it only ever carries a bare "please
 * refetch" signal, never the catalog data itself.
 */
@Slf4j
@Service
public class CatalogBroadcastService {
    private final ObjectMapper objectMapper;
    private final Set<WebSocketSession> sessions = ConcurrentHashMap.newKeySet();
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private FeatureModuleService featureModuleService;

    public CatalogBroadcastService(ObjectMapper objectMapper) {
        this.objectMapper = objectMapper;
    }

    public void register(WebSocketSession session) {
        sessions.add(session);
    }

    public void unregister(WebSocketSession session) {
        sessions.remove(session);
    }

    /**
     * Published by ModifierService/ProductService right after any
     * modifier or product edit (create/update/delete/archive) — same
     * trigger points as {@link QrOrderBroadcastService#broadcastCatalogUpdated()},
     * just fanned out to the public channel instead of the staff one.
     */
    public void broadcastCatalogUpdated() {
        if (featureModuleService != null && !featureModuleService.isEnabled(FeatureModuleService.QR_MENU)) {
            return;
        }
        Map<String, Object> payload = new LinkedHashMap<>();
        payload.put("type", "CATALOG_UPDATED");
        payload.put("timestamp", Instant.now().toString());
        send(payload);
    }

    /**
     * Same after-commit deferral as {@code QrOrderBroadcastService#send} —
     * every publish call happens inside a still-open {@code @Transactional}
     * method, so sending before commit could let a fast customer client
     * refetch before the edit is actually durably visible.
     */
    private void send(Map<String, Object> payload) {
        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                @Override
                public void afterCommit() {
                    doSend(payload);
                }
            });
        } else {
            doSend(payload);
        }
    }

    private void doSend(Map<String, Object> payload) {
        String json;
        try {
            json = objectMapper.writeValueAsString(payload);
        } catch (JsonProcessingException e) {
            log.warn("Failed to serialize catalog broadcast: {}", e.getMessage());
            return;
        }

        TextMessage message = new TextMessage(json);
        for (WebSocketSession session : sessions) {
            try {
                if (session.isOpen()) {
                    session.sendMessage(message);
                }
            } catch (IOException e) {
                log.debug("Failed to deliver catalog broadcast to session {}: {}", session.getId(), e.getMessage());
            }
        }
    }
}
