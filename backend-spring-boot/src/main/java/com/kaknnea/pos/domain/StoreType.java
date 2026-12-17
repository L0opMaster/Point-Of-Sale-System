package com.kaknnea.pos.domain;

import java.util.Locale;

/**
 * Business model of a store/branch. One codebase serves all three shop types by
 * deriving default POS & module features from this type (see {@link com.kaknnea.pos.service.StoreFeaturePolicy}).
 */
public enum StoreType {
    RESTAURANT,
    CAFE,
    MINIMART;

    public static StoreType fromStringOrDefault(String raw, StoreType fallback) {
        if (raw == null || raw.isBlank()) {
            return fallback;
        }
        try {
            return StoreType.valueOf(raw.trim().toUpperCase(Locale.ROOT));
        } catch (IllegalArgumentException ex) {
            throw new IllegalArgumentException("Unsupported storeType: " + raw + ". Expected RESTAURANT, CAFE, or MINIMART.");
        }
    }
}
