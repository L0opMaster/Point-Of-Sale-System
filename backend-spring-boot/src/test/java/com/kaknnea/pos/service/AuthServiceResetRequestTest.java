package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.Permission;
import com.kaknnea.pos.domain.Role;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.AuthDtos;
import com.kaknnea.pos.dto.SecurityDtos;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.LoginAuditRepository;
import com.kaknnea.pos.repository.PasswordResetTokenRepository;
import com.kaknnea.pos.repository.PermissionRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.security.JwtUtil;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.security.crypto.password.PasswordEncoder;

/**
 * Database-free: the P3-7A containment of the public password-reset request ({@link AuthService#requestPasswordReset}),
 * plus guards that the login and change-password responses keep their shape.
 */
@ExtendWith(MockitoExtension.class)
class AuthServiceResetRequestTest {

    static final String GENERIC_MESSAGE =
            "Password recovery by email is currently unavailable. Please contact an administrator.";

    @Mock private UserRepository userRepository;
    @Mock private PasswordEncoder passwordEncoder;
    @Mock private JwtUtil jwtUtil;
    @Mock private LoginAuditRepository loginAuditRepository;
    @Mock private PasswordResetTokenRepository passwordResetTokenRepository;
    @Mock private DeviceRepository deviceRepository;
    @Mock private PermissionRepository permissionRepository;

    private AuthService service;

    @BeforeEach
    void setUp() {
        service = new AuthService(userRepository, passwordEncoder, jwtUtil, loginAuditRepository,
                passwordResetTokenRepository, deviceRepository, permissionRepository);
    }

    private static SecurityDtos.PasswordResetRequest resetRequest(String email) {
        SecurityDtos.PasswordResetRequest request = new SecurityDtos.PasswordResetRequest();
        request.setEmail(email);
        return request;
    }

    @Test
    void requestReset_answersAKnownAndAnUnknownEmailIdentically_withNoToken() {
        // even if an account existed, the method must not look at it
        org.mockito.Mockito.lenient().when(userRepository.findByEmail("known@example.com")).thenReturn(Optional.of(new User()));

        SecurityDtos.PasswordResetResponse known = service.requestPasswordReset(resetRequest("known@example.com"));
        SecurityDtos.PasswordResetResponse unknown = service.requestPasswordReset(resetRequest("nobody@example.com"));

        assertNull(known.getToken());
        assertNull(unknown.getToken());
        assertEquals(GENERIC_MESSAGE, known.getMessage());
        assertEquals(known, unknown, "same values for both; the response says nothing about the account");
    }

    @Test
    void requestReset_neverTouchesAnyRepository_andCreatesNoToken() {
        service.requestPasswordReset(resetRequest("known@example.com"));
        service.requestPasswordReset(resetRequest("nobody@example.com"));

        verifyNoInteractions(userRepository, passwordResetTokenRepository, loginAuditRepository, deviceRepository,
                permissionRepository, jwtUtil, passwordEncoder);
    }

    // ── existing contracts that must not have moved ─────────────────────

    @Test
    void login_keepsItsResponseShape() {
        Permission permission = new Permission();
        permission.setName("POS_SALE");
        Role role = new Role();
        role.setName("CASHIER");
        role.getPermissions().add(permission);
        User user = new User();
        user.setId(9L);
        user.setEmail("cashier@example.com");
        user.setFullName("Cashier");
        user.setPasswordHash("hash");
        user.setActive(true);
        user.getRoles().add(role);
        when(userRepository.findByEmail("cashier@example.com")).thenReturn(Optional.of(user));
        when(passwordEncoder.matches("pw", "hash")).thenReturn(true);
        when(jwtUtil.generateToken(any(), any(), any(), any(), any())).thenReturn("signed-jwt");

        AuthDtos.LoginRequest request = new AuthDtos.LoginRequest();
        request.setEmail("cashier@example.com");
        request.setPassword("pw");
        request.setTerminalId("TEST-TERMINAL-1");
        AuthDtos.LoginResponse response = service.login(request, "127.0.0.1", "test-agent");

        assertEquals("signed-jwt", response.getToken());
        assertEquals(9L, response.getUser().getId());
        assertEquals(List.of("CASHIER"), response.getUser().getRoles());
        assertEquals(List.of("POS_SALE"), response.getUser().getPermissions());
    }

    @Test
    void changePassword_keepsItsResponseShape() {
        User user = new User();
        user.setPasswordHash("old-hash");
        when(userRepository.findByEmail("me@example.com")).thenReturn(Optional.of(user));
        when(passwordEncoder.matches("current", "old-hash")).thenReturn(true);
        when(passwordEncoder.matches("brand-new", "old-hash")).thenReturn(false);
        when(passwordEncoder.encode("brand-new")).thenReturn("new-hash");

        SecurityDtos.PasswordChangeRequest request = new SecurityDtos.PasswordChangeRequest();
        request.setCurrentPassword("current");
        request.setNewPassword("brand-new");
        SecurityDtos.PasswordResetResponse response = service.changePassword("me@example.com", request);

        assertNull(response.getToken());
        assertEquals("Password changed successfully", response.getMessage());
        assertEquals("new-hash", user.getPasswordHash());
    }
}
