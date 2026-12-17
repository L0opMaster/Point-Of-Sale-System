package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Device;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.RoleRepository;
import com.kaknnea.pos.repository.UserRepository;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.annotation.Transactional;

/**
 * Every staff app signs in as a device. The rule is always on (production and every test suite): a sign-in with no
 * terminal id is refused with 400 {@code TERMINAL_ID_REQUIRED} on BOTH login routes, unless the client declares itself the admin web panel
 * ({@code X-Client: web} or {@code clientType: web}). A terminated device is told so with the {@code DEVICE_TERMINATED} code.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class ClientIdentityLoginIntegrationTest {

    private static final String PASSWORD = "Passw0rd!Strong1";
    private static final String[] LOGIN_ROUTES = {"/api/auth/login", "/auth/login"};

    @Autowired private MockMvc mockMvc;
    @Autowired private UserRepository users;
    @Autowired private RoleRepository roles;
    @Autowired private PasswordEncoder encoder;
    @Autowired private DeviceRepository devices;

    private User user;

    @BeforeEach
    void setUp() {
        User u = new User();
        u.setEmail("ci-" + UUID.randomUUID().toString().substring(0, 8) + "@kaknnea.test");
        u.setFullName("Client identity");
        u.setPasswordHash(encoder.encode(PASSWORD));
        u.getRoles().add(roles.findByName("CASHIER").orElseThrow());
        user = users.saveAndFlush(u);
    }

    private MvcResult login(String route, String terminalId, String clientType, String clientHeader) throws Exception {
        StringBuilder json = new StringBuilder("{\"email\":\"" + user.getEmail() + "\",\"password\":\"" + PASSWORD + "\"");
        if (terminalId != null) {
            json.append(",\"terminalId\":\"").append(terminalId).append("\"");
        }
        if (clientType != null) {
            json.append(",\"clientType\":\"").append(clientType).append("\"");
        }
        json.append("}");
        MockHttpServletRequestBuilder b = post(route).contentType(MediaType.APPLICATION_JSON).content(json.toString());
        if (clientHeader != null) {
            b = b.header("X-Client", clientHeader);
        }
        return mockMvc.perform(b).andReturn();
    }

    private void assertRequired(MvcResult r, String what) throws Exception {
        assertEquals(400, r.getResponse().getStatus(), what + ": " + r.getResponse().getContentAsString());
        assertEquals("TERMINAL_ID_REQUIRED", JsonPath.read(r.getResponse().getContentAsString(), "$.code"), what);
    }

    @Test
    void aSignInWithNoTerminalIdIsRefused_onBothLoginRoutes() throws Exception {
        for (String route : LOGIN_ROUTES) {
            assertRequired(login(route, null, null, null), route + " no terminal id");
            assertRequired(login(route, "   ", null, null), route + " blank terminal id");
            assertRequired(login(route, null, "mobile", "mobile"), route + " a staff app naming itself is not an exemption");
        }
    }

    @Test
    void aSignInWithATerminalIdWorks_andRegistersTheDevice() throws Exception {
        String terminal = "MOBILE-" + UUID.randomUUID();
        for (String route : LOGIN_ROUTES) {
            MvcResult ok = login(route, terminal, null, null);
            assertEquals(200, ok.getResponse().getStatus(), ok.getResponse().getContentAsString());
        }
        Device device = devices.findByTerminalId(terminal).orElseThrow();
        assertTrue(device.isActive(), "the mobile app is now a registered, terminable device");
    }

    @Test
    void theAdminWebPanelIsExempt_byHeaderOrByPayload() throws Exception {
        for (String route : LOGIN_ROUTES) {
            assertEquals(200, login(route, null, null, "web").getResponse().getStatus(), route + " X-Client: web");
            assertEquals(200, login(route, null, null, "WEB").getResponse().getStatus(), route + " case does not matter");
            assertEquals(200, login(route, null, "web", null).getResponse().getStatus(), route + " clientType: web");
        }
    }

    @Test
    void aTerminatedDeviceIsToldSoWithACode() throws Exception {
        Device dead = new Device();
        dead.setTerminalId("MOBILE-" + UUID.randomUUID());
        dead.setName("Lost phone");
        dead.setActive(false);
        devices.saveAndFlush(dead);

        for (String route : LOGIN_ROUTES) {
            MvcResult r = login(route, dead.getTerminalId(), null, null);
            assertEquals(400, r.getResponse().getStatus());
            assertEquals("DEVICE_TERMINATED", JsonPath.read(r.getResponse().getContentAsString(), "$.code"));
        }
    }
}
