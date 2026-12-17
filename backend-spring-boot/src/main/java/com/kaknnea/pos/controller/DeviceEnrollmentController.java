package com.kaknnea.pos.controller;

import com.kaknnea.pos.service.DeviceEnrollmentService;
import jakarta.servlet.http.HttpServletRequest;
import java.util.Map;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;

/**
 * Device enrollment (see {@link DeviceEnrollmentService}):
 * <ul>
 *   <li>{@code POST /api/devices/enrollment-codes} - a system administrator (the bind-device right) gets a one-time code, valid for
 *       15 minutes. Under {@code /api/devices/} so an administrator can enroll a brand-new POS that is not placed in a store yet
 *       (DeviceContextFilter lets that path through).</li>
 *   <li>{@code POST /api/auth/device-enrollment} {"terminalId", "code"} - the device exchanges the code for its device secret. No sign-in:
 *       the code is the credential (one use, per-address brake on wrong codes).</li>
 * </ul>
 */
@RestController
public class DeviceEnrollmentController {

    private final DeviceEnrollmentService enrollment;

    public DeviceEnrollmentController(DeviceEnrollmentService enrollment) {
        this.enrollment = enrollment;
    }

    @PostMapping("/api/devices/enrollment-codes")
    @PreAuthorize("hasAnyAuthority('PERM_SHIFTS_REGISTERS_BIND_DEVICE')")
    public Map<String, Object> issue(Authentication authentication) {
        DeviceEnrollmentService.IssuedCode issued = enrollment.issue(authentication == null ? null : authentication.getName());
        return Map.of("code", issued.code(), "expiresAt", issued.expiresAt().toString(),
                "expiresInSeconds", DeviceEnrollmentService.CODE_TTL.toSeconds());
    }

    @PostMapping("/api/auth/device-enrollment")
    public Map<String, Object> enroll(@RequestBody Map<String, String> body, HttpServletRequest http) {
        String terminalId = body.get("terminalId");
        String secret = enrollment.enroll(terminalId, body.get("code"), http.getRemoteAddr());
        return Map.of("terminalId", terminalId.trim(), "deviceSecret", secret);
    }
}
