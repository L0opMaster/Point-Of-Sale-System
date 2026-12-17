package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Device;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.StoreType;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.domain.UserStore;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.LoginAuditRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.RoleRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.repository.UserStoreRepository;
import com.kaknnea.pos.service.PlatformSecurityPolicyService;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.testcontainers.containers.MySQLContainer;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;

/**
 * End-to-end integration tests running against an isolated Testcontainers MySQL 8 instance + real Hibernate
 * WITHOUT {@code @Transactional} on the test class, so every HTTP request executes under production
 * {@code spring.jpa.open-in-view: false} session boundaries:
 * <ul>
 *   <li>Regression for LazyInitializationException on {@code Register} and {@code Role.permissions} during bound-device login;</li>
 *   <li>V221 {@code /api/platform/security-policy} SUPER_ADMIN authorization & {@code PLATFORM}-tier audit isolation;</li>
 *   <li>Strict mode ({@code true}) blocking unplaced branch staff ({@code 403 DEVICE_UNASSIGNED}) while allowing global {@code OWNER};</li>
 *   <li>Flexible mode ({@code false}) placing multi-store managers only into one of their own assigned stores.</li>
 * </ul>
 */
@Testcontainers(disabledWithoutDocker = true)
@SpringBootTest
@AutoConfigureMockMvc
class DevicePlacementPolicyAndBoundLoginIntegrationTest {

    @Container
    static final MySQLContainer<?> MYSQL = new MySQLContainer<>("mysql:8.0")
            .withDatabaseName("kaknnea_pos_v221_test")
            .withUsername("kaknnea")
            .withPassword("kaknnea");

    @DynamicPropertySource
    static void registerProps(DynamicPropertyRegistry registry) {
        registry.add("spring.datasource.url", MYSQL::getJdbcUrl);
        registry.add("spring.datasource.username", MYSQL::getUsername);
        registry.add("spring.datasource.password", MYSQL::getPassword);
        registry.add("app.jwt.secret", () -> "TEST-ONLY-NOT-A-REAL-SECRET-device-placement-v221-test-0123456789");
        registry.add("app.security.require-device-placement", () -> "true");
        registry.add("app.rate-limit.enabled", () -> "false");
        registry.add("spring.mail.host", () -> "127.0.0.1");
        registry.add("spring.mail.port", () -> "1");
    }

    private static final String PASSWORD = "Passw0rd!Strong1";

    @Autowired private MockMvc mockMvc;
    @Autowired private UserRepository users;
    @Autowired private RoleRepository roles;
    @Autowired private StoreRepository stores;
    @Autowired private RegisterRepository registers;
    @Autowired private DeviceRepository devices;
    @Autowired private UserStoreRepository userStores;
    @Autowired private LoginAuditRepository loginAudits;
    @Autowired private BusinessSettingsRepository businessSettings;
    @Autowired private PlatformSecurityPolicyService policyService;
    @Autowired private PasswordEncoder encoder;
    @Autowired private JdbcTemplate jdbc;

    private final List<Long> createdDeviceIds = new ArrayList<>();
    private final List<Long> createdRegisterIds = new ArrayList<>();
    private final List<Long> createdUserIds = new ArrayList<>();
    private final List<Long> createdStoreIds = new ArrayList<>();
    private Boolean originalOverride;

    @BeforeEach
    void setUp() {
        BusinessSettings bs = businessSettings.findAll().stream().findFirst().orElseThrow();
        originalOverride = bs.getRequireDevicePlacement();
        bs.setRequireDevicePlacement(null);
        businessSettings.saveAndFlush(bs);
        policyService.evictCache();
    }

    @AfterEach
    void tearDown() {
        for (Long did : createdDeviceIds) {
            devices.findById(did).ifPresent(d -> {
                d.setRegister(null);
                d.setStore(null);
                devices.saveAndFlush(d);
                devices.deleteById(did);
            });
        }
        for (Long rid : createdRegisterIds) {
            registers.deleteById(rid);
        }
        for (Long uid : createdUserIds) {
            jdbc.update("delete from audit_logs where actor_id = ?", uid);
            jdbc.update("delete from login_audit_logs where user_id = ?", uid);
            jdbc.update("delete from user_stores where user_id = ?", uid);
            jdbc.update("delete from devices where user_id = ?", uid);
            users.deleteById(uid);
        }
        for (Long sid : createdStoreIds) {
            stores.deleteById(sid);
        }
        BusinessSettings bs = businessSettings.findAll().stream().findFirst().orElseThrow();
        bs.setRequireDevicePlacement(originalOverride);
        businessSettings.saveAndFlush(bs);
        policyService.evictCache();
    }

    private Store createStore(String prefix) {
        String tag = UUID.randomUUID().toString().substring(0, 8);
        Store s = new Store();
        s.setName(prefix + "-" + tag);
        s.setStoreCode("TST-" + tag.toUpperCase());
        s.setStoreType(StoreType.RESTAURANT);
        Store saved = stores.saveAndFlush(s);
        createdStoreIds.add(saved.getId());
        return saved;
    }

    private User createUser(String roleName, List<Store> assigned) {
        String tag = UUID.randomUUID().toString().substring(0, 8);
        User u = new User();
        u.setEmail(roleName.toLowerCase() + "-" + tag + "@kaknnea.test");
        u.setUsername(roleName.toLowerCase().replace('_', '.') + "." + tag);
        u.setFullName("Test " + roleName);
        u.setPasswordHash(encoder.encode(PASSWORD));
        u.setActive(true);
        u.getRoles().add(roles.findByName(roleName).orElseThrow());
        User saved = users.saveAndFlush(u);
        createdUserIds.add(saved.getId());
        for (Store st : assigned) {
            UserStore us = new UserStore();
            us.setUser(saved);
            us.setStore(st);
            us.setActive(true);
            userStores.saveAndFlush(us);
        }
        return saved;
    }

    private MvcResult loginRequest(String email, String terminalId, boolean webClient) throws Exception {
        String body = terminalId != null
                ? "{\"email\":\"" + email + "\",\"password\":\"" + PASSWORD + "\",\"terminalId\":\"" + terminalId + "\"}"
                : "{\"email\":\"" + email + "\",\"password\":\"" + PASSWORD + "\",\"clientType\":\"web\"}";
        var builder = post("/api/auth/login")
                .contentType(MediaType.APPLICATION_JSON)
                .content(body);
        if (webClient) {
            builder.header("X-Client", "web");
        } else if (terminalId != null) {
            builder.header("X-Terminal-Id", terminalId);
        }
        return mockMvc.perform(builder).andReturn();
    }

    @Test
    void managerLoggingIntoRegisterBoundDeviceSucceedsWithoutLazyInit500_andBlocksOtherBranchManager() throws Exception {
        Store branchA = createStore("BranchA");
        Store branchB = createStore("BranchB");

        Register regA = new Register();
        regA.setStore(branchA);
        regA.setCode("REG-A-" + UUID.randomUUID().toString().substring(0, 6));
        regA.setName("Branch A Counter 1");
        regA.setActive(true);
        regA = registers.saveAndFlush(regA);
        createdRegisterIds.add(regA.getId());

        String tid = "POS-BOUND-" + UUID.randomUUID().toString().substring(0, 8);
        Device bound = new Device();
        bound.setTerminalId(tid);
        bound.setName("Bound POS");
        bound.setActive(true);
        bound.setStore(branchA);
        bound.setRegister(regA);
        bound = devices.saveAndFlush(bound);
        createdDeviceIds.add(bound.getId());

        User mgrA = createUser("MANAGER", List.of(branchA));
        User mgrB = createUser("MANAGER", List.of(branchB));

        // Regression check: under open-in-view=false with no outer @Transactional, must return 200 (never 500 LazyInitializationException!)
        MvcResult okRes = loginRequest(mgrA.getEmail(), tid, false);
        assertEquals(200, okRes.getResponse().getStatus(),
                "Bound-register login returned non-200: " + okRes.getResponse().getContentAsString());

        // Cross-store manager on Branch A's register-bound terminal must be rejected cleanly (not 500)
        MvcResult mismatchRes = loginRequest(mgrB.getEmail(), tid, false);
        assertTrue(mismatchRes.getResponse().getStatus() == 400 || mismatchRes.getResponse().getStatus() == 403,
                "Expected 400/403 DEVICE_STORE_MISMATCH, got " + mismatchRes.getResponse().getStatus());
        assertEquals("DEVICE_STORE_MISMATCH",
                JsonPath.read(mismatchRes.getResponse().getContentAsString(), "$.code"));
    }

    @Test
    void policyEndpointRestrictsToSuperAdmin_preservesNullDefault_andEnforcesStrictVsFlexiblePlacement() throws Exception {
        Store store1 = createStore("HQ");
        Store store2 = createStore("Branch2");
        Store store3 = createStore("Branch3");

        User superAdmin = createUser("SUPER_ADMIN", List.of());
        User owner = createUser("OWNER", List.of());
        User sysAdmin = createUser("SYSTEM_ADMIN", List.of());
        User cashierB2 = createUser("CASHIER", List.of(store2));
        User mgr23 = createUser("MANAGER", List.of(store2, store3));

        String saTok = JsonPath.read(loginRequest(superAdmin.getEmail(), null, true).getResponse().getContentAsString(), "$.token");
        String ownerTok = JsonPath.read(loginRequest(owner.getEmail(), null, true).getResponse().getContentAsString(), "$.token");
        String sysTok = JsonPath.read(loginRequest(sysAdmin.getEmail(), null, true).getResponse().getContentAsString(), "$.token");

        // 1) OWNER and SYSTEM_ADMIN must get 403 on GET & PUT /api/platform/security-policy
        mockMvc.perform(get("/api/platform/security-policy").header("Authorization", "Bearer " + ownerTok).header("X-Client", "web"))
                .andExpect(status().isForbidden());
        mockMvc.perform(put("/api/platform/security-policy").header("Authorization", "Bearer " + ownerTok).header("X-Client", "web")
                        .contentType(MediaType.APPLICATION_JSON).content("{\"requireDevicePlacement\":false}"))
                .andExpect(status().isForbidden());
        mockMvc.perform(get("/api/platform/security-policy").header("Authorization", "Bearer " + sysTok).header("X-Client", "web"))
                .andExpect(status().isForbidden());

        // 2) With NULL DB column and app.security.require-device-placement=true, GET returns true + DEFAULT_CONFIG
        MvcResult initPolicy = mockMvc.perform(get("/api/platform/security-policy")
                        .header("Authorization", "Bearer " + saTok).header("X-Client", "web"))
                .andExpect(status().isOk())
                .andReturn();
        assertEquals(Boolean.TRUE, JsonPath.read(initPolicy.getResponse().getContentAsString(), "$.requireDevicePlacement"));
        assertEquals("DEFAULT_CONFIG", JsonPath.read(initPolicy.getResponse().getContentAsString(), "$.source"));

        // 3) Strict mode ON: new CASHIER tablet stays unplaced & receives 403 DEVICE_UNASSIGNED on store APIs,
        //    whereas global OWNER on an unplaced device is allowed through (SYSTEM_GLOBAL_ACCESS).
        String strictCashierTid = "POS-STRICT-CSH-" + UUID.randomUUID().toString().substring(0, 8);
        MvcResult cshLogin = loginRequest(cashierB2.getEmail(), strictCashierTid, false);
        assertEquals(200, cshLogin.getResponse().getStatus());
        Device cshDev = devices.findByTerminalId(strictCashierTid).orElseThrow();
        createdDeviceIds.add(cshDev.getId());
        assertNull(cshDev.getStore(), "In strict multi-store mode, new tablet must remain unplaced");

        String cshTok = JsonPath.read(cshLogin.getResponse().getContentAsString(), "$.token");
        MvcResult blockedRes = mockMvc.perform(get("/api/products")
                        .header("Authorization", "Bearer " + cshTok)
                        .header("X-Terminal-Id", strictCashierTid))
                .andExpect(status().isForbidden())
                .andReturn();
        assertEquals("DEVICE_UNASSIGNED", JsonPath.read(blockedRes.getResponse().getContentAsString(), "$.code"));

        String ownerTabletTid = "POS-STRICT-OWN-" + UUID.randomUUID().toString().substring(0, 8);
        MvcResult ownTabletLogin = loginRequest(owner.getEmail(), ownerTabletTid, false);
        assertEquals(200, ownTabletLogin.getResponse().getStatus());
        Device ownDev = devices.findByTerminalId(ownerTabletTid).orElseThrow();
        createdDeviceIds.add(ownDev.getId());
        String ownTabletTok = JsonPath.read(ownTabletLogin.getResponse().getContentAsString(), "$.token");
        mockMvc.perform(get("/api/products")
                        .header("Authorization", "Bearer " + ownTabletTok)
                        .header("X-Terminal-Id", ownerTabletTid))
                .andExpect(status().isOk());

        // 4) SUPER_ADMIN flips strict mode OFF -> writes PLATFORM-scope audit log (invisible to tenant OWNER)
        mockMvc.perform(put("/api/platform/security-policy")
                        .header("Authorization", "Bearer " + saTok).header("X-Client", "web")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"requireDevicePlacement\":false}"))
                .andExpect(status().isOk());

        Integer leakedToClient = jdbc.queryForObject(
                "select count(*) from audit_logs where action = 'PLATFORM_SECURITY_POLICY_UPDATED' and scope <> 'PLATFORM'",
                Integer.class);
        assertEquals(0, leakedToClient, "Super Admin policy update must never write CLIENT-scope audit entries");

        // 5) Flexible mode OFF: multi-store MANAGER assigned to [store2, store3] auto-places into store2 (not store1!)
        //    and re-login succeeds cleanly without DEVICE_STORE_MISMATCH.
        String flexMgrTid = "POS-FLEX-MGR-" + UUID.randomUUID().toString().substring(0, 8);
        MvcResult mgrFirstLogin = loginRequest(mgr23.getEmail(), flexMgrTid, false);
        assertEquals(200, mgrFirstLogin.getResponse().getStatus());
        Device mgrDev = devices.findByTerminalId(flexMgrTid).orElseThrow();
        createdDeviceIds.add(mgrDev.getId());
        assertNotNull(mgrDev.getStore(), "In flexible mode, multi-store manager tablet should auto-place");
        assertTrue(List.of(store2.getId(), store3.getId()).contains(mgrDev.getStore().getId()),
                "Device must be placed in one of manager's assigned stores [store2, store3], got " + mgrDev.getStore().getId());

        MvcResult mgrSecondLogin = loginRequest(mgr23.getEmail(), flexMgrTid, false);
        assertEquals(200, mgrSecondLogin.getResponse().getStatus(),
                "Second login on auto-placed tablet must succeed without DEVICE_STORE_MISMATCH");
    }
}
