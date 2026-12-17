package com.kaknnea.pos.controller;

import com.kaknnea.pos.security.RateLimitFilter;
import java.util.Map;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * Vendor-only rate-limit reset ({@code POST /api/platform/rate-limits/reset}).
 * Resets only in-memory rate-limit buckets (all, or filtered by {@code ip} and/or {@code tier})
 * without flushing application data caches.
 */
@RestController
@RequestMapping("/api/platform/rate-limits")
@PreAuthorize("hasRole('SUPER_ADMIN')")
public class PlatformRateLimitController {

    private final RateLimitFilter rateLimitFilter;

    public PlatformRateLimitController(RateLimitFilter rateLimitFilter) {
        this.rateLimitFilter = rateLimitFilter;
    }

    @PostMapping("/reset")
    public Map<String, Object> reset(@RequestBody(required = false) Map<String, String> body) {
        String ip = body == null ? null : body.get("ip");
        String tier = body == null ? null : body.get("tier");
        int count = rateLimitFilter.resetBuckets(ip, tier);
        String scope = ((tier == null || tier.isBlank()) && (ip == null || ip.isBlank()))
                ? "ALL"
                : (tier == null || tier.isBlank() ? "*" : tier.trim().toUpperCase())
                        + ":" + (ip == null || ip.isBlank() ? "*" : ip.trim());
        return Map.of("resetBuckets", count, "scope", scope);
    }
}
