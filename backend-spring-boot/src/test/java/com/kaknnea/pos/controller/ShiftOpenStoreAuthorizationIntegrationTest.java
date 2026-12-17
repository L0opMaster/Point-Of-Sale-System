package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.doReturn;
import static org.mockito.Mockito.reset;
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
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.mock.mockito.SpyBean;
import org.springframework.http.MediaType;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * P2C-3C: opening a shift never guesses a store.
 * <ul>
 *   <li>bound POS device: the register it is bound to (and that register's store) - unchanged, no membership needed;</li>
 *   <li>unbound caller naming a store, or a register (whose store is resolved server-side): needs an ACTIVE membership
 *       for that store; an unknown register and a register of a store the caller may not use look the same;</li>
 *   <li>naming neither: 400 when several stores exist (no "first store"); a single-store deployment is refused too, because the
 *       register is never guessed (12.1.b: DEVICE_NOT_REGISTERED).</li>
 * </ul>
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class ShiftOpenStoreAuthorizationIntegrationTest {

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager em;
    @Autowired private UserRepository userRepository;
    @Autowired private UserStoreRepository userStoreRepository;
    @Autowired private DeviceRepository deviceRepository;
    @Autowired private RegisterRepository registerRepository;
    @SpyBean private StoreRepository storeRepository;

    private StoreTerminals terminals;
    private Store storeA;
    private Store storeB;
    private Register registerA;
    private Register registerB;
    private User member;

    @BeforeEach
    void setUp() {
        terminals = new StoreTerminals(deviceRepository, registerRepository, storeRepository);
        storeA = newStore("Shift A");
        storeB = newStore("Shift B");
        registerA = newRegister(storeA);
        registerB = newRegister(storeB);
        member = newUser("shiftmember");
        grant(member, storeA);
    }

    @AfterEach
    void tearDown() {
        reset(storeRepository);
    }

    // ── fixtures ────────────────────────────────────────────────────────

    private Store newStore(String name) {
        Store s = new Store();
        s.setName(name + " " + UUID.randomUUID().toString().substring(0, 6));
        return storeRepository.saveAndFlush(s);
    }

    private Register newRegister(Store store) {
        Register r = new Register();
        r.setStore(store);
        r.setCode("SH-" + UUID.randomUUID().toString().substring(0, 8));
        r.setName("Shift test register");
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

    private static RequestPostProcessor cashier(User u) {
        return user(u.getEmail()).authorities(new SimpleGrantedAuthority("ROLE_CASHIER"), new SimpleGrantedAuthority("PERM_POS_SALE"), new SimpleGrantedAuthority("PERM_PAYMENT_PROCESS"), new SimpleGrantedAuthority("PERM_SHIFT_OPEN"), new SimpleGrantedAuthority("PERM_SHIFT_CLOSE"), new SimpleGrantedAuthority("PERM_CASH_EVENT"));
    }

    private MvcResult open(RequestPostProcessor who, String extraJson, String terminal) throws Exception {
        var b = post("/api/shifts/open").with(who).contentType(MediaType.APPLICATION_JSON)
                .content("{\"openingCash\":10" + extraJson + "}");
        if (terminal != null) {
            b = b.header(StoreTerminals.HEADER, terminal);
        }
        return mockMvc.perform(b).andReturn();
    }

    private int shiftsOpenedBy(User u) {
        em.flush();
        return ((Number) em.createNativeQuery("select count(*) from shifts where opened_by = ?1")
                .setParameter(1, u.getId()).getSingleResult()).intValue();
    }

    private static long storeOf(MvcResult r) throws Exception {
        return ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.storeId")).longValue();
    }

    // ── unbound caller (Mobile) ─────────────────────────────────────────

    @Test
    void aMemberOpensAShiftInTheirStore_namingTheStoreAndTheRegister_butNeverTheStoreAlone() throws Exception {
        MvcResult r = open(cashier(member), ",\"storeId\":" + storeA.getId() + ",\"registerId\":" + registerA.getId(), null);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(storeA.getId().longValue(), storeOf(r));
        // 12.1.b: a store alone picks no register - the device is not bound to one
        MvcResult alone = open(cashier(member), ",\"storeId\":" + storeA.getId(), null);
        assertEquals(400, alone.getResponse().getStatus());
        assertEquals("DEVICE_NOT_REGISTERED", JsonPath.read(alone.getResponse().getContentAsString(), "$.code"));
    }

    @Test
    void aMemberOpensAShiftOnTheirRegister_whoseStoreIsResolvedByTheServer() throws Exception {
        MvcResult r = open(cashier(member), ",\"registerId\":" + registerA.getId(), null);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(storeA.getId().longValue(), storeOf(r));
        assertEquals(registerA.getId().longValue(), ((Number) JsonPath.read(r.getResponse().getContentAsString(), "$.registerId")).longValue());
    }

    @Test
    void aMemberCannotOpenAShiftInAStoreTheyWereNotGranted() throws Exception {
        MvcResult r = open(cashier(member), ",\"storeId\":" + storeB.getId() + ",\"registerId\":" + registerB.getId(), null);
        assertEquals(403, r.getResponse().getStatus());
        assertEquals(0, shiftsOpenedBy(member));
    }

    @Test
    void aMemberCannotOpenAShiftOnARegisterOfAnotherStore_andAnUnknownRegisterLooksTheSame() throws Exception {
        MvcResult other = open(cashier(member), ",\"registerId\":" + registerB.getId(), null);
        MvcResult unknown = open(cashier(member), ",\"registerId\":999999999", null);
        assertEquals(403, other.getResponse().getStatus());
        assertEquals(403, unknown.getResponse().getStatus());
        assertEquals(other.getResponse().getContentAsString(), unknown.getResponse().getContentAsString(),
                "nothing that tells a real register of another store from one that does not exist");
        assertEquals(0, shiftsOpenedBy(member));
    }

    @Test
    void aStoreAndARegisterThatDisagreeAreRefused_evenForAMemberOfBoth() throws Exception {
        grant(member, storeB);
        MvcResult r = open(cashier(member), ",\"storeId\":" + storeA.getId() + ",\"registerId\":" + registerB.getId(), null);
        assertEquals(400, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(0, shiftsOpenedBy(member));
    }

    @Test
    void aRevokedMembershipCannotOpenAShift() throws Exception {
        UserStore us = userStoreRepository.findByUserIdAndStoreId(member.getId(), storeA.getId()).orElseThrow();
        us.setActive(false);
        userStoreRepository.saveAndFlush(us);
        assertEquals(403, open(cashier(member), ",\"storeId\":" + storeA.getId() + ",\"registerId\":" + registerA.getId(), null).getResponse().getStatus());
        assertEquals(403, open(cashier(member), ",\"registerId\":" + registerA.getId(), null).getResponse().getStatus());
        assertEquals(0, shiftsOpenedBy(member));
    }

    @Test
    void aRoleIsNotAMembership() throws Exception {
        // a manager's role names no store: without a membership they open nothing
        User manager = newUser("shiftmanager");
        RequestPostProcessor managerCaller = user(manager.getEmail()).authorities(
                new SimpleGrantedAuthority("ROLE_MANAGER"), new SimpleGrantedAuthority("PERM_SHIFT_MANAGE"), new SimpleGrantedAuthority("PERM_POS_SALE"), new SimpleGrantedAuthority("PERM_PAYMENT_PROCESS"), new SimpleGrantedAuthority("PERM_SHIFT_OPEN"), new SimpleGrantedAuthority("PERM_SHIFT_CLOSE"), new SimpleGrantedAuthority("PERM_CASH_EVENT"));
        assertEquals(403, open(managerCaller, ",\"storeId\":" + storeA.getId() + ",\"registerId\":" + registerA.getId(), null).getResponse().getStatus());
        assertEquals(403, open(managerCaller, ",\"registerId\":" + registerA.getId(), null).getResponse().getStatus());
        assertEquals(0, shiftsOpenedBy(manager));
    }

    @Test
    void topManagementOpensAShiftInAnyStoreWithoutMembership() throws Exception {
        // the OWNER role holds SYSTEM_GLOBAL_ACCESS: Top Management works in every store, no user_stores row needed
        User owner = newUser("shiftowner");
        RequestPostProcessor ownerCaller = user(owner.getEmail()).authorities(
                new SimpleGrantedAuthority("ROLE_OWNER"), new SimpleGrantedAuthority("PERM_SHIFT_MANAGE"), new SimpleGrantedAuthority("PERM_POS_SALE"), new SimpleGrantedAuthority("PERM_PAYMENT_PROCESS"), new SimpleGrantedAuthority("PERM_SHIFT_OPEN"), new SimpleGrantedAuthority("PERM_SHIFT_CLOSE"), new SimpleGrantedAuthority("PERM_CASH_EVENT"));
        MvcResult r = open(ownerCaller, ",\"storeId\":" + storeA.getId() + ",\"registerId\":" + registerA.getId(), null);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(1, shiftsOpenedBy(owner));
    }

    // ── no first-store guessing ─────────────────────────────────────────

    @Test
    void withSeveralStoresAndNoneNamed_itIsA400_neverTheFirstStore() throws Exception {
        MvcResult r = open(cashier(member), "", null);
        assertEquals(400, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(0, shiftsOpenedBy(member));
    }

    @Test
    void aSingleStoreDeploymentNoLongerOpensWithoutARegister() throws Exception {
        // 12.1.b: the store is unambiguous, but the register is not guessed (no "only register", no auto-created MAIN)
        User legacy = newUser("legacy");
        doReturn(List.of(storeA)).when(storeRepository).findAll();
        MvcResult r = open(cashier(legacy), "", null);
        assertEquals(400, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals("DEVICE_NOT_REGISTERED", JsonPath.read(r.getResponse().getContentAsString(), "$.code"));
        assertEquals(0, shiftsOpenedBy(legacy));
    }

    @Test
    void theSingleStoreCompatibilityDoesNotAuthorizeNamingAStore() throws Exception {
        User legacy = newUser("legacy");
        doReturn(List.of(storeA)).when(storeRepository).findAll();
        // naming the store is an authorization request like any other: it needs the membership
        assertEquals(403, open(cashier(legacy), ",\"registerId\":" + registerA.getId(), null).getResponse().getStatus());
        assertEquals(0, shiftsOpenedBy(legacy));
    }

    // ── bound POS device: unchanged ─────────────────────────────────────

    @Test
    void aBoundDeviceOpensOnItsRegisterWithoutAnyMembership_andNeedsNoStoreInTheBody() throws Exception {
        User cashier = newUser("poscashier");
        String terminalA = terminals.forStore(storeA.getId());
        MvcResult r = open(cashier(cashier), "", terminalA);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        assertEquals(storeA.getId().longValue(), storeOf(r));
    }

    @Test
    void aBoundDeviceCannotBeSteeredToAnotherStoreOrRegister_evenByAMemberOfIt() throws Exception {
        grant(member, storeB);
        String terminalA = terminals.forStore(storeA.getId());
        assertTrue(open(cashier(member), ",\"storeId\":" + storeB.getId(), terminalA).getResponse().getStatus() >= 400);
        assertTrue(open(cashier(member), ",\"registerId\":" + registerB.getId(), terminalA).getResponse().getStatus() >= 400);
        assertEquals(0, shiftsOpenedBy(member));
    }
}
