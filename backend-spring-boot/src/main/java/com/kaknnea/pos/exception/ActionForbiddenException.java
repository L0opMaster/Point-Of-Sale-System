package com.kaknnea.pos.exception;

/** The caller may not do this (a refusal that used to surface as a 500). Answered 403 with {@code code=FORBIDDEN}. */
public class ActionForbiddenException extends RuntimeException {
    public ActionForbiddenException(String message) {
        super(message);
    }
}
