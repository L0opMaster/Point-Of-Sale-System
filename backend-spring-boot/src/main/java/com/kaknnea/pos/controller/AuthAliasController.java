package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.AuthDtos;
import com.kaknnea.pos.dto.SecurityDtos;
import com.kaknnea.pos.security.ClientIdentityPolicy;
import com.kaknnea.pos.security.DeviceSecretPolicy;
import com.kaknnea.pos.service.AuthService;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/auth")
public class AuthAliasController {
    private final AuthService authService;

    /** Optional (a controller built by hand in a unit test has none): the "every staff app signs in as a device" rule. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private ClientIdentityPolicy clientIdentity;

    /** Optional as well: an enrolled device must prove itself with its device secret (anti-spoofing, see DeviceSecretPolicy). */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private DeviceSecretPolicy deviceSecret;

    public AuthAliasController(AuthService authService) {
        this.authService = authService;
    }

    @PostMapping("/login")
    public AuthDtos.LoginResponse login(@Valid @RequestBody AuthDtos.LoginRequest request, HttpServletRequest http) {
        if (clientIdentity != null) {
            clientIdentity.checkLogin(http.getHeader(ClientIdentityPolicy.CLIENT_HEADER), request);
        }
        if (deviceSecret != null) {
            deviceSecret.checkLogin(request.getTerminalId(), http.getHeader(DeviceSecretPolicy.SECRET_HEADER));
        }
        return authService.login(request, http.getRemoteAddr(), http.getHeader("User-Agent"));
    }

    @PostMapping("/request-reset")
    public SecurityDtos.PasswordResetResponse requestReset(
            @Valid @RequestBody SecurityDtos.PasswordResetRequest request) {
        return authService.requestPasswordReset(request);
    }

    @PostMapping("/reset")
    public SecurityDtos.PasswordResetResponse reset(@Valid @RequestBody SecurityDtos.PasswordResetConfirm request) {
        return authService.resetPassword(request);
    }

    @PostMapping("/change-password")
    @org.springframework.security.access.prepost.PreAuthorize("isAuthenticated()")
    public SecurityDtos.PasswordResetResponse changePassword(
            @Valid @RequestBody SecurityDtos.PasswordChangeRequest request,
            Authentication authentication) {
        return authService.changePassword(authentication.getName(), request);
    }

    @PostMapping("/change-username")
    @org.springframework.security.access.prepost.PreAuthorize("isAuthenticated()")
    public SecurityDtos.UsernameChangeResponse changeUsername(
            @Valid @RequestBody SecurityDtos.UsernameChangeRequest request,
            Authentication authentication) {
        return authService.changeUsername(authentication.getName(), request);
    }
}
