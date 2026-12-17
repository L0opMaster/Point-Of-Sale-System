package com.kaknnea.pos.controller;

import org.junit.jupiter.api.extension.ExtendWith;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.repository.AuditLogRepository;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.StoreRepository;
import jakarta.persistence.EntityManager;
import java.math.BigDecimal;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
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
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * Phase 2C: the shift lifecycle - close, variance threshold, PENDING_APPROVAL, manager approval, rejection
 * (recount), audit, CLOSE_SHIFT, and that none of it changes the expected-cash figure.
 */
@SpringBootTest
@ExtendWith(SeededUsersStoreAccess.class)
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class ShiftLifecycleIntegrationTest {

    private static final String MANAGER_CREDS = "\"managerEmail\":\"manager@kaknnea.local\",\"password\":\"Password123!\"";

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager entityManager;
    @Autowired private StoreRepository storeRepository;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private BusinessSettingsRepository businessSettingsRepository;
    @Autowired private AuditLogRepository auditLogRepository;

    private RequestPostProcessor john;
    private RequestPostProcessor mary;
    private RequestPostProcessor boss;
    private Long reg;
    private Category category;

    private static RequestPostProcessor as(String email, String... authorities) {
        return user(email).authorities(Arrays.stream(com.kaknnea.pos.testsupport.TestAuthorities.expand(authorities)).map(SimpleGrantedAuthority::new).toList());
    }

    @BeforeEach
    void setUp() throws Exception {
        john = as("cashier@kaknnea.local", "ROLE_CASHIER", "PERM_POS_SALE");
        mary = as("accountant@kaknnea.local", "ROLE_CASHIER", "PERM_POS_SALE");
        boss = as("owner@kaknnea.local", "ROLE_OWNER", "PERM_SHIFT_MANAGE", "PERM_POS_SALE", "PERM_SETTINGS_MANAGE",
                "PERM_REPORTS_VIEW", "PERM_POS_REFUND");
        BusinessSettings settings = businessSettingsRepository.findFirstByOrderByIdAsc().orElseGet(BusinessSettings::new);
        if (settings.getId() == null) {
            settings.setBusinessName("Lifecycle Shop");
            settings.setCurrency("USD");
            settings.setTaxRate(0);
        }
        settings.setRequireShiftForSales(true);
        settings.setTaxEnabled(true);
        settings.setLoyaltyEnabled(false);
        businessSettingsRepository.saveAndFlush(settings);
        Store store = storeRepository.findAll().stream().findFirst().orElseGet(() -> {
            Store s = new Store();
            s.setName("Store A");
            return storeRepository.save(s);
        });
        String code = "LC-" + UUID.randomUUID().toString().substring(0, 6);
        String body = mockMvc.perform(post("/api/registers").with(com.kaknnea.pos.testsupport.SystemAdminCaller.systemAdmin()).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"storeId\":%d,\"code\":\"%s\",\"name\":\"%s\"}".formatted(store.getId(), code, code)))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        reg = ((Number) JsonPath.read(body, "$.id")).longValue();
        category = new Category();
        category.setNameEn("Lifecycle");
        category.setNameKm("Lifecycle");
        category.setActive(true);
        category = categoryRepository.save(category);
    }

    // ── helpers ──────────────────────────────────────────────────────────

    private long open(RequestPostProcessor who, String cash) throws Exception {
        String body = mockMvc.perform(post("/api/shifts/open").with(who).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"openingCash\":%s,\"registerId\":%d}".formatted(cash, reg)))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(body, "$.id")).longValue();
    }

    private String close(RequestPostProcessor who, long shift, String count) throws Exception {
        return mockMvc.perform(post("/api/shifts/{id}/close", shift).with(who).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"closingCash\":" + count + "}"))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
    }

    private ResultActions approve(RequestPostProcessor who, long shift) throws Exception {
        return mockMvc.perform(post("/api/shifts/{id}/approve-variance", shift).with(who)
                .contentType(MediaType.APPLICATION_JSON).content("{" + MANAGER_CREDS + ",\"note\":\"counted twice\"}"));
    }

    private ResultActions reject(RequestPostProcessor who, long shift, String reason) throws Exception {
        String reasonPart = reason == null ? "" : ",\"reason\":\"" + reason + "\"";
        return mockMvc.perform(post("/api/shifts/{id}/reject-variance", shift).with(who)
                .contentType(MediaType.APPLICATION_JSON).content("{" + MANAGER_CREDS + reasonPart + "}"));
    }

    private Product product(String price) {
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("LC-" + sfx);
        p.setBarcode("LCBC-" + sfx);
        p.setNameEn("Item " + sfx);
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

    private long cashSale(RequestPostProcessor who, String price) throws Exception {
        Product p = product(price);
        String body = mockMvc.perform(post("/api/pos/sales").with(who).contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"lines\": [ { \"productId\": %d, \"quantity\": 1 } ] }".formatted(p.getId())))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        long id = ((Number) JsonPath.read(body, "$.id")).longValue();
        mockMvc.perform(post("/api/pos/sales/{id}/pay", id).with(who).header("X-Register-Id", reg)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"payments\":[{\"method\":\"CASH\",\"amount\":%s}]}".formatted(price)))
                .andExpect(status().isOk());
        return id;
    }

    private List<Map<String, Object>> events(long shift) throws Exception {
        entityManager.flush();
        entityManager.clear();
        String body = mockMvc.perform(get("/api/shifts/{id}/cash-events", shift).with(boss))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return JsonPath.read(body, "$");
    }

    private double num(String json, String path) {
        return ((Number) JsonPath.read(json, path)).doubleValue();
    }

    // ── variance threshold ───────────────────────────────────────────────

    @Test
    void aCountWithinTenIsClosedAndAboveTenWaitsForApproval() throws Exception {
        long exact = open(john, "100");
        String closed = close(john, exact, "110.00"); // variance +10.00: not above the threshold
        assertEquals("CLOSED", JsonPath.read(closed, "$.status"));
        assertEquals(10.0, num(closed, "$.variance"), 0.001);
        assertNotNull(JsonPath.read(closed, "$.closedAt"));

        long over = open(john, "100");
        String pending = close(john, over, "110.01"); // +10.01
        assertEquals("PENDING_APPROVAL", JsonPath.read(pending, "$.status"));
        assertNull(JsonPath.read(pending, "$.closedAt")); // not closed yet

        approve(boss, over).andExpect(status().isOk()); // the pending shift holds the register until decided
        long lowShift = open(mary, "100");
        String negative = close(mary, lowShift, "89.00"); // -11: the sign does not matter
        assertEquals("PENDING_APPROVAL", JsonPath.read(negative, "$.status"));
        assertEquals(-11.0, num(negative, "$.variance"), 0.001);
    }

    @Test
    void thePrecheckAnswersExpectedVarianceAndApprovalFromTheServer() throws Exception {
        long shift = open(john, "100");
        cashSale(john, "50"); // expected 150
        String live = mockMvc.perform(get("/api/shifts/active").with(john).header("X-Register-Id", reg))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        assertEquals(150.0, num(live, "$.expectedCash"), 0.001); // an open shift shows its live expected cash

        String preview = mockMvc.perform(get("/api/shifts/{id}/close-precheck", shift).with(john).param("closingCash", "165"))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        assertEquals(150.0, num(preview, "$.expectedCash"), 0.001);
        assertEquals(15.0, num(preview, "$.variance"), 0.001);
        assertEquals(10.0, num(preview, "$.varianceThreshold"), 0.001);
        assertEquals(true, JsonPath.read(preview, "$.requiresApproval"));
        String fine = mockMvc.perform(get("/api/shifts/{id}/close-precheck", shift).with(john).param("closingCash", "150"))
                .andReturn().getResponse().getContentAsString();
        assertEquals(false, JsonPath.read(fine, "$.requiresApproval"));
        assertEquals("OPEN", JsonPath.read(mockMvc.perform(get("/api/shifts/active").with(john).header("X-Register-Id", reg))
                .andReturn().getResponse().getContentAsString(), "$.status")); // a preview closes nothing
    }

    // ── pending approval locks the register ──────────────────────────────

    @Test
    void aPendingShiftIsVisibleToTheCashierAndLocksItsRegister() throws Exception {
        long shift = open(john, "100");
        close(john, shift, "300");

        // the cashier (and anyone at that register) is told about the pending shift, not "no shift"
        String active = mockMvc.perform(get("/api/shifts/active").with(john)).andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        assertEquals("PENDING_APPROVAL", JsonPath.read(active, "$.status"));
        assertEquals(shift, ((Number) JsonPath.read(active, "$.id")).longValue());
        String atRegister = mockMvc.perform(get("/api/shifts/active").with(mary).header("X-Register-Id", reg))
                .andReturn().getResponse().getContentAsString();
        assertEquals(shift, ((Number) JsonPath.read(atRegister, "$.id")).longValue());

        // nothing moves on it
        mockMvc.perform(post("/api/shifts/open").with(mary).contentType(MediaType.APPLICATION_JSON)
                .content("{\"openingCash\":1,\"registerId\":%d}".formatted(reg))).andExpect(status().is4xxClientError());
        mockMvc.perform(post("/api/shifts/{id}/cash-events", shift).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"type\":\"CASH_IN\",\"amount\":5,\"reason\":\"x\"}")).andExpect(status().is4xxClientError());
        Product p = product("20");
        String sale = mockMvc.perform(post("/api/pos/sales").with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{ \"lines\": [ { \"productId\": %d, \"quantity\": 1 } ] }".formatted(p.getId())))
                .andReturn().getResponse().getContentAsString();
        long saleId = ((Number) JsonPath.read(sale, "$.id")).longValue();
        mockMvc.perform(post("/api/pos/sales/{id}/pay", saleId).with(john).header("X-Register-Id", reg)
                .contentType(MediaType.APPLICATION_JSON).content("{\"payments\":[{\"method\":\"CASH\",\"amount\":20}]}"))
                .andExpect(status().is4xxClientError());
        assertEquals(0, events(shift).stream().filter(e -> "SALE_CASH".equals(e.get("type"))).count());
    }

    // ── manager approval ─────────────────────────────────────────────────

    @Test
    void approvalClosesThePendingShiftAndKeepsEverythingTheCashierCounted() throws Exception {
        long shift = open(john, "100");
        cashSale(john, "50"); // expected 150
        String pending = close(john, shift, "170"); // +20
        assertEquals(150.0, num(pending, "$.expectedCash"), 0.001);

        // the manager sees it with the cashier, register and figures
        String list = mockMvc.perform(get("/api/shifts/pending-approval").with(boss)).andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        assertEquals(1, ((List<?>) JsonPath.read(list, "$[?(@.id==" + shift + ")]")).size());
        assertNotNull(JsonPath.read(pending, "$.openedByName"));
        assertEquals(String.valueOf((Object) JsonPath.read(pending, "$.openedByName")),
                String.valueOf(((List<?>) JsonPath.read(list, "$[?(@.id==" + shift + ")].openedByName")).get(0)));

        String approved = approve(boss, shift).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        assertEquals("CLOSED", JsonPath.read(approved, "$.status"));
        assertEquals(170.0, num(approved, "$.closingCash"), 0.001);   // the cashier's count survives
        assertEquals(150.0, num(approved, "$.expectedCash"), 0.001);
        assertEquals(20.0, num(approved, "$.variance"), 0.001);
        assertEquals(String.valueOf((Object) JsonPath.read(pending, "$.closedByName")),
                String.valueOf((Object) JsonPath.read(approved, "$.closedByName"))); // cashier stays closer
        assertNotNull(JsonPath.read(approved, "$.approvedByName"));
        assertNotNull(JsonPath.read(approved, "$.approvedAt"));
        assertNotNull(JsonPath.read(approved, "$.closedAt"));
        assertEquals("counted twice", JsonPath.read(approved, "$.approvalNote"));

        // CLOSE_SHIFT is recorded, and it is a lifecycle record: expected cash is still 150
        var closeEvents = events(shift).stream().filter(e -> "CLOSE_SHIFT".equals(e.get("type"))).toList();
        assertEquals(1, closeEvents.size());
        assertEquals(170.0, ((Number) closeEvents.get(0).get("amount")).doubleValue(), 0.001);
        String summary = mockMvc.perform(get("/api/reports/shift-summary").with(boss).param("shiftId", String.valueOf(shift)))
                .andReturn().getResponse().getContentAsString();
        assertEquals(150.0, num(summary, "$.expectedCash"), 0.001);

        // the register is free again, and a second decision is refused
        open(mary, "10");
        approve(boss, shift).andExpect(status().isBadRequest());
        reject(boss, shift, "too late").andExpect(status().isBadRequest());
    }

    @Test
    void aDirectCloseStillWritesItsCloseShiftEventOnce() throws Exception {
        long shift = open(john, "100");
        close(john, shift, "100");
        assertEquals(1, events(shift).stream().filter(e -> "CLOSE_SHIFT".equals(e.get("type"))).count());
    }

    // ── rejection / recount ──────────────────────────────────────────────

    @Test
    void rejectingReopensTheShiftForARecountAndKeepsTheRejectedAttemptInTheAuditLog() throws Exception {
        long shift = open(john, "100");
        cashSale(john, "50"); // expected 150
        close(john, shift, "170"); // +20 -> pending

        reject(boss, shift, null).andExpect(status().isBadRequest());   // a reason is required
        reject(boss, shift, "   ").andExpect(status().isBadRequest());
        String reopened = reject(boss, shift, "Count the coins again").andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();

        assertEquals("OPEN", JsonPath.read(reopened, "$.status"));
        assertNull(JsonPath.read(reopened, "$.closingCash"));
        assertNull(JsonPath.read(reopened, "$.variance"));
        assertNull(JsonPath.read(reopened, "$.closedAt"));
        assertTrue(((String) JsonPath.read(reopened, "$.approvalNote")).contains("Count the coins again"));
        assertEquals(150.0, num(reopened, "$.expectedCash"), 0.001); // live again

        entityManager.flush();
        var entry = auditLogRepository.findTop500ByOrderByCreatedAtDesc().stream()
                .filter(a -> "SHIFT_CLOSE_REJECTED".equals(a.getAction()) && String.valueOf(shift).equals(a.getEntityId()))
                .findFirst().orElseThrow();
        assertNotNull(entry.getActor());
        assertTrue(entry.getBeforeJson().contains("170"), entry.getBeforeJson());   // the rejected count
        assertTrue(entry.getBeforeJson().contains("150"), entry.getBeforeJson());   // expected at that time
        assertTrue(entry.getBeforeJson().contains("Count the coins again"), entry.getBeforeJson());
        assertNotNull(entry.getCreatedAt());

        // it is a normal open shift again: it takes sales and can be counted and closed
        cashSale(john, "10"); // expected 160
        assertEquals("OPEN", JsonPath.read(mockMvc.perform(get("/api/shifts/active").with(john).header("X-Register-Id", reg))
                .andReturn().getResponse().getContentAsString(), "$.status"));
        String closed = close(john, shift, "160");
        assertEquals("CLOSED", JsonPath.read(closed, "$.status"));
        assertEquals(0.0, num(closed, "$.variance"), 0.001);
    }

    @Test
    void approvalAndRejectionAreAuditedWithWhoAndWhat() throws Exception {
        long s1 = open(john, "100");
        close(john, s1, "300");
        approve(boss, s1).andExpect(status().isOk());
        entityManager.flush();
        var approvedEntry = auditLogRepository.findTop500ByOrderByCreatedAtDesc().stream()
                .filter(a -> "SHIFT_VARIANCE_APPROVED".equals(a.getAction()) && String.valueOf(s1).equals(a.getEntityId()))
                .findFirst().orElseThrow();
        assertNotNull(approvedEntry.getActor());
        assertTrue(approvedEntry.getAfterJson().contains("200"), approvedEntry.getAfterJson()); // the variance
    }

    // ── who may decide ───────────────────────────────────────────────────

    @Test
    void aCashierCannotApproveRejectOrListPendingShifts() throws Exception {
        long shift = open(john, "100");
        close(john, shift, "300");
        approve(john, shift).andExpect(status().isForbidden());
        reject(john, shift, "no").andExpect(status().isForbidden());
        approve(mary, shift).andExpect(status().isForbidden());
        mockMvc.perform(get("/api/shifts/pending-approval").with(john)).andExpect(status().isForbidden());
    }

    @Test
    void aShiftManagePermissionHolderMayDecide() throws Exception {
        long shift = open(john, "100");
        close(john, shift, "300");
        RequestPostProcessor shiftManager = as("accountant@kaknnea.local", "ROLE_CASHIER", "PERM_SHIFT_MANAGE");
        mockMvc.perform(get("/api/shifts/pending-approval").with(shiftManager)).andExpect(status().isOk());
        reject(shiftManager, shift, "recount please").andExpect(status().isOk());
    }

    @Test
    void theApproverMustPresentManagerCredentials() throws Exception {
        long shift = open(john, "100");
        close(john, shift, "300");
        mockMvc.perform(post("/api/shifts/{id}/approve-variance", shift).with(boss).contentType(MediaType.APPLICATION_JSON)
                .content("{\"managerEmail\":\"cashier@kaknnea.local\",\"password\":\"Password123!\"}"))
                .andExpect(status().isBadRequest()); // a cashier's credentials are not a manager's
        mockMvc.perform(post("/api/shifts/{id}/approve-variance", shift).with(boss).contentType(MediaType.APPLICATION_JSON)
                .content("{\"managerEmail\":\"manager@kaknnea.local\",\"password\":\"wrong\"}"))
                .andExpect(status().isBadRequest());
        assertEquals("PENDING_APPROVAL", JsonPath.read(mockMvc.perform(get("/api/shifts/active").with(john))
                .andReturn().getResponse().getContentAsString(), "$.status"));
    }

    @Test
    void aCashierClosesOnlyTheirOwnShift() throws Exception {
        long johns = open(john, "100");
        mockMvc.perform(post("/api/shifts/{id}/close", johns).with(mary).contentType(MediaType.APPLICATION_JSON)
                .content("{\"closingCash\":100}")).andExpect(status().isForbidden());
        // a manager may too - but as an override with their credentials and a reason (see ShiftForceCloseIntegrationTest)
        mockMvc.perform(post("/api/shifts/{id}/close", johns).with(boss).contentType(MediaType.APPLICATION_JSON)
                .content("{\"closingCash\":100,\"managerEmail\":\"manager@kaknnea.local\","
                        + "\"managerPassword\":\"Password123!\",\"overrideReason\":\"handover\"}"))
                .andExpect(status().isOk());
    }

    @Test
    void theSameCashierMayHoldShiftsOnDifferentRegisters() throws Exception {
        String code = "LC2-" + UUID.randomUUID().toString().substring(0, 6);
        Long storeId = storeRepository.findAll().get(0).getId();
        Long other = ((Number) JsonPath.read(mockMvc.perform(post("/api/registers").with(com.kaknnea.pos.testsupport.SystemAdminCaller.systemAdmin())
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"storeId\":%d,\"code\":\"%s\",\"name\":\"x\"}".formatted(storeId, code)))
                .andReturn().getResponse().getContentAsString(), "$.id")).longValue();
        long a = open(john, "100");
        String b = mockMvc.perform(post("/api/shifts/open").with(john).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"openingCash\":100,\"registerId\":%d}".formatted(other)))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        assertFalse(a == ((Number) JsonPath.read(b, "$.id")).longValue());
    }
}
