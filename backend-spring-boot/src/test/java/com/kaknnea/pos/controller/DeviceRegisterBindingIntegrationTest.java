package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Device;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.repository.AuditLogRepository;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.PaymentRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.StoreRepository;
import jakarta.persistence.EntityManager;
import com.kaknnea.pos.testsupport.SystemAdminCaller;
import java.math.BigDecimal;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * Phase 2A: Device -> Register -> Store. A bound device decides the register; the X-Register-Id header may only
 * repeat it; unbound (legacy) devices keep the Phase 1 behaviour.
 */
@SpringBootTest
@ExtendWith(SeededUsersStoreAccess.class)
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class DeviceRegisterBindingIntegrationTest {

    private static final String JOHN_EMAIL = "cashier@kaknnea.local";

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager entityManager;
    @Autowired private DeviceRepository deviceRepository;
    @Autowired private StoreRepository storeRepository;
    @Autowired private PaymentRepository paymentRepository;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private BusinessSettingsRepository businessSettingsRepository;
    @Autowired private AuditLogRepository auditLogRepository;
    @Autowired private com.kaknnea.pos.repository.ShiftRepository shiftRepository;

    private RequestPostProcessor john;
    private RequestPostProcessor manager;
    private RequestPostProcessor boss;
    private RequestPostProcessor shiftManager;
    private Store storeA;
    private Store storeB;
    private Long regA1;
    private Long regA2;
    private Long regB1;
    private Category category;

    private static RequestPostProcessor as(String email, String... authorities) {
        return user(email).authorities(Arrays.stream(com.kaknnea.pos.testsupport.TestAuthorities.expand(authorities)).map(SimpleGrantedAuthority::new).toList());
    }

    @BeforeEach
    void setUp() throws Exception {
        john = as(JOHN_EMAIL, "ROLE_CASHIER", "PERM_POS_SALE");
        manager = as("manager@kaknnea.local", "ROLE_MANAGER", "PERM_POS_SALE");
        shiftManager = as("accountant@kaknnea.local", "ROLE_CASHIER", "PERM_SHIFT_MANAGE");
        boss = as("owner@kaknnea.local", "ROLE_OWNER", "PERM_SHIFT_MANAGE", "PERM_POS_SALE", "PERM_SETTINGS_MANAGE");

        BusinessSettings settings = businessSettingsRepository.findFirstByOrderByIdAsc().orElseGet(BusinessSettings::new);
        if (settings.getId() == null) {
            settings.setBusinessName("Device Test Shop");
            settings.setCurrency("USD");
            settings.setTaxRate(0);
        }
        settings.setRequireShiftForSales(true);
        settings.setTaxEnabled(true);
        settings.setLoyaltyEnabled(false);
        businessSettingsRepository.saveAndFlush(settings);

        storeA = storeRepository.findAll().stream().findFirst().orElseGet(() -> {
            Store s = new Store();
            s.setName("Store A");
            return storeRepository.save(s);
        });
        Store b = new Store();
        b.setName("Store B " + UUID.randomUUID().toString().substring(0, 6));
        storeB = storeRepository.save(b);
        String sfx = UUID.randomUUID().toString().substring(0, 6);
        regA1 = createRegister(storeA.getId(), "D-A1-" + sfx);
        regA2 = createRegister(storeA.getId(), "D-A2-" + sfx);
        regB1 = createRegister(storeB.getId(), "D-B1-" + sfx);

        category = new Category();
        category.setNameEn("Device Test");
        category.setNameKm("Device Test");
        category.setActive(true);
        category = categoryRepository.save(category);
    }

    // ── helpers ──────────────────────────────────────────────────────────

    private Long createRegister(Long storeId, String code) throws Exception {
        String body = mockMvc.perform(post("/api/registers").with(SystemAdminCaller.systemAdmin()).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"storeId\":%d,\"code\":\"%s\",\"name\":\"%s\"}".formatted(storeId, code, code)))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(body, "$.id")).longValue();
    }

    private Device device() {
        Device d = new Device();
        d.setTerminalId("T-" + UUID.randomUUID().toString().substring(0, 10));
        d.setName("Test terminal");
        d.setActive(true);
        return deviceRepository.saveAndFlush(d);
    }

    private ResultActions bind(RequestPostProcessor who, Device d, Long registerId, boolean allowStoreChange)
            throws Exception {
        return mockMvc.perform(put("/api/devices/{id}/register", d.getId()).with(who)
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"registerId\":%d,\"allowStoreChange\":%s}".formatted(registerId, allowStoreChange)));
    }

    private Device bound(Long registerId) throws Exception {
        Device d = device();
        bind(SystemAdminCaller.systemAdmin(), d, registerId, false).andExpect(status().isOk());
        return d;
    }

    private static MockHttpServletRequestBuilder at(MockHttpServletRequestBuilder req, Device d) {
        return req.header("X-Terminal-Id", d.getTerminalId());
    }

    private Long openShift(RequestPostProcessor who, Device d, Long registerId, String cash) throws Exception {
        String reg = registerId == null ? "" : ",\"registerId\":" + registerId;
        var req = post("/api/shifts/open").with(who).contentType(MediaType.APPLICATION_JSON)
                .content("{\"openingCash\":%s%s}".formatted(cash, reg));
        if (d != null) {
            req = at(req, d);
        }
        String body = mockMvc.perform(req).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(body, "$.id")).longValue();
    }

    private ResultActions openShiftAttempt(RequestPostProcessor who, Device d, Long registerId) throws Exception {
        String reg = registerId == null ? "" : ",\"registerId\":" + registerId;
        var req = post("/api/shifts/open").with(who).contentType(MediaType.APPLICATION_JSON)
                .content("{\"openingCash\":10%s}".formatted(reg));
        if (d != null) {
            req = at(req, d);
        }
        return mockMvc.perform(req);
    }

    private void closeShift(RequestPostProcessor who, Long shiftId, String cash) throws Exception {
        mockMvc.perform(post("/api/shifts/{id}/close", shiftId).with(who).contentType(MediaType.APPLICATION_JSON)
                .content("{\"closingCash\":" + cash + "}")).andExpect(status().isOk());
    }

    private Product product(String price) {
        String suffix = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("DV-" + suffix);
        p.setBarcode("DVBC-" + suffix);
        p.setNameEn("Item " + suffix);
        p.setNameKm("Item");
        p.setPrice(new BigDecimal(price));
        p.setCost(new BigDecimal("1"));
        p.setTaxEnabled(false);
        p.setTaxRate(0);
        p.setActive(true);
        p.setSellable(true);
        p.setTrackInventory(false);
        p.setCategory(category);
        return productRepository.saveAndFlush(p);
    }

    private long createSale(RequestPostProcessor who, Device d, Product product) throws Exception {
        var req = post("/api/pos/sales").with(who).contentType(MediaType.APPLICATION_JSON)
                .content("{ \"lines\": [ { \"productId\": %d, \"quantity\": 1 } ] }".formatted(product.getId()));
        if (d != null) {
            req = at(req, d);
        }
        String body = mockMvc.perform(req).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(body, "$.id")).longValue();
    }

    private ResultActions pay(RequestPostProcessor who, Device d, Long registerHeader, long saleId, String method,
            String amount) throws Exception {
        var req = post("/api/pos/sales/{id}/pay", saleId).with(who).contentType(MediaType.APPLICATION_JSON)
                .content("{\"payments\":[{\"method\":\"%s\",\"amount\":%s}]}".formatted(method, amount));
        if (d != null) {
            req = at(req, d);
        }
        if (registerHeader != null) {
            req = req.header("X-Register-Id", registerHeader);
        }
        return mockMvc.perform(req);
    }

    private List<Map<String, Object>> events(Long shiftId) throws Exception {
        entityManager.flush();
        entityManager.clear();
        String body = mockMvc.perform(get("/api/shifts/{id}/cash-events", shiftId).with(boss))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return JsonPath.read(body, "$");
    }

    private long count(Long shiftId, String type) throws Exception {
        return events(shiftId).stream().filter(e -> type.equals(e.get("type"))).count();
    }

    private Long paymentShiftOf(long saleId) {
        entityManager.flush();
        entityManager.clear();
        return paymentRepository.findAll().stream()
                .filter(p -> p.getSale() != null && p.getSale().getId().equals(saleId))
                .map(p -> p.getShift() == null ? null : p.getShift().getId()).findFirst().orElse(null);
    }

    // ── binding ──────────────────────────────────────────────────────────

    @Test
    void anAdministratorBindsADeviceToARegisterAndItIsReadBack() throws Exception {
        Device d = device();
        bind(SystemAdminCaller.systemAdmin(), d, regA1, false).andExpect(status().isOk())
                .andExpect(jsonPath("$.terminalId").value(d.getTerminalId()))
                .andExpect(jsonPath("$.register.id").value(regA1.intValue()))
                .andExpect(jsonPath("$.register.storeId").value(storeA.getId().intValue()));

        entityManager.flush();
        entityManager.clear();
        mockMvc.perform(at(get("/api/devices/current").with(john), d))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.knownDevice").value(true))
                .andExpect(jsonPath("$.bound").value(true))
                .andExpect(jsonPath("$.device.register.id").value(regA1.intValue()));
    }

    @Test
    void onlyTheSystemAdministratorBinds_notTheOwnerAShiftManagerOrACashier() throws Exception {
        Device d = device();
        bind(john, d, regA1, false).andExpect(status().isForbidden());
        bind(shiftManager, d, regA1, false).andExpect(status().isForbidden());
        bind(boss, d, regA1, false).andExpect(status().isForbidden());
        bind(SystemAdminCaller.systemAdmin(), d, regA1, false).andExpect(status().isOk());
        bind(SystemAdminCaller.systemAdmin(), d, regA1, false).andExpect(status().isOk()); // already bound there: idempotent
        mockMvc.perform(delete("/api/devices/{id}/register", d.getId()).with(john)).andExpect(status().isForbidden());
    }

    @Test
    void anInactiveRegisterCannotBeBound() throws Exception {
        mockMvc.perform(put("/api/registers/{id}", regA2).with(SystemAdminCaller.systemAdmin()).contentType(MediaType.APPLICATION_JSON)
                .content("{\"active\":false}")).andExpect(status().isOk());
        bind(SystemAdminCaller.systemAdmin(), device(), regA2, false).andExpect(status().is4xxClientError());
    }

    @Test
    void aDeviceCanBeUnboundAndRebound() throws Exception {
        Device d = bound(regA1);
        mockMvc.perform(delete("/api/devices/{id}/register", d.getId()).with(SystemAdminCaller.systemAdmin()))
                .andExpect(status().isOk()).andExpect(jsonPath("$.register").doesNotExist());
        bind(SystemAdminCaller.systemAdmin(), d, regA2, false).andExpect(status().isOk()).andExpect(jsonPath("$.register.id").value(regA2.intValue()));
    }

    @Test
    void aRegisterHasOneDeviceAndADeviceHasOneRegister() throws Exception {
        bound(regA1);
        bind(SystemAdminCaller.systemAdmin(), device(), regA1, false).andExpect(status().is4xxClientError()); // register already taken
        Device d = bound(regA2);
        bind(SystemAdminCaller.systemAdmin(), d, regA1, false).andExpect(status().is4xxClientError()); // taken by the first device
        entityManager.flush();
        entityManager.clear();
        assertEquals(regA2, deviceRepository.findById(d.getId()).orElseThrow().getRegister().getId()); // unchanged
    }

    @Test
    void movingABoundDeviceToAnotherStoreMustBeExplicitAndIsAudited() throws Exception {
        Device d = bound(regA1);
        bind(SystemAdminCaller.systemAdmin(), d, regB1, false).andExpect(status().is4xxClientError());
        bind(SystemAdminCaller.systemAdmin(), d, regB1, true).andExpect(status().isOk())
                .andExpect(jsonPath("$.register.storeId").value(storeB.getId().intValue()));
        entityManager.flush();
        assertTrue(auditLogRepository.findTop500ByOrderByCreatedAtDesc().stream()
                .anyMatch(a -> "DEVICE_REGISTER_BIND".equals(a.getAction()) && String.valueOf(d.getId()).equals(a.getEntityId())
                        && a.getBeforeJson().contains(regA1.toString()) && a.getAfterJson().contains(regB1.toString())));
    }

    @Test
    void anUnboundDeviceMayBeBoundToAnyStoresRegister() throws Exception {
        bind(SystemAdminCaller.systemAdmin(), device(), regB1, false).andExpect(status().isOk());
    }

    @Test
    void aDeviceCannotBeReboundOrUnboundWhileItsRegisterHasAnActiveShift() throws Exception {
        Device d = bound(regA1);
        Long shift = openShift(john, d, null, "100");

        bind(SystemAdminCaller.systemAdmin(), d, regA2, false).andExpect(status().is4xxClientError());
        mockMvc.perform(delete("/api/devices/{id}/register", d.getId()).with(SystemAdminCaller.systemAdmin())).andExpect(status().is4xxClientError());

        mockMvc.perform(post("/api/shifts/{id}/close", shift).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"closingCash\":900}")).andExpect(status().isOk()); // PENDING_APPROVAL still counts
        bind(SystemAdminCaller.systemAdmin(), d, regA2, false).andExpect(status().is4xxClientError());

        mockMvc.perform(post("/api/shifts/{id}/approve-variance", shift).with(boss)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"managerEmail\":\"manager@kaknnea.local\",\"password\":\"Password123!\"}"))
                .andExpect(status().isOk());
        bind(SystemAdminCaller.systemAdmin(), d, regA2, false).andExpect(status().isOk()); // CLOSED: safe
    }

    // ── shifts follow the binding ────────────────────────────────────────

    @Test
    void aBoundDeviceOpensItsShiftOnItsRegisterWithoutNamingOne() throws Exception {
        Device d = bound(regA2);
        Long shift = openShift(john, d, null, "100");
        entityManager.flush();
        entityManager.clear();
        mockMvc.perform(at(get("/api/shifts/current").with(john), d))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.id").value(shift.intValue()))
                .andExpect(jsonPath("$.registerId").value(regA2.intValue()))
                .andExpect(jsonPath("$.storeId").value(storeA.getId().intValue()));
    }

    @Test
    void aBoundDeviceCannotOpenAShiftOnADifferentRegister() throws Exception {
        Device d = bound(regA1);
        openShiftAttempt(john, d, regA2).andExpect(status().is4xxClientError());
        openShiftAttempt(john, d, regB1).andExpect(status().is4xxClientError());
        openShiftAttempt(john, d, regA1).andExpect(status().isOk()); // repeating its own register is fine
    }

    @Test
    void theHeaderNeverOverridesABoundDevice() throws Exception {
        Device d = bound(regA1);
        openShift(john, d, null, "100");
        openShift(john, null, regA2, "100"); // the same cashier also has a shift on Register A2 (unbound caller)
        long sale = createSale(john, d, product("1000"));

        pay(john, d, regA2, sale, "CASH", "1000").andExpect(status().isBadRequest()); // conflicting header
        mockMvc.perform(at(get("/api/shifts/current").with(john), d).header("X-Register-Id", regA2))
                .andExpect(status().isBadRequest());

        pay(john, d, regA1, sale, "CASH", "1000").andExpect(status().isOk()); // same register: fine
    }

    // ── X-Register-Id on shift opening: one rule everywhere ─────────────

    private ResultActions openWithHeader(RequestPostProcessor who, Device d, Long headerRegisterId, String body) throws Exception {
        var req = post("/api/shifts/open").with(who).contentType(MediaType.APPLICATION_JSON).content(body);
        if (d != null) {
            req = at(req, d);
        }
        if (headerRegisterId != null) {
            req = req.header("X-Register-Id", headerRegisterId);
        }
        return mockMvc.perform(req);
    }

    private long shiftCount() {
        entityManager.flush();
        return shiftRepository.count();
    }

    @Test
    void boundDeviceWithAMatchingHeaderOpensOnItsRegister() throws Exception {
        Device d = bound(regA1);
        openWithHeader(john, d, regA1, "{\"openingCash\":100}").andExpect(status().isOk())
                .andExpect(jsonPath("$.registerId").value(regA1.intValue()));
    }

    @Test
    void boundDeviceWithAConflictingHeaderIsRejectedAndNoShiftIsCreated() throws Exception {
        Device d = bound(regA1);
        long before = shiftCount();

        // header only, header + matching body, and header + a body naming the header's register: all refused
        for (String body : List.of("{\"openingCash\":100}", "{\"openingCash\":100,\"registerId\":" + regA1 + "}",
                "{\"openingCash\":100,\"registerId\":" + regA2 + "}")) {
            String message = openWithHeader(john, d, regA2, body).andExpect(status().isBadRequest())
                    .andReturn().getResponse().getContentAsString();
            assertTrue(message.contains("bound to a different register"), message);
        }

        assertEquals(before, shiftCount()); // nothing was created - not on A1, not on A2
        assertTrue(shiftRepository.findByRegisterIdAndStatusIn(regA1, List.of("OPEN", "PENDING_APPROVAL")).isEmpty());
        assertTrue(shiftRepository.findByRegisterIdAndStatusIn(regA2, List.of("OPEN", "PENDING_APPROVAL")).isEmpty());
    }

    @Test
    void conflictingHeaderOnAnotherStoresRegisterIsAlsoRejected() throws Exception {
        Device d = bound(regA1);
        long before = shiftCount();
        openWithHeader(john, d, regB1, "{\"openingCash\":100}").andExpect(status().isBadRequest());
        assertEquals(before, shiftCount());
    }

    @Test
    void boundDeviceWithNoHeaderOpensOnItsRegister() throws Exception {
        Device d = bound(regA1);
        openWithHeader(john, d, null, "{\"openingCash\":100}").andExpect(status().isOk())
                .andExpect(jsonPath("$.registerId").value(regA1.intValue()));
    }

    @Test
    void unboundDeviceIsRefused_butNoDeviceAtAllKeepsTheExplicitRegister() throws Exception {
        // Phase E device gate: a device that belongs to no store does not fall back to anything, an explicit register included
        Device unbound = device();
        openWithHeader(john, unbound, regA1, "{\"openingCash\":100,\"registerId\":" + regA1 + "}")
                .andExpect(status().isForbidden()).andExpect(jsonPath("$.code").value("DEVICE_UNASSIGNED"));
        // and with no device identity at all (a legacy session)
        openWithHeader(manager, null, regA2, "{\"openingCash\":100,\"registerId\":" + regA2 + "}")
                .andExpect(status().isOk()).andExpect(jsonPath("$.registerId").value(regA2.intValue()));
    }

    @Test
    void paymentWithAConflictingHeaderIsStillRejected() throws Exception {
        Device d = bound(regA1);
        openShift(john, d, null, "100");
        long sale = createSale(john, d, product("1000"));
        pay(john, d, regA2, sale, "CASH", "1000").andExpect(status().isBadRequest());
        pay(john, d, regB1, sale, "CASH", "1000").andExpect(status().isBadRequest());
        pay(john, d, regA1, sale, "CASH", "1000").andExpect(status().isOk());
    }

    // ── legacy (unbound) devices ─────────────────────────────────────────

    @Test
    void anUnboundDeviceNoLongerGetsTheLegacyFallback() throws Exception {
        // it used to open a shift with an explicit registerId and pay into "the" shift; since Phase E it is refused before any of that
        Device unbound = device();
        openWithHeader(john, unbound, regA1, "{\"openingCash\":100,\"registerId\":" + regA1 + "}")
                .andExpect(status().isForbidden()).andExpect(jsonPath("$.code").value("DEVICE_UNASSIGNED"));
        entityManager.flush();
        assertEquals(0, ((Number) entityManager.createNativeQuery("select count(*) from shifts where register_id = ?1")
                .setParameter(1, regA1).getSingleResult()).intValue(), "no shift was opened");
    }

    @Test
    void aRequestWithNoDeviceAtAllIsTreatedAsLegacyToo() throws Exception {
        Long only = openShift(john, null, regA1, "100");
        long sale = createSale(john, null, product("1000"));
        pay(john, null, null, sale, "CASH", "1000").andExpect(status().isOk());
        assertEquals(only, paymentShiftOf(sale));
    }

    // ── the whole chain: device -> register -> shift -> payment -> cash event ──

    @Test
    void aBoundDevicesPaymentsGoToItsRegistersShiftEvenWhenTheCashierHasAnotherShift() throws Exception {
        Device d = bound(regA1);
        Long boundShift = openShift(john, d, null, "100");
        Long otherShift = openShift(john, null, regA2, "100"); // John also runs Register A2 on another device

        long cashSale = createSale(john, d, product("1000"));
        pay(john, d, null, cashSale, "CASH", "1000").andExpect(status().isOk()); // no header, two shifts, still unambiguous
        long qrSale = createSale(john, d, product("2000"));
        pay(john, d, null, qrSale, "KHQR", "2000").andExpect(status().isOk());

        assertEquals(boundShift, paymentShiftOf(cashSale));
        assertEquals(boundShift, paymentShiftOf(qrSale));
        assertEquals(1, count(boundShift, "SALE_CASH"));
        assertEquals(0, count(otherShift, "SALE_CASH"));
        // CashEvent -> Shift -> Register is the register chain; no register column is copied onto the event
    }

    @Test
    void aBoundDeviceWhoseRegisterHasNoOpenShiftCannotBorrowAnotherShift() throws Exception {
        Device d = bound(regA1);
        openShift(john, null, regA2, "100"); // John's only open shift is on Register A2
        long sale = createSale(john, d, product("1000"));
        pay(john, d, null, sale, "CASH", "1000").andExpect(status().isBadRequest());
    }

    // ── identity from the login token ────────────────────────────────────

    @Test
    void theTerminalIdSignedIntoTheLoginTokenIdentifiesTheDevice() throws Exception {
        Device d = bound(regA1);
        String login = mockMvc.perform(post("/api/auth/login").contentType(MediaType.APPLICATION_JSON)
                        .content("{\"email\":\"%s\",\"password\":\"Password123!\",\"terminalId\":\"%s\"}"
                                .formatted(JOHN_EMAIL, d.getTerminalId())))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        String token = JsonPath.read(login, "$.token");
        entityManager.flush();
        entityManager.clear();

        mockMvc.perform(get("/api/devices/current").header("Authorization", "Bearer " + token))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.terminalId").value(d.getTerminalId()))
                .andExpect(jsonPath("$.bound").value(true))
                .andExpect(jsonPath("$.device.register.id").value(regA1.intValue()));

        // another device's id in the header is ignored when the token already says who is calling
        Device other = bound(regA2);
        mockMvc.perform(get("/api/devices/current").header("Authorization", "Bearer " + token)
                        .header("X-Terminal-Id", other.getTerminalId()))
                .andExpect(jsonPath("$.terminalId").value(d.getTerminalId()))
                .andExpect(jsonPath("$.device.register.id").value(regA1.intValue()));
    }
}
