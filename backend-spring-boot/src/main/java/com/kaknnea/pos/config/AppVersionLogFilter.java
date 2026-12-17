package com.kaknnea.pos.config;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.slf4j.MDC;
import org.springframework.core.Ordered;
import org.springframework.core.annotation.Order;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

/**
 * Logs which app build is calling, and NOTHING more: there is no enforcement, no rejection and no change to the response,
 * whatever the headers say (missing, old, or garbage). The Flutter apps send {@code X-App-Version}, {@code X-App-Name} and
 * {@code X-App-Platform} on every call; this filter
 * <ul>
 *   <li>puts them in the logging context (MDC keys {@code appVersion}, {@code appName}, {@code appPlatform}) for the duration of
 *       the request, so any log line written while handling it can print them, and</li>
 *   <li>writes one line per request to the logger {@code com.kaknnea.pos.access} after it completes: method, path (no query
 *       string, which could carry business data), status, duration and the three values.</li>
 * </ul>
 * The values come from the client and are not trusted: control characters (so a header cannot forge log lines) are replaced and
 * the length is cut. Runs first, so refused (401/403) requests are logged too. To silence the access line set
 * {@code logging.level.com.kaknnea.pos.access=WARN}.
 */
@Component
@Order(Ordered.HIGHEST_PRECEDENCE + 10)
public class AppVersionLogFilter extends OncePerRequestFilter {

    public static final String VERSION_HEADER = "X-App-Version";
    public static final String NAME_HEADER = "X-App-Name";
    public static final String PLATFORM_HEADER = "X-App-Platform";

    static final int MAX_LENGTH = 40;
    static final String MISSING = "-";

    private static final Logger ACCESS = LoggerFactory.getLogger("com.kaknnea.pos.access");

    @Override
    protected boolean shouldNotFilter(HttpServletRequest request) {
        String path = request.getRequestURI();
        return path != null && path.startsWith("/actuator");
    }

    @Override
    protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response, FilterChain chain)
            throws ServletException, IOException {
        String version = clean(request.getHeader(VERSION_HEADER));
        String name = clean(request.getHeader(NAME_HEADER));
        String platform = clean(request.getHeader(PLATFORM_HEADER));
        MDC.put("appVersion", version);
        MDC.put("appName", name);
        MDC.put("appPlatform", platform);
        long started = System.nanoTime();
        try {
            chain.doFilter(request, response);
        } finally {
            if (ACCESS.isInfoEnabled()) {
                ACCESS.info("{} {} -> {} in {} ms (app={} version={} platform={})", request.getMethod(), request.getRequestURI(),
                        response.getStatus(), (System.nanoTime() - started) / 1_000_000, name, version, platform);
            }
            MDC.remove("appVersion");
            MDC.remove("appName");
            MDC.remove("appPlatform");
        }
    }

    /** A client-supplied value made safe to log; a missing or blank value is {@value #MISSING}. */
    static String clean(String raw) {
        if (raw == null || raw.isBlank()) {
            return MISSING;
        }
        StringBuilder sb = new StringBuilder(Math.min(raw.length(), MAX_LENGTH));
        for (int i = 0; i < raw.length() && sb.length() < MAX_LENGTH; i++) {
            char c = raw.charAt(i);
            sb.append(Character.isISOControl(c) ? '_' : c);
        }
        return sb.toString().trim().isEmpty() ? MISSING : sb.toString().trim();
    }
}
