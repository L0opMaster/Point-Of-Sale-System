package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.kaknnea.pos.exception.GlobalExceptionHandler;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.LoginAuditRepository;
import com.kaknnea.pos.repository.PasswordResetTokenRepository;
import com.kaknnea.pos.repository.PermissionRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.security.JwtUtil;
import com.kaknnea.pos.service.AuthService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.http.MediaType;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

/**
 * Database-free and application-free (standalone MockMvc, no Spring context): both public reset-request routes share
 * {@link AuthService#requestPasswordReset} and so answer every valid request with the same status and body.
 */
@ExtendWith(MockitoExtension.class)
class AuthResetRequestRoutesTest {

    @Mock private UserRepository userRepository;
    @Mock private PasswordEncoder passwordEncoder;
    @Mock private JwtUtil jwtUtil;
    @Mock private LoginAuditRepository loginAuditRepository;
    @Mock private PasswordResetTokenRepository passwordResetTokenRepository;
    @Mock private DeviceRepository deviceRepository;
    @Mock private PermissionRepository permissionRepository;

    private final ObjectMapper mapper = new ObjectMapper();
    private MockMvc mvc;

    @BeforeEach
    void setUp() {
        // the real service (all its repositories are mocks), so the shared method is what answers both routes
        AuthService service = new AuthService(userRepository, passwordEncoder, jwtUtil, loginAuditRepository,
                passwordResetTokenRepository, deviceRepository, permissionRepository);
        mvc = MockMvcBuilders.standaloneSetup(new AuthController(service), new AuthAliasController(service))
                .setControllerAdvice(new GlobalExceptionHandler())
                .build();
    }

    private String call(String path, String email) throws Exception {
        var result = mvc.perform(post(path).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"email\":\"" + email + "\"}"))
                .andExpect(status().isOk())
                .andReturn();
        return result.getResponse().getContentAsString();
    }

    @Test
    void bothRoutes_answerKnownAndUnknownEmailsWithTheSameBody_andNoToken() throws Exception {
        String reference = call("/api/auth/request-reset", "known@example.com");
        for (String path : new String[] {"/api/auth/request-reset", "/auth/request-reset"}) {
            for (String email : new String[] {"known@example.com", "nobody@example.com"}) {
                assertEquals(reference, call(path, email), path + " / " + email);
            }
        }

        JsonNode body = mapper.readTree(reference);
        assertEquals(2, body.size(), "the existing two-field shape");
        assertFalse(body.has("token") && !body.get("token").isNull(), "no token is ever returned");
        assertEquals("Password recovery by email is currently unavailable. Please contact an administrator.",
                body.get("message").asText());
        verifyNoInteractions(userRepository, passwordResetTokenRepository);
    }

    @Test
    void aMalformedEmail_keepsTheExistingValidationResponse_whichDependsOnlyOnTheInput() throws Exception {
        for (String path : new String[] {"/api/auth/request-reset", "/auth/request-reset"}) {
            String body = mvc.perform(post(path).contentType(MediaType.APPLICATION_JSON).content("{\"email\":\"not-an-email\"}"))
                    .andExpect(status().isBadRequest())
                    .andReturn().getResponse().getContentAsString();
            assertEquals("Validation failed", mapper.readTree(body).get("message").asText());
        }
        verifyNoInteractions(userRepository, passwordResetTokenRepository);
    }
}
