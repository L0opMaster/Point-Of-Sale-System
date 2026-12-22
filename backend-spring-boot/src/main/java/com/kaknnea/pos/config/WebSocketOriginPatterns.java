package com.kaknnea.pos.config;

import org.springframework.core.env.Environment;
import org.springframework.core.env.Profiles;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * Resolves allowed WebSocket origin patterns from {@code app.cors.allowed-origins}.
 * Wildcard localhost/LAN origin patterns are only appended outside the {@code prod} profile.
 */
public final class WebSocketOriginPatterns {
    private WebSocketOriginPatterns() {}

    public static String[] resolve(String allowedOriginsRaw, Environment environment) {
        List<String> patterns = new ArrayList<>();
        if (allowedOriginsRaw != null) {
            Arrays.stream(allowedOriginsRaw.split(","))
                    .map(String::trim)
                    .filter(s -> !s.isEmpty())
                    .forEach(patterns::add);
        }
        boolean isProd = environment != null && environment.acceptsProfiles(Profiles.of("prod"));
        if (!isProd) {
            patterns.addAll(List.of(
                    "http://localhost:*",
                    "http://127.0.0.1:*",
                    "http://192.168.*.*:*",
                    "http://10.*.*.*:*"));
            for (int secondOctet = 16; secondOctet <= 31; secondOctet++) {
                patterns.add("http://172." + secondOctet + ".*.*:*");
            }
        }
        return patterns.toArray(String[]::new);
    }
}
