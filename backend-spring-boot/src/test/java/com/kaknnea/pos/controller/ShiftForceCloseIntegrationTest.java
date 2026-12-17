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
 * Phase 2D: a manager force-closes another cashier's shift. Force-close adds a credential + reason step-up and an
 * audit record; it never relaxes the state machine, the server-side cash maths or the authorisation.
 */
@SpringBootTest
@ExtendWith(SeededUsersStoreAccess.class)
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class ShiftForceCloseIntegrationTest {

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
            settings.setBusinessName("ForceClose Shop");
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
        String code = "FC-" + UUID.randomUUID().toString().substring(0, 6);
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

    private static final String MGR = "\"managerEmail\":\"manager@kaknnea.local\",\"managerPassword\":\"Password123!\"";

    private ResultActions forceClose(RequestPostProcessor who, long shift, String count, String creds, String reason)
            throws Exception {
        String json = "{\"closingCash\":" + count + ",\"forceClose\":true"
                + (creds == null ? "" : "," + creds)
                + (reason == null ? "" : ",\"overrideReason\":\"" + reason + "\"") + "}";
        return mockMvc.perform(post("/api/shifts/{id}/close", shift).with(who)
                .contentType(MediaType.APPLICATION_JSON).content(json));
    }

    private String statusOf(long shift) throws Exception {
        entityManager.flush();
        entityManager.clear();
        String body = mockMvc.perform(get("/api/shifts/history").with(boss)).andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        List<String> s = JsonPath.read(body, "$[?(@.id==" + shift + ")].status");
        return s.get(0);
    }

    private long closeShiftEvents(long shift) throws Exception {
        return events(shift).stream().filter(e -> "CLOSE_SHIFT".equals(e.get("type"))).count();
    }

    private long forceCloseAudits(long shift) {
        entityManager.flush();
        return auditLogRepository.findTop500ByOrderByCreatedAtDesc().stream()
                .filter(a -> "SHIFT_FORCE_CLOSE".equals(a.getAction()) && String.valueOf(shift).equals(a.getEntityId()))
                .count();
    }

    @Test
    void aCashierStillClosesTheirOwnShiftTheNormalWay() throws Exception {
        long shift = open(john, "100");
        String closed = close(john, shift, "100");
        assertEquals("CLOSED", JsonPath.read(closed, "$.status"));
        assertEquals(0, forceCloseAudits(shift)); // not a force-close
    }

    @Test
    void forceCloseOnOwnShiftIsJustANormalClose() throws Exception {
        long shift = open(john, "100");
        // forceClose=true on one's own shift (no in-progress tickets) needs nothing extra and records nothing special
        forceClose(john, shift, "100", null, null).andExpect(status().isOk());
        assertEquals("CLOSED", statusOf(shift));
        assertEquals(0, forceCloseAudits(shift));
    }

    @Test
    void aManagerForceClosesAnotherCashiersShiftAndItIsAudited() throws Exception {
        long shift = open(john, "100");
        cashSale(john, "50"); // expected 150, computed by the server
        String body = forceClose(boss, shift, "155", MGR, "Cashier went home sick")
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();

        assertEquals("CLOSED", JsonPath.read(body, "$.status"));
        assertEquals(155.0, num(body, "$.closingCash"), 0.001);
        assertEquals(150.0, num(body, "$.expectedCash"), 0.001); // server figure
        assertEquals(5.0, num(body, "$.variance"), 0.001);       // server figure
        assertNotNull(JsonPath.read(body, "$.closedAt"));
        assertTrue(((String) JsonPath.read(body, "$.approvalNote")).contains("Cashier went home sick"));
        assertNotNull(JsonPath.read(body, "$.closedByName"));
        assertFalse(((String) JsonPath.read(body, "$.openedByName")).equals(JsonPath.read(body, "$.closedByName")));

        entityManager.flush();
        var entry = auditLogRepository.findTop500ByOrderByCreatedAtDesc().stream()
                .filter(a -> "SHIFT_FORCE_CLOSE".equals(a.getAction()) && String.valueOf(shift).equals(a.getEntityId()))
                .findFirst().orElseThrow();
        assertNotNull(entry.getActor());
        assertNotNull(entry.getCreatedAt());
        String json = entry.getAfterJson();
        assertTrue(json.contains("155"), json);                          // actual cash
        assertTrue(json.contains("150"), json);                          // expected cash
        assertTrue(json.contains("Cashier went home sick"), json);      // reason
        assertTrue(json.contains("forceClosedBy") && json.contains("openedBy") && json.contains("authorisedBy"), json);
        assertTrue(json.contains("CLOSED"), json);
    }

    @Test
    void closeShiftEventRecordsTheCountOnceAndLeavesExpectedCashAlone() throws Exception {
        long shift = open(john, "100");
        cashSale(john, "50");
        forceClose(boss, shift, "150", MGR, "end of day").andExpect(status().isOk());
        assertEquals(1, closeShiftEvents(shift));
        var closeEvent = events(shift).stream().filter(e -> "CLOSE_SHIFT".equals(e.get("type"))).findFirst().orElseThrow();
        assertEquals(150.0, ((Number) closeEvent.get("amount")).doubleValue(), 0.001);
        String shifts = mockMvc.perform(get("/api/shifts/history").with(boss)).andReturn().getResponse().getContentAsString();
        List<Number> expected = JsonPath.read(shifts, "$[?(@.id==" + shift + ")].expectedCash");
        assertEquals(150.0, expected.get(0).doubleValue(), 0.001); // still 100 + 50, CLOSE_SHIFT not added
    }

    @Test
    void aForceCloseRegistersTheSameVariancePolicyAsEveryManagerClose() throws Exception {
        // Existing rule (unchanged): a manager's own close self-approves any variance; force-close does not alter it.
        long shift = open(john, "100");
        String body = forceClose(boss, shift, "300", MGR, "drawer audit").andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        assertEquals("CLOSED", JsonPath.read(body, "$.status"));
        assertEquals(200.0, num(body, "$.variance"), 0.001);
    }

    @Test
    void theRegisterIsFreeAgainAfterAForceClose() throws Exception {
        long shift = open(john, "100");
        mockMvc.perform(post("/api/shifts/open").with(mary).contentType(MediaType.APPLICATION_JSON)
                .content("{\"openingCash\":10,\"registerId\":%d}".formatted(reg))).andExpect(status().isBadRequest());
        forceClose(boss, shift, "100", MGR, "handover").andExpect(status().isOk());
        open(mary, "10"); // available again
    }

    @Test
    void aCashierCannotForceCloseSomeoneElsesShift() throws Exception {
        long shift = open(john, "100");
        forceClose(mary, shift, "100", MGR, "I am not a manager").andExpect(status().isForbidden());
        assertEquals("OPEN", statusOf(shift));
        assertEquals(0, closeShiftEvents(shift));
        assertEquals(0, forceCloseAudits(shift));
    }

    @Test
    void managerCredentialsAndAReasonAreRequired() throws Exception {
        long shift = open(john, "100");
        forceClose(boss, shift, "100", null, "no creds").andExpect(status().isBadRequest());
        forceClose(boss, shift, "100", "\"managerEmail\":\"manager@kaknnea.local\"", "no password").andExpect(status().isBadRequest());
        forceClose(boss, shift, "100", MGR, null).andExpect(status().isBadRequest());
        forceClose(boss, shift, "100", MGR, "   ").andExpect(status().isBadRequest());
        assertEquals("OPEN", statusOf(shift));
        assertEquals(0, closeShiftEvents(shift));
    }

    @Test
    void invalidManagerCredentialsAreRejectedAndNothingChanges() throws Exception {
        long shift = open(john, "100");
        forceClose(boss, shift, "100",
                "\"managerEmail\":\"manager@kaknnea.local\",\"managerPassword\":\"wrong\"", "x")
                .andExpect(status().isBadRequest());
        // a cashier's valid credentials are not a manager's
        forceClose(boss, shift, "100",
                "\"managerEmail\":\"cashier@kaknnea.local\",\"managerPassword\":\"Password123!\"", "x")
                .andExpect(status().isBadRequest());
        forceClose(boss, shift, "100",
                "\"managerEmail\":\"nobody@kaknnea.local\",\"managerPassword\":\"Password123!\"", "x")
                .andExpect(status().isBadRequest());
        assertEquals("OPEN", statusOf(shift));
        assertEquals(0, forceCloseAudits(shift));
    }

    @Test
    void aClosedShiftCannotBeForceClosedAgain() throws Exception {
        long shift = open(john, "100");
        forceClose(boss, shift, "100", MGR, "first").andExpect(status().isOk());
        forceClose(boss, shift, "100", MGR, "second").andExpect(status().isBadRequest());
        assertEquals("CLOSED", statusOf(shift));
        assertEquals(1, closeShiftEvents(shift));
        assertEquals(1, forceCloseAudits(shift));
    }

    @Test
    void forceCloseCannotBypassAPendingApproval() throws Exception {
        long shift = open(john, "100");
        close(john, shift, "300"); // +200 -> PENDING_APPROVAL, register locked
        forceClose(boss, shift, "100", MGR, "skip the approval").andExpect(status().isBadRequest());
        assertEquals("PENDING_APPROVAL", statusOf(shift));
        mockMvc.perform(post("/api/shifts/open").with(mary).contentType(MediaType.APPLICATION_JSON)
                .content("{\"openingCash\":10,\"registerId\":%d}".formatted(reg))).andExpect(status().isBadRequest());
        assertEquals(0, closeShiftEvents(shift));
        // the decision path is unchanged
        approve(boss, shift).andExpect(status().isOk());
        assertEquals("CLOSED", statusOf(shift));
        assertEquals(1, closeShiftEvents(shift));
        assertEquals(0, forceCloseAudits(shift));
    }

    private ResultActions plainClose(RequestPostProcessor who, long shift, String json) throws Exception {
        return mockMvc.perform(post("/api/shifts/{id}/close", shift).with(who)
                .contentType(MediaType.APPLICATION_JSON).content(json));
    }

    @Test
    void aManagerCannotCloseAnotherCashiersShiftByOmittingOrFalsifyingForceClose() throws Exception {
        long shift = open(john, "100");
        plainClose(boss, shift, "{\"closingCash\":100}").andExpect(status().isBadRequest());                       // flag omitted
        plainClose(boss, shift, "{\"closingCash\":100,\"forceClose\":false}").andExpect(status().isBadRequest());  // flag false
        plainClose(boss, shift, "{\"closingCash\":100,\"forceClose\":false," + MGR + "}").andExpect(status().isBadRequest()); // no reason
        plainClose(boss, shift, "{\"closingCash\":100,\"forceClose\":false,\"overrideReason\":\"x\"}").andExpect(status().isBadRequest()); // no creds
        assertEquals("OPEN", statusOf(shift));
        assertEquals(0, closeShiftEvents(shift));
        assertEquals(0, forceCloseAudits(shift));
    }

    @Test
    void withCredentialsAndAReasonForceCloseFalseIsStillAnAuditedOverride() throws Exception {
        // the flag is irrelevant for another cashier's shift: the rule is about whose shift it is
        long shift = open(john, "100");
        plainClose(boss, shift, "{\"closingCash\":100,\"forceClose\":false," + MGR + ",\"overrideReason\":\"handover\"}")
                .andExpect(status().isOk());
        assertEquals("CLOSED", statusOf(shift));
        assertEquals(1, forceCloseAudits(shift));
        assertEquals(1, closeShiftEvents(shift));
    }

    @Test
    void aManagerClosingTheirOwnShiftNeedsNoOverride() throws Exception {
        long shift = open(boss, "100");
        close(boss, shift, "100");
        assertEquals("CLOSED", statusOf(shift));
        assertEquals(0, forceCloseAudits(shift));
    }

    @Test
    void aCashierCannotCloseAnotherCashiersShiftWithForceCloseFalseEither() throws Exception {
        long shift = open(john, "100");
        plainClose(mary, shift, "{\"closingCash\":100,\"forceClose\":false}").andExpect(status().isForbidden());
        assertEquals("OPEN", statusOf(shift));
    }
}
