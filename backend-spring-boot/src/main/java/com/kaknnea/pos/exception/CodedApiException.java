package com.kaknnea.pos.exception;

/**
 * An {@link ApiException} (400) that also carries a machine-readable {@code code} in the response body, so an app can react to it
 * without matching on the message text (for example {@code TERMINAL_ID_REQUIRED}, {@code DEVICE_TERMINATED} at sign-in).
 */
public class CodedApiException extends ApiException {
    private final String code;

    public CodedApiException(String code, String message) {
        super(message);
        this.code = code;
    }

    public String getCode() {
        return code;
    }
}
