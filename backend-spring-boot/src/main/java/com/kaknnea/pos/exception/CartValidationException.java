package com.kaknnea.pos.exception;

/**
 * A cart request that breaks a cart rule (quantity limits, discount limits). It is an {@link IllegalArgumentException}, so
 * code and tests that expect one keep working, but {@link GlobalExceptionHandler} answers it with HTTP 400 and the standard
 * {"message": ...} body instead of letting it fall into the catch-all 500.
 */
public class CartValidationException extends IllegalArgumentException {
    public CartValidationException(String message) {
        super(message);
    }
}
