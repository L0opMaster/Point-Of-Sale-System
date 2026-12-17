package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Device;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.DeviceEnrollmentCodeRepository;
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
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.annotation.Transactional;

/**
 * Master Plan phase J, end to end: a manager issues a one-time enrollment code, a device exchanges it for its device secret, and from then
 * on a sign-in with that terminal id needs the secret - a copied terminal id alone is refused with {@code DEVICE_SECRET_INVALID}. Only
 * hashes are stored. A device that was never enrolled still signs in while {@code app.security.require-device-secret} is off (the default).
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class DeviceEnrollmentIntegrationTest {

    private static final String PASSWORD = "Passw0rd!Strong1";

    @Autowired private MockMvc mockMvc;
    @Autowired private UserRepository users;
    @Autowired private RoleRepository roles;
    @Autowired private PasswordEncoder encoder;
    @Autowired private DeviceRepository devices;
    @Autowired private DeviceEnrollmentCodeRepository codes;

    private User admin;
    private User cashier;

    private User user(String role) {
        User u = new User();
        u.setEmail("enroll-" + role.toLowerCase() + "-" + UUID.randomUUID().toString().substring(0, 8) + "@kaknnea.test");
        u.setFullName("Enrollment " + role);
        u.setPasswordHash(encoder.encode(PASSWORD));
        u.getRoles().add(roles.findByName(role).orElseThrow());
        return users.saveAndFlush(u);
    }

    @BeforeEach
    void setUp() {
        admin = user("SYSTEM_ADMIN");
        cashier = user("CASHIER");
    }

    private MockHttpServletResponse login(User u, String terminalId, String secret) throws Exception {
        MockHttpServletRequestBuilder b = post("/api/auth/login").contentType(MediaType.APPLICATION_JSON)
                .content("{\"email\":\"" + u.getEmail() + "\",\"password\":\"" + PASSWORD + "\",\"terminalId\":\"" + terminalId + "\"}");
        if (secret != null) {
            b = b.header("X-Device-Secret", secret);
        }
        return mockMvc.perform(b).andReturn().getResponse();
    }

    private String token(User u, String terminalId) throws Exception {
        MockHttpServletResponse r = login(u, terminalId, null);
        assertEquals(200, r.getStatus(), r.getContentAsString());
        return JsonPath.read(r.getContentAsString(), "$.token");
    }

    private MockHttpServletResponse issue(String bearer) throws Exception {
        return mockMvc.perform(post("/api/devices/enrollment-codes").header("Authorization", "Bearer " + bearer)).andReturn().getResponse();
    }

    private MockHttpServletResponse enroll(String terminalId, String code) throws Exception {
        return mockMvc.perform(post("/api/auth/device-enrollment").contentType(MediaType.APPLICATION_JSON)
                .content("{\"terminalId\":\"" + terminalId + "\",\"code\":\"" + code + "\"}")).andReturn().getResponse();
    }

    private static String code(MockHttpServletResponse r) throws Exception {
        return JsonPath.read(r.getContentAsString(), "$.code");
    }

    private static String errorCode(MockHttpServletResponse r) throws Exception {
        return JsonPath.read(r.getContentAsString(), "$.code");
    }

    @Test
    void anAdministratorIssuesACode_theDeviceExchangesIt_andThenItsTerminalIdAloneNoLongerSignsIn() throws Exception {
        String bearer = token(admin, "POS-" + UUID.randomUUID());
        MockHttpServletResponse issued = issue(bearer);
        assertEquals(200, issued.getStatus(), issued.getContentAsString());
        String code = code(issued);
        assertEquals(10, code.length());

        String terminal = "POS-" + UUID.randomUUID();
        MockHttpServletResponse enrolled = enroll(terminal, code);
        assertEquals(200, enrolled.getStatus(), enrolled.getContentAsString());
        String secret = JsonPath.read(enrolled.getContentAsString(), "$.deviceSecret");
        assertTrue(secret.length() >= 43, "32 random bytes");

        // only hashes are kept
        Device device = devices.findByTerminalId(terminal).orElseThrow();
        assertTrue(device.isEnrolled());
        assertNotEquals(secret, device.getSecretHash());
        assertEquals(64, device.getSecretHash().length());
        assertNotNull(device.getSecretIssuedAt());
        codes.findAll().forEach(c -> assertNotEquals(code, c.getCodeHash()));

        // spoofing: the terminal id without (or with a wrong) secret is refused, before the password is looked at
        MockHttpServletResponse spoofed = login(cashier, terminal, null);
        assertEquals(400, spoofed.getStatus());
        assertEquals("DEVICE_SECRET_INVALID", errorCode(spoofed));
        assertEquals("DEVICE_SECRET_INVALID", errorCode(login(cashier, terminal, "not-the-secret")));

        // the real device signs in
        MockHttpServletResponse ok = login(cashier, terminal, secret);
        assertEquals(200, ok.getStatus(), ok.getContentAsString());
        assertNotNull(JsonPath.read(ok.getContentAsString(), "$.token"));
    }

    @Test
    void aCodeWorksOnce() throws Exception {
        String code = code(issue(token(admin, "POS-" + UUID.randomUUID())));
        assertEquals(200, enroll("POS-" + UUID.randomUUID(), code).getStatus());
        MockHttpServletResponse again = enroll("POS-" + UUID.randomUUID(), code);
        assertEquals(400, again.getStatus());
        assertEquals("ENROLLMENT_CODE_INVALID", errorCode(again));
        assertEquals("ENROLLMENT_CODE_INVALID", errorCode(enroll("POS-" + UUID.randomUUID(), "ABCDEFGHJK")), "an unknown code");
    }

    @Test
    void reEnrollingADeviceReplacesItsSecret() throws Exception {
        String bearer = token(admin, "POS-" + UUID.randomUUID());
        String terminal = "POS-" + UUID.randomUUID();
        String first = JsonPath.read(enroll(terminal, code(issue(bearer))).getContentAsString(), "$.deviceSecret");
        String second = JsonPath.read(enroll(terminal, code(issue(bearer))).getContentAsString(), "$.deviceSecret");
        assertNotEquals(first, second);
        assertEquals("DEVICE_SECRET_INVALID", errorCode(login(cashier, terminal, first)), "the old secret stops working");
        assertEquals(200, login(cashier, terminal, second).getStatus());
    }

    @Test
    void aTerminatedDeviceCannotBeEnrolled() throws Exception {
        Device dead = new Device();
        dead.setTerminalId("POS-" + UUID.randomUUID());
        dead.setName("Lost tablet");
        dead.setActive(false);
        devices.saveAndFlush(dead);
        MockHttpServletResponse r = enroll(dead.getTerminalId(), code(issue(token(admin, "POS-" + UUID.randomUUID()))));
        assertEquals(400, r.getStatus());
        assertEquals("DEVICE_TERMINATED", errorCode(r));
        assertNull(devices.findByTerminalId(dead.getTerminalId()).orElseThrow().getSecretHash());
    }

    @Test
    void onlyTheBindDeviceRightIssuesCodes() throws Exception {
        assertEquals(403, issue(token(cashier, "POS-" + UUID.randomUUID())).getStatus());
        int anonymous = mockMvc.perform(post("/api/devices/enrollment-codes")).andReturn().getResponse().getStatus();
        assertTrue(anonymous == 401 || anonymous == 403, "no sign-in, no code: " + anonymous);
    }

    @Test
    void aDeviceThatWasNeverEnrolledStillSignsIn_whileTheSecretIsNotRequired() throws Exception {
        assertEquals(200, login(cashier, "MOBILE-" + UUID.randomUUID(), null).getStatus());
    }

    @Test
    void theDeviceListSaysWhichDevicesAreEnrolled() throws Exception {
        String bearer = token(admin, "POS-" + UUID.randomUUID());
        String terminal = "POS-" + UUID.randomUUID();
        enroll(terminal, code(issue(bearer)));
        MockHttpServletResponse list = mockMvc.perform(get("/api/devices").header("Authorization", "Bearer " + bearer)).andReturn().getResponse();
        assertEquals(200, list.getStatus(), list.getContentAsString());
        java.util.List<Boolean> flags = JsonPath.read(list.getContentAsString(), "$[?(@.terminalId == '" + terminal + "')].enrolled");
        assertEquals(java.util.List.of(true), flags);
        assertFalse(list.getContentAsString().contains("secretHash"), "the hash never leaves the server");
    }
}
