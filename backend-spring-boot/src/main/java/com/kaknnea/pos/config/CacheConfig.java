package com.kaknnea.pos.config;

import com.github.benmanes.caffeine.cache.Caffeine;
import java.time.Duration;
import org.springframework.cache.CacheManager;
import org.springframework.cache.annotation.EnableCaching;
import org.springframework.cache.caffeine.CaffeineCache;
import org.springframework.cache.support.SimpleCacheManager;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/**
 * Bounded, TTL-based in-memory caching powered by Caffeine (zero external infrastructure).
 *
 * <p>Only read-heavy, low-mutation master data and short-TTL public QR menu reads are cached;
 * live financial, shift, and stock balances are deliberately never cached.
 */
@Configuration
@EnableCaching
public class CacheConfig {

    public static final String BUSINESS_SETTINGS = "businessSettings";
    public static final String STORE_SETTINGS = "storeSettings";
    public static final String CATEGORIES = "categories";
    public static final String UNITS = "units";
    public static final String STORES = "stores";
    public static final String MODIFIERS = "modifiers";
    public static final String DISCOUNTS = "discounts";
    public static final String QR_PUBLIC_CATEGORIES = "qrPublicCategories";
    public static final String QR_PUBLIC_MENU = "qrPublicMenu";
    public static final String AUDIT_SUMMARY = "auditSummary";

    @Bean
    public CacheManager cacheManager() {
        SimpleCacheManager manager = new SimpleCacheManager();
        manager.setCaches(java.util.List.of(
                build(BUSINESS_SETTINGS, Duration.ofMinutes(5), 50),
                build(STORE_SETTINGS, Duration.ofMinutes(5), 200),
                build(CATEGORIES, Duration.ofMinutes(5), 100),
                build(UNITS, Duration.ofMinutes(10), 100),
                build(STORES, Duration.ofMinutes(5), 100),
                build(MODIFIERS, Duration.ofMinutes(5), 200),
                build(DISCOUNTS, Duration.ofMinutes(5), 200),
                build(QR_PUBLIC_CATEGORIES, Duration.ofSeconds(30), 200),
                build(QR_PUBLIC_MENU, Duration.ofSeconds(30), 500),
                build(AUDIT_SUMMARY, Duration.ofSeconds(30), 50)
        ));
        return manager;
    }

    private static CaffeineCache build(String name, Duration ttl, long maxSize) {
        return new CaffeineCache(name, Caffeine.newBuilder()
                .expireAfterWrite(ttl)
                .maximumSize(maxSize)
                .recordStats()
                .build());
    }
}
