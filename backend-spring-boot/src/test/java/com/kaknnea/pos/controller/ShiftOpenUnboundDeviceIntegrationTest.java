package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.domain.UserStore;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.repository.UserStoreRepository;
import jakarta.persistence.EntityManager;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * 12.1.b: a shift is never opened on a register the server picked. A device that is not bound to a register (an unknown terminal, or a
 * known one with no register) and names none gets 400 {@code DEVICE_NOT_REGISTERED} - not the store's only register, and no auto-created
 * "MAIN". A bound device opens on its own register; a caller with NO device that names a register of a store it may use keeps the
 * administrative path. Since Phase E a known device that belongs to no store is stopped earlier still, by the device gate (403
 * {@code DEVICE_UNASSIGNED}): it never reaches the shift service, so the same invariants hold - no shift, no register made up.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class ShiftOpenUnboundDeviceIntegrationTest {

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager em;
    @Autowired private UserRepository userRepository;
    @Autowired private UserStoreRepository userStoreRepository;
    @Autowired private DeviceRepository deviceRepository;
    @Autowired private RegisterRepository registerRepository;
    @Autowired private StoreRepository storeRepository;

    private StoreTerminals terminals;
    private Store storeWithOneRegister;
    private Store storeWithNoRegister;
    private Register onlyRegister;
    private User cashier;

    @BeforeEach
    void setUp() {
        terminals = new StoreTerminals(deviceRepository, registerRepository, storeRepository);
        storeWithOneRegister = newStore("Unbound one");
        storeWithNoRegister = newStore("Unbound none");
        onlyRegister = newRegister(storeWithOneRegister);
        cashier = newUser("unbound-cashier");
        grant(cashier, storeWithOneRegister);
        grant(cashier, storeWithNoRegister);
    }

    private Store newStore(String name) {
        Store s = new Store();
        s.setName(name + " " + UUID.randomUUID().toString().substring(0, 6));
        return storeRepository.saveAndFlush(s);
    }

    private Register newRegister(Store store) {
        Register r = new Register();
        r.setStore(store);
        r.setCode("UB-" + UUID.randomUUID().toString().substring(0, 8));
        r.setName("Unbound test register");
        return registerRepository.saveAndFlush(r);
    }

    private User newUser(String prefix) {
        User u = new User();
        u.setEmail(prefix + "-" + UUID.randomUUID().toString().substring(0, 8) + "@kaknnea.test");
        u.setPasswordHash("x");
        u.setFullName(prefix);
        u.setActive(true);
        return userRepository.saveAndFlush(u);
    }

    private void grant(User u, Store s) {
        UserStore us = new UserStore();
        us.setUser(u);
        us.setStore(s);
        us.setActive(true);
        userStoreRepository.saveAndFlush(us);
    }

    private RequestPostProcessor asCashier() {
        return user(cashier.getEmail()).authorities(new SimpleGrantedAuthority("PERM_SHIFTS_CURRENT_OPEN"));
    }

    private MvcResult open(String extraJson, String terminal) throws Exception {
        var b = post("/api/shifts/open").with(asCashier()).contentType(MediaType.APPLICATION_JSON)
                .content("{\"openingCash\":10" + extraJson + "}");
        if (terminal != null) {
            b = b.header(StoreTerminals.HEADER, terminal);
        }
        return mockMvc.perform(b).andReturn();
    }

    private int shifts() {
        em.flush();
        return ((Number) em.createNativeQuery("select count(*) from shifts where opened_by = ?1").setParameter(1, cashier.getId()).getSingleResult()).intValue();
    }

    private int registersIn(Store s) {
        em.flush();
        return ((Number) em.createNativeQuery("select count(*) from registers where store_id = ?1").setParameter(1, s.getId()).getSingleResult()).intValue();
    }

    private void assertUnassigned(MvcResult r) throws Exception {
        assertEquals(403, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals("DEVICE_UNASSIGNED", JsonPath.read(r.getResponse().getContentAsString(), "$.code"));
    }

    private void assertNotRegistered(MvcResult r) throws Exception {
        assertEquals(400, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals("DEVICE_NOT_REGISTERED", JsonPath.read(r.getResponse().getContentAsString(), "$.code"));
    }

    @Test
    void anUnboundDeviceDoesNotGetTheStoresOnlyRegister() throws Exception {
        assertUnassigned(open(",\"storeId\":" + storeWithOneRegister.getId(), terminals.unbound()));
        assertEquals(0, shifts());
    }

    @Test
    void aStoreWithNoRegisterIsNotGivenAMainRegister() throws Exception {
        assertUnassigned(open(",\"storeId\":" + storeWithNoRegister.getId(), terminals.unbound()));
        assertEquals(0, registersIn(storeWithNoRegister), "no MAIN register was created");
        assertEquals(0, shifts());
    }

    @Test
    void aSessionWithNoTerminalAtAllIsTheSame() throws Exception {
        assertNotRegistered(open(",\"storeId\":" + storeWithOneRegister.getId(), null));
        assertEquals(0, shifts());
    }

    @Test
    void aBoundDeviceOpensOnItsOwnRegister() throws Exception {
        String terminal = terminals.forStore(storeWithOneRegister.getId());
        MvcResult r = open("", terminal);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(storeWithOneRegister.getId().intValue(), (Integer) JsonPath.read(r.getResponse().getContentAsString(), "$.storeId"));
        assertEquals(1, shifts());
    }

    @Test
    void namingARegisterOfAStoreTheCallerMayUseStaysTheAdministrativePath() throws Exception {
        // from a device that belongs to no store, not any more (the device gate)
        assertUnassigned(open(",\"registerId\":" + onlyRegister.getId(), terminals.unbound()));
        assertEquals(0, shifts());
        // with no device at all (the administrative path), still
        MvcResult r = open(",\"registerId\":" + onlyRegister.getId(), null);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(onlyRegister.getId().intValue(), (Integer) JsonPath.read(r.getResponse().getContentAsString(), "$.registerId"));
    }
}
