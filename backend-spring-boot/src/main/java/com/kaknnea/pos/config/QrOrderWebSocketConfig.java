package com.kaknnea.pos.config;

import com.kaknnea.pos.websocket.QrOrderBroadcastWebSocketHandler;
import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.socket.config.annotation.EnableWebSocket;
import org.springframework.web.socket.config.annotation.WebSocketConfigurer;
import org.springframework.web.socket.config.annotation.WebSocketHandlerRegistry;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

@Configuration
@EnableWebSocket
@RequiredArgsConstructor
public class QrOrderWebSocketConfig implements WebSocketConfigurer {
    private final QrOrderBroadcastWebSocketHandler qrOrderBroadcastWebSocketHandler;
    private final com.kaknnea.pos.websocket.WsTicketHandshakeInterceptor ticketInterceptor;

    @Value("${app.cors.allowed-origins:http://localhost:4200,http://localhost,http://localhost:3000,http://127.0.0.1:3000}")
    private String allowedOrigins;

    @Override
    public void registerWebSocketHandlers(WebSocketHandlerRegistry registry) {
        List<String> patterns = new ArrayList<>();
        Arrays.stream(allowedOrigins.split(","))
                .map(String::trim)
                .filter(s -> !s.isEmpty())
                .forEach(patterns::add);
        patterns.addAll(List.of(
                "http://localhost:*",
                "http://127.0.0.1:*",
                "http://192.168.*:*",
                "http://10.*:*"));
        registry
                .addHandler(qrOrderBroadcastWebSocketHandler, "/ws/qr-orders")
                // ?ticket= from POST /api/ws/ticket (the legacy ?token= only while ws.legacy-token.enabled)
                .addInterceptors(ticketInterceptor)
                .setAllowedOriginPatterns(patterns.toArray(String[]::new));
    }
}
