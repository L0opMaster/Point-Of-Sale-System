package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.RoleRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UserRepository;
import java.util.Arrays;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * Shifts &amp; Cash through the real security chain and database: the manager's credentials (variance approval, force close) are checked against the
 * PERMISSION, not against the role's name; the cash event TYPE decides which cash right is needed; the Register's shared reads accept the Register
 * permissions; the report scoping, the registers and the devices follow the new permissions with the legacy ones as fallback.
 */
@SpringBootTest
@ExtendWith(SeededUsersStoreAccess.class)
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class ShiftPermissionsIntegrationTest {

    private static final String PASSWORD = "Password123!";
    private static final long MISSING = 987654321L;

    @Autowired private MockMvc mockMvc;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private UserRepository userRepository;
    @Autowired private RoleRepository roleRepository;
    @Autowired private StoreRepository storeRepository;
    @Autowired private PasswordEncoder passwordEncoder;

    private RequestPostProcessor boss;
    private RequestPostProcessor cashier;
    private Long registerId;

    private static RequestPostProcessor as(String email, String... authorities) {
        return user(email).authorities(Arrays.stream(com.kaknnea.pos.testsupport.TestAuthorities.expand(authorities)).map(SimpleGrantedAuthority::new).toList());
    }

    /** Exactly these authorities, nothing expanded (so a test can hold ONE right). */
    private static RequestPostProcessor only(String email, String... authorities) {
        return user(email).authorities(Arrays.stream(authorities).map(a -> new SimpleGrantedAuthority("PERM_" + a)).toList());
    }

    @BeforeEach
    void setUp() throws Exception {
        boss = as("owner@kaknnea.local", "ROLE_OWNER", "PERM_SHIFT_MANAGE", "PERM_POS_SALE", "PERM_SETTINGS_MANAGE", "PERM_REPORTS_VIEW");
        cashier = as("cashier@kaknnea.local", "ROLE_CASHIER", "PERM_POS_SALE");
        Store store = storeRepository.findAll().stream().findFirst().orElseGet(() -> {
            Store s = new Store();
            s.setName("Store A");
            return storeRepository.save(s);
        });
        String code = "SP-" + UUID.randomUUID().toString().substring(0, 6);
        String body = mockMvc.perform(post("/api/registers").with(com.kaknnea.pos.testsupport.SystemAdminCaller.systemAdmin()).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"storeId\":%d,\"code\":\"%s\",\"name\":\"%s\"}".formatted(store.getId(), code, code)))
                .andReturn().getResponse().getContentAsString();
        registerId = ((Number) JsonPath.read(body, "$.id")).longValue();
    }

    // ───────── helpers ─────────

    private int status(MockHttpServletRequestBuilder request) throws Exception {
        return mockMvc.perform(request).andReturn().getResponse().getStatus();
    }

    private static MockHttpServletRequestBuilder json(MockHttpServletRequestBuilder b, String body) {
        return b.contentType(MediaType.APPLICATION_JSON).content(body);
    }

    private void forbidden(MockHttpServletRequestBuilder request) throws Exception {
        assertEquals(403, status(request), request.toString());
    }

    private void allowed(MockHttpServletRequestBuilder request) throws Exception {
        int s = status(request);
        assertNotEquals(403, s, request + " was refused");
        assertNotEquals(401, s, request + " was not authenticated");
    }

    private long open(RequestPostProcessor who, String cash) throws Exception {
        String body = mockMvc.perform(json(post("/api/shifts/open").with(who), "{\"openingCash\":%s,\"registerId\":%d}".formatted(cash, registerId)))
                .andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(body, "$.id")).longValue();
    }

    /** A user who signs in with a password: [roleName] (created when it is a custom one) and the given permissions on THAT role. */
    private String approverWithRole(String roleName, String... rolePermissions) {
        if (roleRepository.findByName(roleName).isEmpty()) {
            jdbc.update("insert into roles (name, description, active) values (?, 't', true)", roleName);
            for (String p : rolePermissions) {
                jdbc.update("insert into role_permissions (role_id, permission_id) select r.id, p.id from roles r, permissions p where r.name = ? and p.name = ?", roleName, p);
            }
        }
        User u = new User();
        u.setEmail("approver-" + UUID.randomUUID().toString().substring(0, 8) + "@kaknnea.test");
        u.setFullName("Approver");
        u.setPasswordHash(passwordEncoder.encode(PASSWORD));
        u.getRoles().add(roleRepository.findByName(roleName).orElseThrow());
        return userRepository.saveAndFlush(u).getEmail();
    }

    private String pendingShift() throws Exception {
        long shift = open(cashier, "100");
        mockMvc.perform(json(post("/api/shifts/{id}/close", shift).with(cashier), "{\"closingCash\":40}")).andReturn();
        return String.valueOf(shift);
    }

    private MockHttpServletRequestBuilder approve(String shift, String managerEmail) {
        return json(post("/api/shifts/" + shift + "/approve-variance").with(boss),
                "{\"managerEmail\":\"%s\",\"password\":\"%s\",\"note\":\"ok\"}".formatted(managerEmail, PASSWORD));
    }

    // ───────── no role name is consulted any more ─────────

    @Test
    void aUserWithTheVarianceApprovalPermissionCanApproveWhateverTheirRoleIsCalled() throws Exception {
        String approver = approverWithRole("TMP_COUNT_CHECKER", "SHIFTS_VARIANCE_APPROVE");
        String shift = pendingShift();
        assertEquals(200, status(approve(shift, approver)));
    }

    @Test
    void theLegacyShiftManageInACustomRoleNoLongerApproves() throws Exception {
        // purged in 11.3: a role that still holds only SHIFT_MANAGE (no SHIFTS_VARIANCE_APPROVE) cannot approve
        String approver = approverWithRole("TMP_LEGACY_APPROVER", "SHIFT_MANAGE");
        assertEquals(400, status(approve(pendingShift(), approver)));
    }

    @Test
    void aUserInTheManagerRoleWhoseRoleLostTheVarianceRightsCanNoLongerApprove() throws Exception {
        // the role is called MANAGER, but its permissions were taken away: the name alone is not enough
        jdbc.update("delete rp from role_permissions rp join roles r on r.id = rp.role_id join permissions p on p.id = rp.permission_id "
                + "where r.name = 'MANAGER' and p.name in ('SHIFT_MANAGE', 'SHIFTS_VARIANCE_APPROVE', 'SHIFTS_CURRENT_FORCE_CLOSE')");
        String approver = approverWithRole("MANAGER");
        String shift = pendingShift();
        var result = mockMvc.perform(approve(shift, approver)).andReturn().getResponse();
        assertEquals(400, result.getStatus(), result.getContentAsString());
        assertTrue(result.getContentAsString().contains("manager privileges"), result.getContentAsString());
    }

    @Test
    void aTillRoleWithoutTheVarianceRightIsRefusedAsApprover() throws Exception {
        String approver = approverWithRole("TMP_TILL_ONLY", "SHIFTS_CURRENT_FORCE_CLOSE"); // force close is not variance approval
        assertEquals(400, status(approve(pendingShift(), approver)));
    }

    @Test
    void aPerUserGrantOfTheVarianceRightApprovesEvenOnACashierRole() throws Exception {
        String approver = approverWithRole("CASHIER");
        jdbc.update("insert into user_permissions (user_id, permission_id) select u.id, p.id from users u, permissions p where u.email = ? and p.name = 'SHIFTS_VARIANCE_APPROVE'", approver);
        assertEquals(200, status(approve(pendingShift(), approver)));
    }

    @Test
    void forceClosingAnotherCashiersShiftNeedsTheForceClosePermissionOfTheCallerAndOfTheCredentials() throws Exception {
        String credsOk = approverWithRole("TMP_FORCE_CLOSER", "SHIFTS_CURRENT_FORCE_CLOSE");
        String credsNot = approverWithRole("TMP_VARIANCE_ONLY", "SHIFTS_VARIANCE_APPROVE");
        RequestPostProcessor forceCaller = only("owner@kaknnea.local", "SHIFTS_CURRENT_FORCE_CLOSE");
        String body = "{\"closingCash\":100,\"managerEmail\":\"%s\",\"managerPassword\":\"" + PASSWORD + "\",\"overrideReason\":\"left early\"}";

        long shift = open(cashier, "100");
        // the credentials of someone who may approve variances but not force-close are refused
        assertEquals(400, status(json(post("/api/shifts/{id}/close", shift).with(forceCaller), body.formatted(credsNot))));
        // someone who may only close their OWN shift cannot close another's, whatever the credentials
        forbidden(json(post("/api/shifts/{id}/close", shift).with(only("owner@kaknnea.local", "SHIFTS_CURRENT_CLOSE")), body.formatted(credsOk)));
        // the force-close permission on both sides: it works, without SHIFT_MANAGE anywhere
        assertEquals(200, status(json(post("/api/shifts/{id}/close", shift).with(forceCaller), body.formatted(credsOk))));
    }

    // ───────── the cash event TYPE decides the right ─────────

    private MockHttpServletRequestBuilder cashEvent(RequestPostProcessor who, long shift, String type, String amount) {
        return json(post("/api/shifts/" + shift + "/cash-events").with(who),
                "{\"type\":\"%s\",\"amount\":%s,\"reason\":\"test\"}".formatted(type, amount));
    }

    @Test
    void aCashInRightRecordsCashInAndPaidInButNotOutOrOpenDrawer() throws Exception {
        long shift = open(cashier, "100");
        RequestPostProcessor who = only("cashier@kaknnea.local", "SHIFTS_CASH_IN");
        assertEquals(200, status(cashEvent(who, shift, "CASH_IN", "5")));
        assertEquals(200, status(cashEvent(who, shift, "PAID_IN", "5")));
        forbidden(cashEvent(who, shift, "CASH_OUT", "5"));
        forbidden(cashEvent(who, shift, "PAID_OUT", "5"));
        forbidden(cashEvent(who, shift, "OPEN_DRAWER", "0"));
    }

    @Test
    void aCashOutRightRecordsCashOutAndPaidOutButNotInOrOpenDrawer() throws Exception {
        long shift = open(cashier, "100");
        RequestPostProcessor who = only("cashier@kaknnea.local", "SHIFTS_CASH_OUT");
        assertEquals(200, status(cashEvent(who, shift, "CASH_OUT", "5")));
        assertEquals(200, status(cashEvent(who, shift, "PAID_OUT", "5")));
        forbidden(cashEvent(who, shift, "CASH_IN", "5"));
        forbidden(cashEvent(who, shift, "PAID_IN", "5"));
        forbidden(cashEvent(who, shift, "OPEN_DRAWER", "0"));
    }

    @Test
    void anOpenDrawerRightOpensTheDrawerOnly() throws Exception {
        long shift = open(cashier, "100");
        RequestPostProcessor who = only("cashier@kaknnea.local", "SHIFTS_CASH_OPEN_DRAWER");
        assertEquals(200, status(cashEvent(who, shift, "OPEN_DRAWER", "0")));
        forbidden(cashEvent(who, shift, "CASH_IN", "5"));
        forbidden(cashEvent(who, shift, "CASH_OUT", "5"));
    }

    @Test
    void theLegacyCashEventPermissionRecordsEveryType() throws Exception {
        long shift = open(cashier, "100");
        RequestPostProcessor who = only("cashier@kaknnea.local", "CASH_EVENT");
        for (String type : new String[] {"CASH_IN", "PAID_IN", "CASH_OUT", "PAID_OUT"}) {
            assertEquals(200, status(cashEvent(who, shift, type, "5")), type);
        }
        assertEquals(200, status(cashEvent(who, shift, "OPEN_DRAWER", "0")));
    }

    @Test
    void shiftManageRecordsEveryTypeToo_andViewingOrOverLimitAloneRecordsNothing() throws Exception {
        long shift = open(cashier, "100");
        assertEquals(200, status(cashEvent(only("cashier@kaknnea.local", "SHIFT_MANAGE"), shift, "CASH_OUT", "5")));
        // neither a view nor the over-limit exemption lets anyone in: the endpoint needs a recording right
        forbidden(cashEvent(only("cashier@kaknnea.local", "SHIFTS_CASH_VIEW"), shift, "CASH_IN", "5"));
        forbidden(cashEvent(only("cashier@kaknnea.local", "SHIFTS_CASH_OUT_OVER_LIMIT"), shift, "CASH_OUT", "5"));
        forbidden(cashEvent(only("cashier@kaknnea.local", "POS_SALE"), shift, "CASH_IN", "5"));
    }

    @Test
    void anUnknownTypeIsStillRefusedAsABadRequest() throws Exception {
        long shift = open(cashier, "100");
        assertEquals(400, status(cashEvent(only("cashier@kaknnea.local", "CASH_EVENT"), shift, "SALE_CASH", "5")));
    }

    // ───────── shared reads ─────────

    @Test
    void theRegisterPermissionsReadTheShiftTheCashEventsAndTheRegisters() throws Exception {
        long shift = open(cashier, "100");
        for (String p : new String[] {"POS_REGISTER_VIEW", "POS_REGISTER_SELL", "POS_REGISTER_PAY", "POS_REGISTER_PAY_LATER", "SHIFTS_CURRENT_VIEW", "SHIFTS_CASH_VIEW"}) {
            RequestPostProcessor who = only("cashier@kaknnea.local", p);
            allowed(get("/api/shifts/current").with(who));
            allowed(get("/api/shifts/active").with(who));
        }
        for (String p : new String[] {"SHIFTS_CASH_VIEW", "SHIFTS_CURRENT_VIEW", "POS_REGISTER_PAY_LATER", "SHIFT_MANAGE"}) {
            allowed(get("/api/shifts/" + shift + "/cash-events").with(only("cashier@kaknnea.local", p)));
        }
        for (String p : new String[] {"POS_REGISTER_VIEW", "SHIFTS_REGISTERS_VIEW", "SHIFTS_CURRENT_VIEW", "POS_REGISTER_PAY_LATER", "SHIFT_MANAGE", "SETTINGS_MANAGE"}) {
            allowed(get("/api/registers").with(only("cashier@kaknnea.local", p)));
        }
    }

    @Test
    void aRegisterViewReadsButOpensClosesListsAndRecordsNothing() throws Exception {
        RequestPostProcessor who = only("cashier@kaknnea.local", "POS_REGISTER_VIEW", "POS_REGISTER_SELL", "POS_REGISTER_PAY");
        forbidden(json(post("/api/shifts/open").with(who), "{\"openingCash\":1,\"registerId\":%d}".formatted(registerId)));
        forbidden(json(post("/api/shifts/" + MISSING + "/close").with(who), "{\"closingCash\":1}"));
        forbidden(get("/api/shifts").with(who));
        forbidden(get("/api/shifts/history").with(who));
        forbidden(get("/api/shifts/pending-approval").with(who));
        forbidden(json(post("/api/shifts/" + MISSING + "/cash-events").with(who), "{\"type\":\"CASH_IN\",\"amount\":1,\"reason\":\"x\"}"));
    }

    @Test
    void openCloseHistoryAndVarianceEndpointsAcceptTheirNewPermissionAndTheLegacyOnes() throws Exception {
        allowed(json(post("/api/shifts/open").with(only("cashier@kaknnea.local", "SHIFTS_CURRENT_OPEN")), "{\"openingCash\":1,\"registerId\":%d}".formatted(registerId)));
        allowed(get("/api/shifts/history").with(only("cashier@kaknnea.local", "SHIFTS_HISTORY_VIEW")));
        allowed(get("/api/shifts").with(only("cashier@kaknnea.local", "SHIFTS_HISTORY_VIEW")));
        allowed(get("/api/shifts/history").with(only("cashier@kaknnea.local", "SHIFT_MANAGE")));
        allowed(get("/api/shifts/pending-approval").with(only("cashier@kaknnea.local", "SHIFTS_VARIANCE_APPROVE")));
        forbidden(get("/api/shifts/pending-approval").with(only("cashier@kaknnea.local", "SHIFTS_HISTORY_VIEW")));
        forbidden(get("/api/shifts/history").with(only("cashier@kaknnea.local", "SHIFTS_VARIANCE_APPROVE")));
        allowed(json(post("/api/shifts/" + MISSING + "/close").with(only("cashier@kaknnea.local", "SHIFTS_CURRENT_CLOSE")), "{\"closingCash\":1}"));
        allowed(json(post("/api/shifts/" + MISSING + "/close").with(only("cashier@kaknnea.local", "SHIFT_CLOSE")), "{\"closingCash\":1}"));
        forbidden(json(post("/api/shifts/" + MISSING + "/close").with(only("cashier@kaknnea.local", "SHIFTS_CURRENT_OPEN")), "{\"closingCash\":1}"));
    }

    // ───────── reports: who reads another cashier's shift ─────────

    @Test
    void anotherCashiersXReportNeedsTheViewAllRightOrAnyLegacyOneButAForceCloseRightDoesNotRead() throws Exception {
        long shift = open(cashier, "100");
        String path = "/api/shifts/" + shift + "/x-report";
        // the report view alone is the viewer's OWN shifts
        forbidden(get(path).with(only("accountant@kaknnea.local", "SHIFTS_XREPORT_VIEW")));
        for (String p : new String[] {"SHIFTS_REPORTS_VIEW_ALL", "SHIFT_MANAGE", "REPORTS_VIEW"}) {
            assertEquals(200, status(get(path).with(only("accountant@kaknnea.local", "SHIFTS_XREPORT_VIEW", p))), p);
        }
        // closing other people's shifts is not reading their reports (REPORTS_VIEW alone is not closing either: ShiftPermissionsTest)
        forbidden(get(path).with(only("accountant@kaknnea.local", "SHIFTS_XREPORT_VIEW", "SHIFTS_CURRENT_FORCE_CLOSE")));
        // the owner's own shift: the view is enough
        assertEquals(200, status(get("/api/shifts/x-report/current").with(only("cashier@kaknnea.local", "SHIFTS_XREPORT_VIEW"))));
    }

    @Test
    void theZReportListAndTheDailyCloseAcceptTheirPermissions() throws Exception {
        allowed(get("/api/shifts/z-report/history").with(only("cashier@kaknnea.local", "SHIFTS_ZREPORT_VIEW")));
        allowed(get("/api/shifts/z-report/history").with(only("cashier@kaknnea.local", "REPORTS_VIEW")));
        forbidden(get("/api/shifts/z-report/history").with(only("cashier@kaknnea.local", "SHIFTS_XREPORT_VIEW")));
        allowed(get("/api/shifts/daily-close?date=2026-10-24").with(only("cashier@kaknnea.local", "SHIFTS_ZREPORT_DAILY_CLOSE")));
        allowed(get("/api/shifts/daily-close?date=2026-10-24").with(only("cashier@kaknnea.local", "REPORTS_VIEW")));
        forbidden(get("/api/shifts/daily-close?date=2026-10-24").with(only("cashier@kaknnea.local", "SHIFTS_ZREPORT_VIEW")));
    }

    // ───────── registers and devices ─────────

    private MockHttpServletRequestBuilder createRegister(RequestPostProcessor who) {
        Long storeId = storeRepository.findAll().stream().findFirst().orElseThrow().getId();
        String code = "RG-" + UUID.randomUUID().toString().substring(0, 6);
        return json(post("/api/registers").with(who), "{\"storeId\":%d,\"code\":\"%s\",\"name\":\"%s\"}".formatted(storeId, code, code));
    }

    @Test
    void registersAreManagedWithTheirPermissionOnly_aLegacyNameAViewOrBindingDoesNotManage() throws Exception {
        assertEquals(200, status(createRegister(only("owner@kaknnea.local", "SHIFTS_REGISTERS_MANAGE"))));
        forbidden(createRegister(only("owner@kaknnea.local", "SETTINGS_MANAGE")));
        forbidden(createRegister(only("owner@kaknnea.local", "SHIFT_MANAGE")));
        forbidden(createRegister(only("owner@kaknnea.local", "SHIFTS_REGISTERS_VIEW")));
        forbidden(createRegister(only("owner@kaknnea.local", "SHIFTS_REGISTERS_BIND_DEVICE")));
        forbidden(createRegister(only("owner@kaknnea.local", "POS_REGISTER_VIEW", "POS_SALE")));
    }

    @Test
    void devicesAreBoundWithTheirPermissionOnly() throws Exception {
        String body = "{\"registerId\":" + registerId + "}";
        allowed(json(put("/api/devices/" + MISSING + "/register").with(only("owner@kaknnea.local", "SHIFTS_REGISTERS_BIND_DEVICE")), body));
        allowed(delete("/api/devices/" + MISSING + "/register").with(only("owner@kaknnea.local", "SHIFTS_REGISTERS_BIND_DEVICE")));
        for (String p : new String[] {"SETTINGS_MANAGE", "SHIFT_MANAGE"}) {
            forbidden(json(put("/api/devices/" + MISSING + "/register").with(only("owner@kaknnea.local", p)), body));
            forbidden(delete("/api/devices/" + MISSING + "/register").with(only("owner@kaknnea.local", p)));
        }
        forbidden(json(put("/api/devices/" + MISSING + "/register").with(only("owner@kaknnea.local", "SHIFTS_REGISTERS_MANAGE")), body));
        forbidden(json(put("/api/devices/" + MISSING + "/register").with(only("owner@kaknnea.local", "SHIFTS_REGISTERS_VIEW")), body));
        forbidden(delete("/api/devices/" + MISSING + "/register").with(only("owner@kaknnea.local", "POS_REGISTER_VIEW")));
        // the current device is open to everybody signed in
        allowed(get("/api/devices/current").with(only("cashier@kaknnea.local", "POS_REGISTER_VIEW")));
    }
}
