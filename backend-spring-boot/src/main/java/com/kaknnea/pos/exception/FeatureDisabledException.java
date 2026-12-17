package com.kaknnea.pos.exception;

/**
 * Thrown when a client attempts an operation belonging to a feature that is disabled
 * for the store's {@link com.kaknnea.pos.domain.StoreType} (e.g., dining tables on a MINIMART).
 * Mapped to HTTP 403 with {@code code=FEATURE_DISABLED}.
 */
public class FeatureDisabledException extends RuntimeException {
    public static final String CODE = "FEATURE_DISABLED";

    public FeatureDisabledException(String message) {
        super(message);
    }
}
