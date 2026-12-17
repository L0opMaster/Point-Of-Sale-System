package com.kaknnea.pos.exception;

/** A request that clashes with what exists (a name already taken): {@code 409} with a machine-readable code. */
public class ConflictException extends CodedApiException {

    public ConflictException(String code, String message) {
        super(code, message);
    }
}
