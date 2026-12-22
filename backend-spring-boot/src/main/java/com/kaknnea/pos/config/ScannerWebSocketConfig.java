package com.kaknnea.pos.config;


import com.kaknnea.pos.websocket.ScannerRelayWebSocketHandler;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.socket.config.annotation.EnableWebSocket;
import org.springframework.web.socket.config.annotation.WebSocketConfigurer;
import org.springframework.web.socket.config.annotation.WebSocketHandlerRegistry;

@Configuration
@EnableWebSocket
public class ScannerWebSocketConfig implements WebSocketConfigurer {
    private final ScannerRelayWebSocketHandler scannerRelayWebSocketHandler;
    private final com.kaknnea.pos.websocket.PairingHandshakeInterceptor pairing;

    @org.springframework.beans.factory.annotation.Value("${app.cors.allowed-origins:http://localhost:4200,http://localhost,http://localhost:3000,http://127.0.0.1:3000}")
    private String allowedOrigins;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private org.springframework.core.env.Environment environment;

    public ScannerWebSocketConfig(ScannerRelayWebSocketHandler scannerRelayWebSocketHandler, com.kaknnea.pos.websocket.PairingCodeService codes,
            com.kaknnea.pos.websocket.WsTicketService tickets, com.kaknnea.pos.websocket.PairingRateLimiter limiter,
            @org.springframework.beans.factory.annotation.Value("${ws.legacy-pairing.enabled:false}") boolean legacyPairing) {
        this.scannerRelayWebSocketHandler = scannerRelayWebSocketHandler;
        // only a server-issued code opens the room (POST /api/pairing-codes); the POS side also needs a ticket of the code's device
        this.pairing = new com.kaknnea.pos.websocket.PairingHandshakeInterceptor(com.kaknnea.pos.websocket.PairingCodeService.Kind.SCANNER,
                codes, tickets, limiter, legacyPairing);
    }

    @Override
    public void registerWebSocketHandlers(
            WebSocketHandlerRegistry registry
    ) {
        registry
                .addHandler(
                        scannerRelayWebSocketHandler,
                        "/ws/scanner"
                )
                .addInterceptors(pairing)
                .setAllowedOriginPatterns(WebSocketOriginPatterns.resolve(allowedOrigins, environment));
    }
}
