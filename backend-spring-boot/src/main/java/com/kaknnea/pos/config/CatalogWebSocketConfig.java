package com.kaknnea.pos.config;

import com.kaknnea.pos.websocket.CatalogBroadcastWebSocketHandler;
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
public class CatalogWebSocketConfig implements WebSocketConfigurer {
    private final CatalogBroadcastWebSocketHandler catalogBroadcastWebSocketHandler;

    @Value("${app.cors.allowed-origins:http://localhost:4200,http://localhost,http://localhost:3000,http://127.0.0.1:3000}")
    private String allowedOrigins;

    @Autowired(required = false)
    private Environment environment;

    @Override
    public void registerWebSocketHandlers(WebSocketHandlerRegistry registry) {
        registry
                .addHandler(catalogBroadcastWebSocketHandler, "/ws/catalog")
                .setAllowedOriginPatterns(WebSocketOriginPatterns.resolve(allowedOrigins, environment));
    }
}
