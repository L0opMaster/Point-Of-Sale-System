package com.kaknnea.pos.security;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.options;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.RoleRepository;
import com.kaknnea.pos.repository.UserRepository;
import java.util.Locale;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;

/**
 * The Flutter web admin panel ({@code admin_panel_flutter_web}) talks to the API from another origin ({@code http://localhost:3000} in
 * development), so the browser asks first (a CORS preflight) and then sends {@code X-Client: web} and {@code Authorization} with
 * credentials allowed. This pins what the live smoke test proved against the real server: the panel's origin is answered on the login and
 * on an authenticated read, the headers it sends are allowed, and an unknown origin is refused.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class CorsWebPanelIntegrationTest {

    private static final String PANEL = "http://localhost:3000";
    private static final String PASSWORD = "Passw0rd!Strong1";

    @Autowired private MockMvc mockMvc;
    @Autowired private UserRepository users;
    @Autowired private RoleRepository roles;
    @Autowired private PasswordEncoder encoder;

    private User owner;

    @BeforeEach
    void setUp() {
        User u = new User();
        u.setEmail("cors-" + UUID.randomUUID().toString().substring(0, 8) + "@kaknnea.test");
        u.setFullName("Cors owner");
        u.setPasswordHash(encoder.encode(PASSWORD));
        u.getRoles().add(roles.findByName("OWNER").orElseThrow());
        owner = users.saveAndFlush(u);
    }

    private MockHttpServletResponse preflight(String origin, String path, String method, String headers) throws Exception {
        return mockMvc.perform(options(path)
                        .header("Origin", origin)
                        .header("Access-Control-Request-Method", method)
                        .header("Access-Control-Request-Headers", headers))
                .andReturn().getResponse();
    }

    private static void assertAllowsHeaders(MockHttpServletResponse r, String... headers) {
        String allowed = String.valueOf(r.getHeader("Access-Control-Allow-Headers")).toLowerCase(Locale.ROOT);
        for (String h : headers) {
            assertTrue(allowed.contains(h), "allowed headers " + allowed + " must contain " + h);
        }
    }

    @Test
    void theLoginPreflightOfThePanelIsAllowedWithItsWebClientHeaderAndCredentials() throws Exception {
        MockHttpServletResponse r = preflight(PANEL, "/api/auth/login", "POST", "content-type,x-client");
        assertEquals(200, r.getStatus());
        assertEquals(PANEL, r.getHeader("Access-Control-Allow-Origin"));
        assertEquals("true", r.getHeader("Access-Control-Allow-Credentials"));
        assertTrue(String.valueOf(r.getHeader("Access-Control-Allow-Methods")).contains("POST"));
        assertAllowsHeaders(r, "content-type", "x-client");
    }

    @Test
    void anAuthenticatedReadPreflightAllowsTheBearerTokenAndTheWebClientHeader() throws Exception {
        MockHttpServletResponse r = preflight(PANEL, "/api/auth/me", "GET", "authorization,x-client");
        assertEquals(200, r.getStatus());
        assertEquals(PANEL, r.getHeader("Access-Control-Allow-Origin"));
        assertAllowsHeaders(r, "authorization", "x-client");
    }

    @Test
    void thePanelSignsInAsTheWebClientAndReadsWithItsTokenAcrossOrigins() throws Exception {
        MockHttpServletResponse login = mockMvc.perform(post("/api/auth/login")
                        .header("Origin", PANEL)
                        .header("X-Client", "web")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"email\":\"" + owner.getEmail() + "\",\"password\":\"" + PASSWORD + "\",\"clientType\":\"web\"}"))
                .andReturn().getResponse();
        assertEquals(200, login.getStatus(), login.getContentAsString());
        assertEquals(PANEL, login.getHeader("Access-Control-Allow-Origin"));
        assertEquals("true", login.getHeader("Access-Control-Allow-Credentials"));

        String token = JsonPath.read(login.getContentAsString(), "$.token");
        MockHttpServletResponse me = mockMvc.perform(get("/api/auth/me")
                        .header("Origin", PANEL)
                        .header("X-Client", "web")
                        .header("Authorization", "Bearer " + token))
                .andReturn().getResponse();
        assertEquals(200, me.getStatus(), me.getContentAsString());
        assertEquals(PANEL, me.getHeader("Access-Control-Allow-Origin"));
        assertEquals(Boolean.TRUE, JsonPath.read(me.getContentAsString(), "$.allStoresAccess"));
    }

    @Test
    void anUnknownOriginIsRefused() throws Exception {
        MockHttpServletResponse r = preflight("https://evil.example", "/api/auth/login", "POST", "content-type,x-client");
        assertEquals(403, r.getStatus());
        assertNull(r.getHeader("Access-Control-Allow-Origin"));
    }
}
