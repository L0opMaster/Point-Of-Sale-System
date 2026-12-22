package com.kaknnea.pos.security;

import com.github.benmanes.caffeine.cache.Cache;
import com.github.benmanes.caffeine.cache.Caffeine;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.time.Duration;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

/**
 * Multi-tier Caffeine-backed Token Bucket rate limiter.
 *
 * <p>Protects Auth endpoints against brute-force, public QR endpoints against spam,
 * heavy Reports against double-click storms, and general API endpoints against runaway loops —
 * with strictly bounded memory ({@code maximumSize = 20_000}, 5-minute idle eviction).
 */
@Component
public class RateLimitFilter extends OncePerRequestFilter {

    private final RateLimitProperties props;
    private final Cache<String, TokenBucket> buckets = Caffeine.newBuilder()
            .maximumSize(20_000)
            .expireAfterAccess(Duration.ofMinutes(5))
            .build();

    public RateLimitFilter(RateLimitProperties props) {
        this.props = props;
    }

    @Override
    protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response, FilterChain chain)
            throws ServletException, IOException {
        if (!props.isEnabled() || "OPTIONS".equalsIgnoreCase(request.getMethod())) {
            chain.doFilter(request, response);
            return;
        }
        String uri = request.getRequestURI();
        if (uri == null || !shouldLimit(uri)) {
            chain.doFilter(request, response);
            return;
        }

        Tier tier = classify(request.getMethod(), uri);
        String clientKey = tier.name() + ":" + resolveBucketKey(tier, uri, request);
        int limit = limitFor(tier);
        TokenBucket bucket = buckets.get(clientKey, k -> new TokenBucket(limit));
        ConsumeResult result = bucket.tryConsume();

        response.setHeader("X-RateLimit-Limit", String.valueOf(limit));
        response.setHeader("X-RateLimit-Remaining", String.valueOf(result.remaining()));

        if (!result.allowed()) {
            long retryAfter = Math.max(1L, result.retryAfterSeconds());
            response.setStatus(429);
            response.setHeader("Retry-After", String.valueOf(retryAfter));
            response.setContentType("application/json");
            response.getWriter().write(
                    "{\"code\":\"RATE_LIMIT_EXCEEDED\",\"message\":\"Too many requests. Please try again in "
                            + retryAfter + " seconds.\",\"retryAfterSeconds\":" + retryAfter + "}");
            return;
        }

        chain.doFilter(request, response);
    }

    /** Clears all in-memory buckets (useful for tests or SUPER_ADMIN cache flush). */
    public void clearBuckets() {
        buckets.invalidateAll();
    }

    /**
     * Resets rate-limit buckets selectively (or all when both {@code ip} and {@code tier} are blank)
     * without touching any application data cache.
     *
     * @return number of bucket entries removed
     */
    public int resetBuckets(String ip, String tier) {
        String normIp = ip == null ? "" : ip.trim();
        String normTier = tier == null ? "" : tier.trim().toUpperCase(java.util.Locale.ROOT);
        var map = buckets.asMap();
        if (normIp.isEmpty() && normTier.isEmpty()) {
            int count = map.size();
            buckets.invalidateAll();
            return count;
        }
        int removed = 0;
        for (String key : java.util.List.copyOf(map.keySet())) {
            int sep = key.indexOf(':');
            String kTier = sep > 0 ? key.substring(0, sep) : "";
            String kIp = sep > 0 ? key.substring(sep + 1) : key;
            boolean tierMatches = normTier.isEmpty() || kTier.equals(normTier);
            boolean ipMatches = normIp.isEmpty() || kIp.equals(normIp) || kIp.startsWith(normIp + "|");
            if (tierMatches && ipMatches && map.remove(key) != null) {
                removed++;
            }
        }
        return removed;
    }

    private boolean shouldLimit(String uri) {
        if (uri.startsWith("/actuator/health") || uri.startsWith("/media/") || uri.startsWith("/ws/")) {
            return false;
        }
        return uri.startsWith("/api/") || uri.startsWith("/auth/");
    }

    enum Tier { AUTH, QR_WRITE, QR_READ, REPORTS, API }

    static Tier classify(String method, String uri) {
        if (uri.startsWith("/api/auth/login")
                || uri.startsWith("/api/auth/forgot-password")
                || uri.startsWith("/api/auth/reset-password")
                || uri.startsWith("/api/auth/request-reset")
                || uri.startsWith("/api/auth/reset")
                || uri.equals("/api/approvals")
                || uri.startsWith("/api/approvals/")
                || uri.startsWith("/auth/")) {
            return Tier.AUTH;
        }
        if (uri.startsWith("/api/public/qr/")) {
            return "POST".equalsIgnoreCase(method) ? Tier.QR_WRITE : Tier.QR_READ;
        }
        if (uri.startsWith("/api/reports") || uri.startsWith("/api/owner/eod")) {
            return Tier.REPORTS;
        }
        return Tier.API;
    }

    private int limitFor(Tier tier) {
        return switch (tier) {
            case AUTH -> Math.max(1, props.getAuthPerMinute());
            case QR_WRITE -> Math.max(1, props.getQrWritePerMinute());
            case QR_READ -> Math.max(1, props.getQrReadPerMinute());
            case REPORTS -> Math.max(1, props.getReportsPerMinute());
            case API -> Math.max(1, props.getApiPerMinute());
        };
    }

    /**
     * For public QR tiers, include the table token (when present in query or {@code /tables/{token}})
     * so multiple diners at different tables sharing one restaurant Wi-Fi NAT IP do not starve each
     * other's rate-limit bucket.
     */
    String resolveBucketKey(Tier tier, String uri, HttpServletRequest request) {
        String ip = resolveClientKey(request);
        if (tier == Tier.QR_READ || tier == Tier.QR_WRITE) {
            String qrToken = extractQrTableToken(uri, request);
            if (qrToken != null) {
                return ip + "|qr:" + qrToken;
            }
        }
        return ip;
    }

    private static String extractQrTableToken(String uri, HttpServletRequest request) {
        String token = request.getParameter("tableToken");
        if (token == null || token.isBlank()) {
            token = request.getParameter("token");
        }
        if ((token == null || token.isBlank()) && uri != null && uri.startsWith("/api/public/qr/tables/")) {
            token = uri.substring("/api/public/qr/tables/".length());
            int slash = token.indexOf('/');
            if (slash >= 0) {
                token = token.substring(0, slash);
            }
        }
        if (token == null || token.isBlank()) {
            return null;
        }
        String trimmed = token.trim();
        return trimmed.length() > 80 ? trimmed.substring(0, 80) : trimmed;
    }

    String resolveClientKey(HttpServletRequest request) {
        if (props.isTrustProxyHeaders()) {
            String xff = request.getHeader("X-Forwarded-For");
            if (xff != null && !xff.isBlank()) {
                return xff.split(",")[0].trim();
            }
            String realIp = request.getHeader("X-Real-IP");
            if (realIp != null && !realIp.isBlank()) {
                return realIp.trim();
            }
        }
        String remote = request.getRemoteAddr();
        return (remote == null || remote.isBlank()) ? "unknown" : remote;
    }

    record ConsumeResult(boolean allowed, int remaining, long retryAfterSeconds) {}

    static final class TokenBucket {
        private final double capacity;
        private final double refillPerNano;
        private double tokens;
        private long lastRefillNanos;

        TokenBucket(int perMinute) {
            this.capacity = perMinute;
            this.refillPerNano = perMinute / 60_000_000_000.0;
            this.tokens = perMinute;
            this.lastRefillNanos = System.nanoTime();
        }

        synchronized ConsumeResult tryConsume() {
            long now = System.nanoTime();
            double elapsed = Math.max(0L, now - lastRefillNanos);
            if (elapsed > 0) {
                tokens = Math.min(capacity, tokens + elapsed * refillPerNano);
                lastRefillNanos = now;
            }
            if (tokens >= 1.0) {
                tokens -= 1.0;
                return new ConsumeResult(true, (int) Math.floor(tokens), 0L);
            }
            double missing = 1.0 - tokens;
            long retrySeconds = (long) Math.ceil((missing / refillPerNano) / 1_000_000_000.0);
            return new ConsumeResult(false, 0, Math.max(1L, retrySeconds));
        }
    }
}
