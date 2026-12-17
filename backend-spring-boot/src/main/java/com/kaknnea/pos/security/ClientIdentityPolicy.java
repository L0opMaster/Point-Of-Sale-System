package com.kaknnea.pos.security;

import com.kaknnea.pos.dto.AuthDtos;
import com.kaknnea.pos.exception.CodedApiException;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

/**
 * Every staff app signs in AS A DEVICE: the POS, the mobile app, the waiter app and the kitchen screen must send their {@code terminalId}
 * at login, so the token carries a {@code tid} and the device can be bound to a store, watched and terminated. A sign-in without one
 * is refused with {@code 400 TERMINAL_ID_REQUIRED}.
 *
 * <p>The one exemption is the admin web panel, which has no device: it declares itself with the {@code X-Client: web} header (or
 * {@code "clientType": "web"} in the login body). That is a declaration, not proof - anyone can send it, and the terminal id is just as
 * client-declared - so this closes the "forgot to identify" hole; device spoofing is answered by {@link DeviceSecretPolicy}. The rule is
 * on everywhere ({@code app.security.require-terminal-id: true} in application.yml, and in every test suite); the Flutter web admin panel
 * ({@code admin_panel_flutter_web}) sends the header on its login.
 */
@Component
public class ClientIdentityPolicy {

    public static final String CLIENT_HEADER = "X-Client";
    public static final String WEB_CLIENT = "web";
    public static final String TERMINAL_ID_REQUIRED = "TERMINAL_ID_REQUIRED";

    private final boolean required;

    public ClientIdentityPolicy(@Value("${app.security.require-terminal-id:true}") boolean required) {
        this.required = required;
    }

    /** @throws CodedApiException TERMINAL_ID_REQUIRED when a non-web client signs in without a terminal id */
    public void checkLogin(String clientHeader, AuthDtos.LoginRequest request) {
        if (!required) {
            return;
        }
        String terminalId = request.getTerminalId();
        if (terminalId != null && !terminalId.isBlank()) {
            return;
        }
        if (isWeb(clientHeader) || isWeb(request.getClientType())) {
            return;
        }
        throw new CodedApiException(TERMINAL_ID_REQUIRED, "This app must identify its device (terminalId) to sign in");
    }

    private static boolean isWeb(String client) {
        return client != null && WEB_CLIENT.equalsIgnoreCase(client.trim());
    }
}
