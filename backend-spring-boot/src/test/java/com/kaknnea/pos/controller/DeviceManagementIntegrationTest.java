package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Device;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.UserRepository;
import java.math.BigDecimal;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.annotation.Transactional;

/**
 * Device management: list, rename and terminate. A device belongs to a store through its register, so a branch manager sees and
 * manages only the devices bound to their own store; top management (SYSTEM_GLOBAL_ACCESS) manages every device, including the
 * ones bound to no register (a waiter phone, a kitchen screen). A terminated device is refused everywhere it could come back from.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class DeviceManagementIntegrationTest {

    private static final String[] BRANCH_MANAGER = {"ROLE_MANAGER", "PERM_SHIFTS_REGISTERS_VIEW", "PERM_SHIFTS_REGISTERS_MANAGE",
            "PERM_SHIFTS_REGISTERS_BIND_DEVICE", "PERM_DEVICE_TERMINATE"};
    private static final String[] OWNER = {"ROLE_OWNER", "PERM_SYSTEM_GLOBAL_ACCESS", "PERM_SHIFTS_REGISTERS_VIEW", "PERM_SHIFTS_REGISTERS_MANAGE",
            "PERM_SHIFTS_REGISTERS_BIND_DEVICE", "PERM_DEVICE_TERMINATE", "PERM_DEVICE_TERMINATE_ALL"};
    private static final String[] VIEW_ONLY = {"ROLE_CASHIER", "PERM_SHIFTS_REGISTERS_VIEW"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private DeviceRepository devices;
    @Autowired private ShiftRepository shifts;

    private Phase1Fixtures fx;
    private StoreTerminals terminals;
    private Store storeA;
    private Store storeB;
    private User managerA;
    private User owner;
    private String deviceA;
    private String deviceB;
    private String satellite;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        terminals = new StoreTerminals(devices, ctx.getBean(com.kaknnea.pos.repository.RegisterRepository.class),
                ctx.getBean(com.kaknnea.pos.repository.StoreRepository.class));
        storeA = fx.store("Dm A");
        storeB = fx.store("Dm B");
        managerA = fx.member("dmManagerA", storeA);
        owner = fx.user("dmOwner");
        deviceA = terminals.forStore(storeA.getId());
        deviceB = terminals.forStore(storeB.getId());
        satellite = terminals.unbound(); // a waiter phone / kitchen screen: signed in, bound to no register, so to no store
    }

    // ── helpers ─────────────────────────────────────────────────────────

    private MvcResult call(MockHttpServletRequestBuilder b, User who, String terminalHeader, String... authorities) throws Exception {
        if (terminalHeader != null) {
            b = b.header(StoreTerminals.HEADER, terminalHeader);
        }
        return mockMvc.perform(b.with(Phase1Fixtures.as(who, authorities))).andReturn();
    }

    private long idOf(String terminalId) {
        return devices.findByTerminalId(terminalId).orElseThrow().getId();
    }

    private int status(MvcResult r) {
        return r.getResponse().getStatus();
    }

    private List<String> listed(MvcResult r) throws Exception {
        assertEquals(200, status(r), r.getResponse().getContentAsString());
        return JsonPath.read(r.getResponse().getContentAsString(), "$[*].terminalId");
    }

    private void mode(String value) {
        jdbc.update("update system_settings set setting_value = ? where setting_key = 'security.enforcement_mode'", value);
    }

    private MockHttpServletRequestBuilder rename(String terminalId, String name) {
        return put("/api/devices/{id}/name", idOf(terminalId)).contentType(MediaType.APPLICATION_JSON).content("{\"name\":\"" + name + "\"}");
    }

    // ── terminate ───────────────────────────────────────────────────────

    @Test
    void aBranchManagerCannotTerminateAnotherBranchesDevice() throws Exception {
        for (String m : new String[] {"ENFORCE", "AUDIT"}) {
            mode(m);
            assertEquals(403, status(call(post("/api/devices/{id}/terminate", idOf(deviceB)), managerA, null, BRANCH_MANAGER)), m);
            // on a register of their own store too: the device they are on does not widen what they may manage
            assertEquals(403, status(call(post("/api/devices/{id}/terminate", idOf(deviceB)), managerA, deviceA, BRANCH_MANAGER)), m);
        }
        Device b = devices.findByTerminalId(deviceB).orElseThrow();
        assertTrue(b.isActive(), "a refused terminate changes nothing");
        assertNotNull(b.getRegister(), "...and keeps the register bound");
    }

    @Test
    void aDeviceBoundToNoStoreIsNotABranchManagersToTerminate_butTopManagementCan() throws Exception {
        assertEquals(403, status(call(post("/api/devices/{id}/terminate", idOf(satellite)), managerA, null, BRANCH_MANAGER)));
        assertTrue(devices.findByTerminalId(satellite).orElseThrow().isActive());

        MvcResult done = call(post("/api/devices/{id}/terminate", idOf(satellite)), owner, null, OWNER);
        assertEquals(200, status(done), done.getResponse().getContentAsString());
        assertFalse(devices.findByTerminalId(satellite).orElseThrow().isActive());
    }

    @Test
    void aBranchManagerTerminatesTheirOwnBranchesDevice_andItsRegisterIsFreed() throws Exception {
        MvcResult done = call(post("/api/devices/{id}/terminate", idOf(deviceA)), managerA, null, BRANCH_MANAGER);
        assertEquals(200, status(done), done.getResponse().getContentAsString());
        assertEquals("TERMINATED", JsonPath.read(done.getResponse().getContentAsString(), "$.status"));
        assertEquals(false, JsonPath.read(done.getResponse().getContentAsString(), "$.active"));

        Device a = devices.findByTerminalId(deviceA).orElseThrow();
        assertFalse(a.isActive());
        assertNull(a.getRegister(), "the register is free for another device");

        // it remembers its store: the branch keeps seeing it - terminated - and may repeat the call harmlessly
        assertEquals(storeA.getId(), a.getStore().getId());
        MvcResult mine = call(get("/api/devices"), managerA, null, BRANCH_MANAGER);
        assertTrue(listed(mine).contains(deviceA));
        assertEquals(List.of("TERMINATED"), JsonPath.read(mine.getResponse().getContentAsString(), "$[?(@.terminalId=='" + deviceA + "')].status"));
        assertEquals(200, status(call(post("/api/devices/{id}/terminate", idOf(deviceA)), managerA, null, BRANCH_MANAGER)));
        // another branch does not
        User managerB = fx.member("dmManagerB", storeB);
        assertFalse(listed(call(get("/api/devices"), managerB, null, BRANCH_MANAGER)).contains(deviceA));
    }

    // ── emergency terminate: an open shift does not stop it ─────────────

    @Test
    void aLostDeviceIsTerminatedMidShift_itIsLockedOutAtOnce_andTheShiftStaysOpen() throws Exception {
        Device a = devices.findByTerminalId(deviceA).orElseThrow();
        long registerOfDeviceA = a.getRegister().getId();
        Shift shift = new Shift();
        shift.setOpenedBy(managerA);
        shift.setStore(storeA);
        shift.setRegister(a.getRegister());
        shift.setOpeningCash(new BigDecimal("100"));
        shift.setStatus("OPEN");
        long shiftId = shifts.saveAndFlush(shift).getId();

        MvcResult done = call(post("/api/devices/{id}/terminate", a.getId()), managerA, null, BRANCH_MANAGER);
        assertEquals(200, status(done), done.getResponse().getContentAsString());

        Device after = devices.findByTerminalId(deviceA).orElseThrow();
        assertFalse(after.isActive());
        assertNull(after.getRegister(), "detached");
        assertEquals("OPEN", shifts.findById(shiftId).orElseThrow().getStatus(), "the shift is left for a manager to reconcile");
        // locked out on the very next request
        assertEquals(401, status(call(get("/api/devices/current"), managerA, deviceA, BRANCH_MANAGER)));

        // The orphaned shift cannot be hijacked: a replacement device cannot be bound to that register while the shift is active ...
        long registerId = registerOfDeviceA;
        String replacement = terminals.unbound();
        MockHttpServletRequestBuilder bind = put("/api/devices/{id}/register", idOf(replacement)).contentType(MediaType.APPLICATION_JSON)
                .content("{\"registerId\":" + registerId + "}");
        MvcResult refused = call(bind, owner, null, OWNER);
        assertEquals(400, status(refused));
        assertTrue(refused.getResponse().getContentAsString().contains("active shift"), refused.getResponse().getContentAsString());
        assertNull(devices.findByTerminalId(replacement).orElseThrow().getRegister());

        // ... and can once a manager has closed it
        Shift orphan = shifts.findById(shiftId).orElseThrow();
        orphan.setStatus("CLOSED");
        shifts.saveAndFlush(orphan);
        MvcResult bound = call(bind, owner, null, OWNER);
        assertEquals(200, status(bound), bound.getResponse().getContentAsString());
        assertEquals(registerId, devices.findByTerminalId(replacement).orElseThrow().getRegister().getId());
    }

    // ── reinstate ───────────────────────────────────────────────────────

    @Test
    void onlyTopManagementReinstates_andTheDeviceComesBackUnboundWithItsStoreKept() throws Exception {
        PasswordEncoder encoder = ctx.getBean(PasswordEncoder.class);
        User cashier = fx.member("dmCashier2", storeA);
        cashier.setPasswordHash(encoder.encode("Password123!"));
        ctx.getBean(UserRepository.class).saveAndFlush(cashier);
        String login = "{\"email\":\"%s\",\"password\":\"Password123!\",\"terminalId\":\"%s\"}";

        assertEquals(200, status(call(post("/api/devices/{id}/terminate", idOf(deviceA)), managerA, null, BRANCH_MANAGER)));
        assertEquals(401, status(call(get("/api/devices/current"), managerA, deviceA, BRANCH_MANAGER)));

        // a branch manager - even of the device's own store - cannot undo it
        assertEquals(403, status(call(post("/api/devices/{id}/reinstate", idOf(deviceA)), managerA, null, BRANCH_MANAGER)));
        assertFalse(devices.findByTerminalId(deviceA).orElseThrow().isActive());

        MvcResult done = call(post("/api/devices/{id}/reinstate", idOf(deviceA)), owner, null, OWNER);
        assertEquals(200, status(done), done.getResponse().getContentAsString());
        assertEquals("ACTIVE", JsonPath.read(done.getResponse().getContentAsString(), "$.status"));
        Device back = devices.findByTerminalId(deviceA).orElseThrow();
        assertTrue(back.isActive());
        assertNull(back.getRegister(), "a manager binds a register again");
        assertEquals(storeA.getId(), back.getStore().getId());

        // it is accepted again: requests pass the filter and it can sign in
        assertEquals(200, status(call(get("/api/devices/current"), managerA, deviceA, BRANCH_MANAGER)));
        assertEquals(200, status(mockMvc.perform(post("/api/auth/login").contentType(MediaType.APPLICATION_JSON)
                .content(login.formatted(cashier.getEmail(), deviceA))).andReturn()));
        // reinstating again is harmless
        assertEquals(200, status(call(post("/api/devices/{id}/reinstate", idOf(deviceA)), owner, null, OWNER)));
    }

    // ── a store for a device that holds no register ─────────────────────

    @Test
    void topManagementPutsAWaiterPhoneInAStore_thenThatStoresManagerSeesAndManagesItAndAnotherDoesNot() throws Exception {
        User managerB = fx.member("dmManagerB2", storeB);
        MvcResult done = call(put("/api/devices/{id}/store", idOf(satellite)).contentType(MediaType.APPLICATION_JSON)
                .content("{\"storeId\":" + storeA.getId() + "}"), owner, null, OWNER);
        assertEquals(200, status(done), done.getResponse().getContentAsString());
        assertEquals(storeA.getId().intValue(), (Integer) JsonPath.read(done.getResponse().getContentAsString(), "$.storeId"));

        assertTrue(listed(call(get("/api/devices"), managerA, null, BRANCH_MANAGER)).contains(satellite));
        assertFalse(listed(call(get("/api/devices"), managerB, null, BRANCH_MANAGER)).contains(satellite));
        assertEquals(200, status(call(rename(satellite, "Terrace phone"), managerA, null, BRANCH_MANAGER)));
        assertEquals(403, status(call(rename(satellite, "Hijacked"), managerB, null, BRANCH_MANAGER)));
        assertEquals(403, status(call(post("/api/devices/{id}/terminate", idOf(satellite)), managerB, null, BRANCH_MANAGER)));
        assertEquals(200, status(call(post("/api/devices/{id}/terminate", idOf(satellite)), managerA, null, BRANCH_MANAGER)));

        // the owner's store filter finds it too
        List<String> inA = listed(call(get("/api/devices").param("storeId", String.valueOf(storeA.getId())), owner, null, OWNER));
        assertTrue(inA.contains(satellite) && inA.contains(deviceA) && !inA.contains(deviceB));
    }

    @Test
    void aBranchManagerCannotAssignAStore_andARegisterDeviceKeepsItsRegistersStore() throws Exception {
        String toA = "{\"storeId\":" + storeA.getId() + "}";
        assertEquals(403, status(call(put("/api/devices/{id}/store", idOf(satellite)).contentType(MediaType.APPLICATION_JSON).content(toA),
                managerA, null, BRANCH_MANAGER)));
        assertNull(devices.findByTerminalId(satellite).orElseThrow().getStore());

        // deviceB holds a register of store B: its store follows the register
        assertEquals(400, status(call(put("/api/devices/{id}/store", idOf(deviceB)).contentType(MediaType.APPLICATION_JSON).content(toA),
                owner, null, OWNER)));
        int unknown = status(call(put("/api/devices/{id}/store", idOf(satellite)).contentType(MediaType.APPLICATION_JSON)
                .content("{\"storeId\":999999999}"), owner, null, OWNER));
        assertTrue(unknown >= 400 && unknown < 500, "an unknown store is refused: " + unknown);
    }

    @Test
    void terminatingNeedsThePermission_andTheDeviceYouAreOnCannotBeTerminated() throws Exception {
        assertEquals(403, status(call(post("/api/devices/{id}/terminate", idOf(deviceA)), managerA, null, VIEW_ONLY)));
        assertTrue(devices.findByTerminalId(deviceA).orElseThrow().isActive());

        // an owner signed in on a device cannot lock themselves out of it
        assertEquals(400, status(call(post("/api/devices/{id}/terminate", idOf(satellite)), owner, satellite, OWNER)));
        assertTrue(devices.findByTerminalId(satellite).orElseThrow().isActive());
    }

    // ── a terminated device is refused ──────────────────────────────────

    @Test
    void aTerminatedDeviceIsRefusedOnEveryRequest_andCannotSignInAgain() throws Exception {
        PasswordEncoder encoder = ctx.getBean(PasswordEncoder.class);
        User cashier = fx.member("dmCashier", storeA);
        cashier.setPasswordHash(encoder.encode("Password123!"));
        ctx.getBean(UserRepository.class).saveAndFlush(cashier);
        String login = "{\"email\":\"%s\",\"password\":\"Password123!\",\"terminalId\":\"%s\"}";

        // control: before the termination this device signs in and is known
        assertEquals(200, status(mockMvc.perform(post("/api/auth/login").contentType(MediaType.APPLICATION_JSON)
                .content(login.formatted(cashier.getEmail(), satellite))).andReturn()));
        assertEquals(200, status(call(get("/api/devices/current"), managerA, satellite, BRANCH_MANAGER)));

        assertEquals(200, status(call(post("/api/devices/{id}/terminate", idOf(satellite)), owner, null, OWNER)));

        // every later request from it: 401 DEVICE_TERMINATED, so the app drops its session
        MvcResult refused = call(get("/api/devices/current"), managerA, satellite, BRANCH_MANAGER);
        assertEquals(401, status(refused));
        assertTrue(refused.getResponse().getContentAsString().contains("DEVICE_TERMINATED"), refused.getResponse().getContentAsString());
        // ...and signing in does not switch it back on
        MvcResult again = mockMvc.perform(post("/api/auth/login").contentType(MediaType.APPLICATION_JSON)
                .content(login.formatted(cashier.getEmail(), satellite))).andReturn();
        assertEquals(400, status(again));
        assertTrue(again.getResponse().getContentAsString().contains("terminated"), again.getResponse().getContentAsString());
        assertFalse(devices.findByTerminalId(satellite).orElseThrow().isActive());
    }

    // ── list ────────────────────────────────────────────────────────────

    @Test
    void aBranchManagerSeesOnlyTheirOwnBranchesDevices_topManagementSeesAll() throws Exception {
        List<String> mine = listed(call(get("/api/devices"), managerA, null, BRANCH_MANAGER));
        assertTrue(mine.contains(deviceA));
        assertFalse(mine.contains(deviceB), "another branch's device");
        assertFalse(mine.contains(satellite), "a device bound to no store belongs to nobody's branch");

        List<String> everything = listed(call(get("/api/devices"), owner, null, OWNER));
        assertTrue(everything.containsAll(List.of(deviceA, deviceB, satellite)));

        // the owner narrows to one store: only the devices bound there
        List<String> onlyB = listed(call(get("/api/devices").param("storeId", String.valueOf(storeB.getId())), owner, null, OWNER));
        assertTrue(onlyB.contains(deviceB));
        assertFalse(onlyB.contains(deviceA) || onlyB.contains(satellite));
    }

    @Test
    void aBranchManagerCannotListAnotherBranchesDevices() throws Exception {
        for (String m : new String[] {"ENFORCE", "AUDIT"}) {
            mode(m);
            assertEquals(403, status(call(get("/api/devices").param("storeId", String.valueOf(storeB.getId())), managerA, null, BRANCH_MANAGER)), m);
        }
        assertEquals(200, status(call(get("/api/devices").param("storeId", String.valueOf(storeA.getId())), managerA, null, BRANCH_MANAGER)));
    }

    @Test
    void theListSaysWhichDevicesAreTerminated() throws Exception {
        call(post("/api/devices/{id}/terminate", idOf(deviceA)), owner, null, OWNER);
        MvcResult r = call(get("/api/devices"), owner, null, OWNER);
        List<String> statuses = JsonPath.read(r.getResponse().getContentAsString(), "$[?(@.terminalId=='" + deviceA + "')].status");
        assertEquals(List.of("TERMINATED"), statuses);
    }

    // ── rename ──────────────────────────────────────────────────────────

    @Test
    void aBranchManagerRenamesTheirOwnBranchesDevice_notAnotherBranchesOrAnUnboundOne() throws Exception {
        MvcResult done = call(rename(deviceA, "Front counter"), managerA, null, BRANCH_MANAGER);
        assertEquals(200, status(done), done.getResponse().getContentAsString());
        assertEquals("Front counter", devices.findByTerminalId(deviceA).orElseThrow().getName());

        assertEquals(403, status(call(rename(deviceB, "Hijacked"), managerA, null, BRANCH_MANAGER)));
        assertEquals(403, status(call(rename(satellite, "Hijacked"), managerA, null, BRANCH_MANAGER)));
        assertEquals("Test terminal", devices.findByTerminalId(deviceB).orElseThrow().getName());

        assertEquals(200, status(call(rename(satellite, "Terrace phone"), owner, null, OWNER)));
        assertEquals("Terrace phone", devices.findByTerminalId(satellite).orElseThrow().getName());
    }

    @Test
    void aDeviceNameCannotBeBlank_andNeedsTheRegistersPermission() throws Exception {
        assertEquals(400, status(call(rename(deviceA, "   "), managerA, null, BRANCH_MANAGER)));
        assertEquals(403, status(call(rename(deviceA, "Nope"), managerA, null, VIEW_ONLY)));
    }

    // ── binding a device to a register: the caller's store ──────────────

    private Register registerIn(Store store) {
        Register r = new Register();
        r.setStore(store);
        r.setCode("DM-" + UUID.randomUUID().toString().substring(0, 8));
        r.setName("Dm free register");
        return ctx.getBean(com.kaknnea.pos.repository.RegisterRepository.class).saveAndFlush(r);
    }

    private MockHttpServletRequestBuilder bindTo(String terminalId, long registerId, boolean allowStoreChange) {
        return put("/api/devices/{id}/register", idOf(terminalId)).contentType(MediaType.APPLICATION_JSON)
                .content("{\"registerId\":" + registerId + ",\"allowStoreChange\":" + allowStoreChange + "}");
    }

    @Test
    void aBranchManagerCannotBindADeviceToAnotherBranchesRegister() throws Exception {
        Register registerOfB = registerIn(storeB);
        for (String m : new String[] {"ENFORCE", "AUDIT"}) {
            mode(m);
            assertEquals(403, status(call(bindTo(satellite, registerOfB.getId(), false), managerA, null, BRANCH_MANAGER)), m);
            // a device of their own store does not make it theirs to move there either
            assertEquals(403, status(call(bindTo(deviceA, registerOfB.getId(), true), managerA, null, BRANCH_MANAGER)), m);
        }
        assertNull(devices.findByTerminalId(satellite).orElseThrow().getRegister());
        assertEquals(storeA.getId(), devices.findByTerminalId(deviceA).orElseThrow().getRegister().getStore().getId());
        // ids that do not exist are no more informative to them than ones they may not touch
        assertEquals(403, status(call(put("/api/devices/{id}/register", 999999999L).contentType(MediaType.APPLICATION_JSON)
                .content("{\"registerId\":" + registerOfB.getId() + "}"), managerA, null, BRANCH_MANAGER)));
        assertEquals(403, status(call(bindTo(satellite, 999999999L, false), managerA, null, BRANCH_MANAGER)));
    }

    @Test
    void aBranchManagerBindsANewDeviceToTheirOwnBranchesRegister() throws Exception {
        Register own = registerIn(storeA);
        MvcResult done = call(bindTo(satellite, own.getId(), false), managerA, null, BRANCH_MANAGER);
        assertEquals(200, status(done), done.getResponse().getContentAsString());
        assertEquals(own.getId(), devices.findByTerminalId(satellite).orElseThrow().getRegister().getId());
        assertEquals(storeA.getId().intValue(), (Integer) JsonPath.read(done.getResponse().getContentAsString(), "$.storeId"));
    }

    @Test
    void aBranchManagerCannotTakeAnotherBranchesDevice_evenToTheirOwnRegister() throws Exception {
        Register own = registerIn(storeA);
        // deviceB is a terminal of store B; moving it needs allowStoreChange, which is no substitute for access to store B
        assertEquals(403, status(call(bindTo(deviceB, own.getId(), true), managerA, null, BRANCH_MANAGER)));
        assertEquals(storeB.getId(), devices.findByTerminalId(deviceB).orElseThrow().getRegister().getStore().getId());

        // the same for a waiter phone top management put in store B
        String phoneOfB = terminals.assignedTo(storeB.getId());
        assertEquals(403, status(call(bindTo(phoneOfB, own.getId(), true), managerA, null, BRANCH_MANAGER)));
        assertNull(devices.findByTerminalId(phoneOfB).orElseThrow().getRegister());
    }

    @Test
    void topManagementBindsAnyDeviceToAnyRegister_andMovesATerminalBetweenStores() throws Exception {
        Register registerOfB = registerIn(storeB);
        MvcResult bound = call(bindTo(satellite, registerOfB.getId(), false), owner, null, OWNER);
        assertEquals(200, status(bound), bound.getResponse().getContentAsString());
        assertEquals(registerOfB.getId(), devices.findByTerminalId(satellite).orElseThrow().getRegister().getId());

        Register anotherOfB = registerIn(storeB);
        MvcResult moved = call(bindTo(deviceA, anotherOfB.getId(), true), owner, null, OWNER);
        assertEquals(200, status(moved), moved.getResponse().getContentAsString());
        assertEquals(storeB.getId(), devices.findByTerminalId(deviceA).orElseThrow().getRegister().getStore().getId());
    }

    @Test
    void aBranchManagerUnbindsTheirOwnBranchesDevice_notAnotherBranchesNorOneOfNoStore() throws Exception {
        assertEquals(403, status(call(delete("/api/devices/{id}/register", idOf(deviceB)), managerA, null, BRANCH_MANAGER)));
        assertEquals(403, status(call(delete("/api/devices/{id}/register", idOf(satellite)), managerA, null, BRANCH_MANAGER)));
        assertNotNull(devices.findByTerminalId(deviceB).orElseThrow().getRegister(), "another branch's terminal stays bound");

        assertEquals(200, status(call(delete("/api/devices/{id}/register", idOf(deviceA)), managerA, null, BRANCH_MANAGER)));
        assertNull(devices.findByTerminalId(deviceA).orElseThrow().getRegister());

        assertEquals(200, status(call(delete("/api/devices/{id}/register", idOf(deviceB)), owner, null, OWNER)));
        assertNull(devices.findByTerminalId(deviceB).orElseThrow().getRegister());
    }
}
