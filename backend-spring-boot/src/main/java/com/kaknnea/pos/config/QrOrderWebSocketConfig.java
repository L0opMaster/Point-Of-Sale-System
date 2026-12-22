package com.kaknnea.pos.config;

import com.kaknnea.pos.websocket.QrOrderBroadcastWebSocketHandler;
import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.env.Environment;
import org.springframework.web.socket.config.annotation.EnableWebSocket;
import org.springframework.web.socket.config.annotation.WebSocketConfigurer;
import org.springframework.web.socket.config.annotation.WebSocketHandlerRegistry;

@Configuration
@EnableWebSocket
@RequiredArgsConstructor
public class QrOrderWebSocketConfig implements WebSocketConfigurer {
    private final QrOrderBroadcastWebSocketHandler qrOrderBroadcastWebSocketHandler;
    private final com.kaknnea.pos.websocket.WsTicketHandshakeInterceptor ticketInterceptor;

    @Value("${app.cors.allowed-origins:http://localhost:4200,http://localhost,http://localhost:3000,http://127.0.0.1:3000}")
    private String allowedOrigins;

    @Autowired(required = false)
    private Environment environment;

    @Override
    public void registerWebSocketHandlers(WebSocketHandlerRegistry registry) {
        registry
                .addHandler(qrOrderBroadcastWebSocketHandler, "/ws/qr-orders")
                // ?ticket= from POST /api/ws/ticket (the legacy ?token= only while ws.legacy-token.enabled)
                .addInterceptors(ticketInterceptor)
                .setAllowedOriginPatterns(WebSocketOriginPatterns.resolve(allowedOrigins, environment));
    }
}
