package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.DeviceRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.annotation.Transactional;

/**
 * The server-side device gate: a request from a device that belongs to no store (no register, no assigned store - or unknown) is refused
 * with 403 {@code DEVICE_UNASSIGNED}, and never falls back to the user's own store membership. It may still ask about itself
 * ({@code /api/auth/me}, {@code /api/devices/current}) and be set up ({@code /api/devices/**}, the store / register lists). A placed
 * device, a request with no device at all (the web panel), and Top Management are unaffected.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class UnassignedDeviceGateIntegrationTest {

    private static final String[] BRANCH_MANAGER = {"ROLE_MANAGER"};
    private static final String[] OWNER = {"ROLE_OWNER", "PERM_SYSTEM_GLOBAL_ACCESS", "PERM_HR_EMPLOYEES_VIEW", "PERM_SHIFTS_REGISTERS_VIEW"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private DeviceRepository devices;

    private User managerA;
    private User owner;
    private String unassigned;
    private String assigned;
    private String bound;

    @BeforeEach
    void setUp() {
        Phase1Fixtures fx = new Phase1Fixtures(ctx);
        StoreTerminals terminals = new StoreTerminals(devices, ctx.getBean(com.kaknnea.pos.repository.RegisterRepository.class),
                ctx.getBean(com.kaknnea.pos.repository.StoreRepository.class));
        Store storeA = fx.store("Ug A");
        managerA = fx.member("ugManagerA", storeA);
        owner = fx.user("ugOwner");
        unassigned = terminals.unbound();
        assigned = terminals.assignedTo(storeA.getId());
        bound = terminals.forStore(storeA.getId());
    }

    private MvcResult call(MockHttpServletRequestBuilder b, User who, String terminal, String... authorities) throws Exception {
        if (terminal != null) {
            b = b.header(StoreTerminals.HEADER, terminal);
        }
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, authorities))).andReturn();
    }

    @Test
    void anUnassignedDeviceIsRefused_insteadOfFallingBackToTheUsersStore() throws Exception {
        for (String path : new String[] {"/api/employees", "/api/products/pos-catalog", "/api/users"}) {
            MvcResult r = call(get(path), managerA, unassigned, BRANCH_MANAGER);
            assertEquals(403, r.getResponse().getStatus(), path);
            assertEquals("DEVICE_UNASSIGNED", JsonPath.read(r.getResponse().getContentAsString(), "$.code"), path);
        }
        // an id that matches no device is no better
        assertEquals(403, call(get("/api/employees"), managerA, "T-NO-SUCH-DEVICE", BRANCH_MANAGER).getResponse().getStatus());
    }

    @Test
    void anUnassignedDeviceMayStillAskAboutItselfAndBeSetUp() throws Exception {
        assertEquals(200, call(get("/api/auth/me"), managerA, unassigned, BRANCH_MANAGER).getResponse().getStatus());
        assertEquals(200, call(get("/api/devices/current"), managerA, unassigned, BRANCH_MANAGER).getResponse().getStatus());
        assertEquals(200, call(get("/api/devices"), managerA, unassigned, BRANCH_MANAGER).getResponse().getStatus());
        assertEquals(200, call(get("/api/registers"), managerA, unassigned, BRANCH_MANAGER).getResponse().getStatus());
        assertEquals(200, call(get("/api/users/me/stores"), managerA, unassigned, BRANCH_MANAGER).getResponse().getStatus());
    }

    @Test
    void aPlacedDevice_noDeviceAtAll_andTopManagementAreUnaffected() throws Exception {
        assertEquals(200, call(get("/api/employees"), managerA, assigned, BRANCH_MANAGER).getResponse().getStatus(), "assigned to a store");
        assertEquals(200, call(get("/api/employees"), managerA, bound, BRANCH_MANAGER).getResponse().getStatus(), "bound to a register");
        assertEquals(200, call(get("/api/employees"), managerA, null, BRANCH_MANAGER).getResponse().getStatus(), "no device (web panel)");
        assertEquals(200, call(get("/api/employees"), owner, unassigned, OWNER).getResponse().getStatus(), "Top Management's own phone");
    }
}
