package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Customer;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.testsupport.AsSeededRole;
import com.kaknnea.pos.testsupport.LegacyAuthorityExpansion;
import java.math.BigDecimal;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * Customers & Loyalty, the granular permissions (V195): every guard accepts the new permission OR its legacy equivalents. Field-level split on the
 * customer form: the credit limit (0 = unlimited) and the credit hold are NOT part of "add / edit customer" - changing them needs
 * CUSTOMERS_CREDIT_LIMIT_MANAGE / CUSTOMERS_CREDIT_HOLD_MANAGE (or CUSTOMER_CREDIT_MANAGE), whatever else the caller may do. Mock users hold ONLY the
 * listed permissions (no role is sent, so nothing is inherited from it).
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class CustomerGranularPermissionsIntegrationTest {

    private static final String JSON = MediaType.APPLICATION_JSON_VALUE;
    private static final AtomicInteger SEQ = new AtomicInteger();
    private static final String REWARD = "{\"nameEn\":\"Reward\",\"pointsCost\":10,\"discountType\":\"FIXED\",\"discountValue\":1}";

    @Autowired private MockMvc mockMvc;
    @Autowired private CustomerRepository customerRepository;

    private static RequestPostProcessor as(String... permissions) {
        return user("customers@kaknnea.local").authorities(Arrays.stream(permissions).map(p -> new SimpleGrantedAuthority("PERM_" + p)).toList());
    }

    private int send(MockHttpServletRequestBuilder request, RequestPostProcessor who, String body) throws Exception {
        return mockMvc.perform(request.with(who).contentType(JSON).content(body)).andReturn().getResponse().getStatus();
    }

    private int status(String path, RequestPostProcessor who) throws Exception {
        return mockMvc.perform(get(path).with(who)).andReturn().getResponse().getStatus();
    }

    /** Allowed = the guard let the call through (the call itself may then answer 400 / 404 for the made-up id). */
    private void assertAllowed(int status, String what) {
        assertTrue(status != 403 && status != 401, what + " should be allowed but was " + status);
    }

    private void assertDenied(int status, String what) {
        assertEquals(403, status, what);
    }

    private static String customerJson(String name, String extra) {
        return "{\"code\":\"GRN" + SEQ.incrementAndGet() + "\",\"displayName\":\"" + name + "\",\"nameEn\":\"" + name + "\"" + (extra.isEmpty() ? "" : "," + extra) + "}";
    }

    private long create(String name, String extra) throws Exception {
        String json = mockMvc.perform(post("/api/customers").with(as("CUSTOMER_MANAGE", "CUSTOMER_CREDIT_MANAGE")).contentType(JSON)
                .content(customerJson(name, extra))).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(json, "$.id")).longValue();
    }

    private Customer stored(long id) {
        return customerRepository.findById(id).orElseThrow();
    }

    private static String edit(String name, String extra) {
        return "{\"displayName\":\"" + name + "\",\"nameEn\":\"" + name + "\"" + (extra.isEmpty() ? "" : "," + extra) + "}";
    }

    // ── credit limit: the field-level split ─────────────────────────────

    @Test
    void creatingACustomerWithACreditLimitNeedsTheLimitPermission() throws Exception {
        long before = customerRepository.count();
        assertDenied(send(post("/api/customers"), as("CUSTOMERS_LIST_CREATE"), customerJson("Limited", "\"creditLimit\":500")), "create + limit without the limit right");
        assertEquals(before, customerRepository.count(), "nothing was saved by the refused call");
        // no limit sent, or 0: an ordinary customer
        assertAllowed(send(post("/api/customers"), as("CUSTOMERS_LIST_CREATE"), customerJson("Plain", "")), "create without a limit");
        assertAllowed(send(post("/api/customers"), as("CUSTOMERS_LIST_CREATE"), customerJson("Zero", "\"creditLimit\":0")), "create with limit 0");
        // with the right
        assertEquals(200, send(post("/api/customers"), as("CUSTOMERS_LIST_CREATE", "CUSTOMERS_CREDIT_LIMIT_MANAGE"), customerJson("A", "\"creditLimit\":500")));
        assertEquals(200, send(post("/api/customers"), as("CUSTOMER_MANAGE", "CUSTOMER_CREDIT_MANAGE"), customerJson("B", "\"creditLimit\":500")));
        // the register permissions create a customer, but never with a limit; the legacy till permission neither
        assertAllowed(send(post("/api/customers"), as("POS_REGISTER_SELL"), customerJson("Cart", "")), "register sell creates");
        assertAllowed(send(post("/api/customers"), as("POS_REGISTER_PAY_LATER"), customerJson("Cart2", "")), "register pay-later creates");
        assertDenied(send(post("/api/customers"), as("POS_REGISTER_PAY_LATER"), customerJson("Cart3", "\"creditLimit\":500")), "pay-later + limit");
        assertDenied(send(post("/api/customers"), as("POS_SALE"), customerJson("Cart4", "\"creditLimit\":500")), "POS_SALE + limit");
    }

    @Test
    void changingACreditLimitNeedsTheLimitPermission_andALiftedLimitIsNotStored() throws Exception {
        long id = create("Credit Customer", "\"creditLimit\":500");
        assertEquals(0, new BigDecimal("500").compareTo(stored(id).getCreditLimit()));
        String path = "/api/customers/" + id;
        // 0 means unlimited: lifting the limit is exactly what the edit right alone must not do
        assertDenied(send(put(path), as("CUSTOMERS_LIST_EDIT"), edit("Credit Customer", "\"creditLimit\":0")), "lift to unlimited");
        assertDenied(send(put(path), as("CUSTOMER_MANAGE"), edit("Credit Customer", "\"creditLimit\":99999")), "raise");
        assertDenied(send(put(path), as("POS_SALE"), edit("Credit Customer", "\"creditLimit\":99999")), "raise with POS_SALE");
        assertEquals(0, new BigDecimal("500").compareTo(stored(id).getCreditLimit()), "the limit is untouched");
        // the same value (compared as a number) is not a change: a form that re-sends everything can still rename
        assertEquals(200, send(put(path), as("CUSTOMERS_LIST_EDIT"), edit("Renamed", "\"creditLimit\":500.00")));
        assertEquals("Renamed", stored(id).getDisplayName());
        // a field that is not sent leaves the limit alone (it used to reset it to 0, i.e. unlimited)
        assertEquals(200, send(put(path), as("CUSTOMERS_LIST_EDIT"), edit("Renamed again", "")));
        assertEquals(0, new BigDecimal("500").compareTo(stored(id).getCreditLimit()), "an omitted limit is not a reset");
        // with the right, new or legacy
        assertEquals(200, send(put(path), as("CUSTOMERS_LIST_EDIT", "CUSTOMERS_CREDIT_LIMIT_MANAGE"), edit("Renamed again", "\"creditLimit\":750")));
        assertEquals(0, new BigDecimal("750").compareTo(stored(id).getCreditLimit()));
        assertEquals(200, send(put(path), as("CUSTOMER_MANAGE", "CUSTOMER_CREDIT_MANAGE"), edit("Renamed again", "\"creditLimit\":0")));
        assertEquals(0, BigDecimal.ZERO.compareTo(stored(id).getCreditLimit()));
        // the limit permission alone does not open the edit endpoint
        assertDenied(send(put(path), as("CUSTOMERS_CREDIT_LIMIT_MANAGE"), edit("X", "\"creditLimit\":1")), "limit right without edit");
    }

    /** The seeded cashier (CUSTOMER_MANAGE + POS_SALE + the V195 grants): may add and edit customers, may not touch a credit limit. */
    @Test
    @AsSeededRole("CASHIER")
    void theSeededCashierCannotRaiseOrLiftACreditLimit() throws Exception {
        long id = create("Cashier's Customer", "\"creditLimit\":500");
        String path = "/api/customers/" + id;
        assertEquals(403, mockMvc.perform(put(path).contentType(JSON).content(edit("Cashier's Customer", "\"creditLimit\":0"))).andReturn().getResponse().getStatus());
        assertEquals(403, mockMvc.perform(put(path).contentType(JSON).content(edit("Cashier's Customer", "\"creditLimit\":1000000"))).andReturn().getResponse().getStatus());
        assertEquals(403, mockMvc.perform(post("/api/customers").contentType(JSON).content(customerJson("New", "\"creditLimit\":100"))).andReturn().getResponse().getStatus());
        assertEquals(0, new BigDecimal("500").compareTo(stored(id).getCreditLimit()), "the limit is still 500");
        // ... but the ordinary work goes through
        assertEquals(200, mockMvc.perform(put(path).contentType(JSON).content(edit("Renamed by cashier", "\"phone\":\"012 345\""))).andReturn().getResponse().getStatus());
        assertEquals(200, mockMvc.perform(post("/api/customers").contentType(JSON).content(customerJson("Walk-in", ""))).andReturn().getResponse().getStatus());
        assertEquals(0, new BigDecimal("500").compareTo(stored(id).getCreditLimit()));
    }

    // ── credit hold: the field-level split ──────────────────────────────

    @Test
    void theCreditHoldNeedsItsOwnPermission() throws Exception {
        assertDenied(send(post("/api/customers"), as("CUSTOMERS_LIST_CREATE"), customerJson("Held", "\"creditHold\":true")), "create on hold");
        long id = create("Hold Customer", "");
        String path = "/api/customers/" + id;
        assertFalse(stored(id).isCreditHold());
        assertDenied(send(put(path), as("CUSTOMERS_LIST_EDIT", "CUSTOMERS_CREDIT_LIMIT_MANAGE"), edit("Hold Customer", "\"creditHold\":true")), "hold without the hold right");
        assertFalse(stored(id).isCreditHold());
        // sending the current value (false) is not a change
        assertEquals(200, send(put(path), as("CUSTOMERS_LIST_EDIT"), edit("Hold Customer", "\"creditHold\":false")));
        // with the right: put on hold, then release
        mockMvc.perform(put(path).with(as("CUSTOMERS_LIST_EDIT", "CUSTOMERS_CREDIT_HOLD_MANAGE")).contentType(JSON).content(edit("Hold Customer", "\"creditHold\":true")))
                .andReturn();
        assertTrue(stored(id).isCreditHold(), "held");
        assertDenied(send(put(path), as("CUSTOMERS_LIST_EDIT"), edit("Hold Customer", "\"creditHold\":false")), "release without the hold right");
        assertTrue(stored(id).isCreditHold());
        // a field that is not sent leaves the hold alone
        assertEquals(200, send(put(path), as("CUSTOMERS_LIST_EDIT"), edit("Hold Customer 2", "")));
        assertTrue(stored(id).isCreditHold());
        assertEquals(200, send(put(path), as("CUSTOMER_MANAGE", "CUSTOMER_CREDIT_MANAGE"), edit("Hold Customer 2", "\"creditHold\":false")));
        assertFalse(stored(id).isCreditHold(), "released with the legacy credit permission");
    }

    // ── customer endpoints ──────────────────────────────────────────────

    private static final List<String> READERS = List.of("CUSTOMERS_LIST_VIEW", "POS_REGISTER_VIEW", "POS_REGISTER_SELL", "POS_REGISTER_PAY",
            "POS_REGISTER_PAY_LATER", "POS_RECEIPTS_VIEW", "CUSTOMER_VIEW", "CUSTOMER_MANAGE", "POS_SALE");

    @Test
    void theCustomerReadsAreShared_theRegisterPermissionsCanPickACustomer() throws Exception {
        for (String path : List.of("/api/customers", "/api/customers/search?q=a", "/api/customers/999999")) {
            for (String p : READERS) {
                assertAllowed(status(path, as(p)), path + " as " + p);
            }
            assertDenied(status(path, as("CUSTOMERS_CREDIT_VIEW")), path + " as the credit view");
            assertDenied(status(path, as("CUSTOMERS_LOYALTY_VIEW")), path + " as the loyalty view");
            assertDenied(status(path, as("SETTINGS_MANAGE")), path + " as an unrelated right");
            assertDenied(status(path, as()), path + " with nothing");
        }
    }

    @Test
    void historyAndSalesBelongToTheCustomerListView() throws Exception {
        for (String path : List.of("/api/customers/999999/history", "/api/customers/999999/sales")) {
            for (String p : List.of("CUSTOMERS_LIST_VIEW")) {
                assertAllowed(status(path, as(p)), path + " as " + p);
            }
            assertDenied(status(path, as("POS_REGISTER_VIEW")), path + " as a register view");
            assertDenied(status(path, as("CUSTOMERS_CREDIT_VIEW")), path + " as the credit view");
        }
    }

    @Test
    void deleteNeedsTheDeletePermission_orTheLegacyCustomerManage() throws Exception {
        assertAllowed(mockMvc.perform(delete("/api/customers/999999").with(as("CUSTOMERS_LIST_DELETE"))).andReturn().getResponse().getStatus(), "delete right");
        // the legacy CUSTOMER_MANAGE fallback was purged (11.3): a principal that carries only the legacy name opens nothing
        assertDenied(mockMvc.perform(delete("/api/customers/999999").with(as("CUSTOMER_MANAGE", LegacyAuthorityExpansion.NO_EXPANSION))).andReturn().getResponse().getStatus(), "legacy manage alone");
        for (String p : List.of("CUSTOMERS_LIST_EDIT", "CUSTOMERS_LIST_CREATE", "CUSTOMERS_LIST_VIEW", "POS_REGISTER_SELL")) {
            assertDenied(mockMvc.perform(delete("/api/customers/999999").with(as(p))).andReturn().getResponse().getStatus(), "delete as " + p);
        }
    }

    @Test
    void editNeedsEditOrCustomerManageOrTheLegacyTillPermission() throws Exception {
        for (String p : List.of("CUSTOMERS_LIST_EDIT")) {
            assertAllowed(send(put("/api/customers/999999"), as(p), edit("X", "")), "edit as " + p);
        }
        for (String p : List.of("CUSTOMERS_LIST_CREATE", "CUSTOMERS_LIST_VIEW", "POS_REGISTER_SELL", "POS_REGISTER_PAY_LATER")) {
            assertDenied(send(put("/api/customers/999999"), as(p), edit("X", "")), "edit as " + p);
        }
    }

    // ── credit endpoints ────────────────────────────────────────────────

    @Test
    void collectingPaymentNeedsCollectOrCreditManageOrPosSale_onEveryPath() throws Exception {
        // valid bodies: the body is validated BEFORE the permission is checked, so an empty one would answer 400 to everybody
        record Path(String url, String body) {}
        List<Path> paths = List.of(
                new Path("/api/customers/999999/repayments", "{\"amount\":10,\"paymentMethod\":\"CASH\"}"),
                new Path("/api/customers/999999/collections/preview", "{\"amount\":10}"),
                new Path("/api/customers/999999/collections", "{\"amount\":10,\"paymentMethod\":\"CASH\"}"),
                new Path("/api/pos/sales/999999/repayments", "{\"amount\":10,\"method\":\"CASH\"}"));
        for (Path path : paths) {
            for (String p : List.of("CUSTOMERS_CREDIT_COLLECT", "CUSTOMER_CREDIT_MANAGE", "POS_SALE")) {
                assertAllowed(send(post(path.url()), as(p), path.body()), path.url() + " as " + p);
            }
            for (String p : List.of("CUSTOMERS_CREDIT_ADJUST", "CUSTOMERS_CREDIT_OPENING_BALANCE", "CUSTOMERS_CREDIT_VIEW", "CUSTOMERS_LIST_EDIT", "POS_REGISTER_PAY")) {
                assertDenied(send(post(path.url()), as(p), path.body()), path.url() + " as " + p);
            }
        }
    }

    @Test
    void openingBalanceAndNotesHaveTheirOwnPermissions() throws Exception {
        for (String p : List.of("CUSTOMERS_CREDIT_OPENING_BALANCE", "CUSTOMER_CREDIT_MANAGE")) {
            assertAllowed(send(post("/api/customers/999999/opening-balance"), as(p), "{\"amount\":10}"), "opening balance as " + p);
        }
        for (String p : List.of("CUSTOMERS_CREDIT_COLLECT", "CUSTOMERS_CREDIT_ADJUST", "CUSTOMERS_CREDIT_LIMIT_MANAGE", "POS_SALE", "CUSTOMER_MANAGE")) {
            assertDenied(send(post("/api/customers/999999/opening-balance"), as(p), "{\"amount\":10}"), "opening balance as " + p);
        }
        for (String p : List.of("CUSTOMERS_CREDIT_ADJUST", "CUSTOMER_CREDIT_MANAGE")) {
            assertAllowed(send(post("/api/customers/999999/adjustments"), as(p), "{\"amount\":10}"), "adjustment as " + p);
        }
        for (String p : List.of("CUSTOMERS_CREDIT_COLLECT", "CUSTOMERS_CREDIT_OPENING_BALANCE", "CUSTOMERS_CREDIT_LIMIT_MANAGE", "POS_SALE", "CUSTOMER_MANAGE")) {
            assertDenied(send(post("/api/customers/999999/adjustments"), as(p), "{\"amount\":10}"), "adjustment as " + p);
        }
    }

    @Test
    void theLedgerAndTheAdjustmentListAreCreditViews() throws Exception {
        for (String path : List.of("/api/customers/999999/credit-ledger", "/api/customers/999999/adjustments")) {
            for (String p : List.of("CUSTOMERS_CREDIT_VIEW")) {
                assertAllowed(status(path, as(p)), path + " as " + p);
            }
            assertDenied(status(path, as("CUSTOMERS_LIST_VIEW")), path + " as the list view");
            assertDenied(status(path, as("CUSTOMERS_LOYALTY_VIEW")), path + " as the loyalty view");
        }
        for (String p : List.of("CUSTOMERS_CREDIT_VIEW", "REPORTS_FINANCE_VIEW")) {
            assertAllowed(status("/api/finance/ar-summary", as(p)), "ar-summary as " + p);
        }
        assertDenied(status("/api/finance/ar-summary", as("CUSTOMERS_LOYALTY_VIEW")), "ar-summary as the loyalty view");
        assertDenied(status("/api/finance/ar-summary", as("CUSTOMERS_LIST_VIEW")), "ar-summary as the list view");
    }

    // ── loyalty and rewards ─────────────────────────────────────────────

    @Test
    void theRewardListIsSharedWithTheRegister() throws Exception {
        for (String p : List.of("CUSTOMERS_REWARDS_VIEW", "CUSTOMERS_LOYALTY_VIEW", "POS_REGISTER_PAY", "POS_REGISTER_VIEW")) {
            assertEquals(200, status("/api/loyalty/rewards", as(p)), "rewards as " + p);
        }
        for (String p : List.of("POS_REGISTER_SELL", "CUSTOMERS_CREDIT_VIEW", "CUSTOMERS_LIST_VIEW", "CUSTOMERS_REWARDS_MANAGE")) {
            assertDenied(status("/api/loyalty/rewards", as(p)), "rewards as " + p);
        }
    }

    @Test
    void thePointsBalanceIsSharedWithTheRegister() throws Exception {
        String path = "/api/loyalty/customers/999999/points";
        for (String p : List.of("CUSTOMERS_LOYALTY_VIEW", "POS_REGISTER_VIEW", "POS_REGISTER_SELL", "POS_REGISTER_PAY", "POS_REGISTER_PAY_LATER",
                "POS_RECEIPTS_VIEW")) {
            assertAllowed(status(path, as(p)), "points as " + p);
        }
        for (String p : List.of("CUSTOMERS_REWARDS_VIEW", "CUSTOMERS_CREDIT_VIEW", "CUSTOMERS_LOYALTY_ADJUST_POINTS")) {
            assertDenied(status(path, as(p)), "points as " + p);
        }
    }

    @Test
    void rewardsAndPointAdjustmentsAreManagedWithTheirOwnPermissionOrLoyaltyManage() throws Exception {
        for (String p : List.of("CUSTOMERS_REWARDS_MANAGE", "LOYALTY_MANAGE")) {
            assertAllowed(send(post("/api/loyalty/rewards"), as(p), REWARD), "create reward as " + p);
            assertAllowed(send(put("/api/loyalty/rewards/999999"), as(p), REWARD), "edit reward as " + p);
        }
        for (String p : List.of("CUSTOMERS_REWARDS_VIEW", "CUSTOMERS_LOYALTY_ADJUST_POINTS", "CUSTOMERS_LOYALTY_VIEW", "POS_SALE", "CUSTOMER_MANAGE")) {
            assertDenied(send(post("/api/loyalty/rewards"), as(p), REWARD), "create reward as " + p);
            assertDenied(send(put("/api/loyalty/rewards/999999"), as(p), REWARD), "edit reward as " + p);
        }
        String adjust = "/api/loyalty/customers/999999/points/adjust";
        for (String p : List.of("CUSTOMERS_LOYALTY_ADJUST_POINTS", "LOYALTY_MANAGE")) {
            assertAllowed(send(post(adjust), as(p), "{\"points\":5,\"reason\":\"x\"}"), "adjust points as " + p);
        }
        for (String p : List.of("CUSTOMERS_REWARDS_MANAGE", "CUSTOMERS_LOYALTY_VIEW", "POS_SALE", "CUSTOMER_MANAGE")) {
            assertDenied(send(post(adjust), as(p), "{\"points\":5,\"reason\":\"x\"}"), "adjust points as " + p);
        }
    }

    // ── POS settings: the loyalty fields ────────────────────────────────

    @Test
    void theLoyaltyFieldsOfPosSettingsAcceptTheRewardsPermissionOrLoyaltyManage() throws Exception {
        assertDenied(send(put("/api/settings/pos"), as("SETTINGS_POS_MANAGE"), "{\"loyaltyEnabled\":false}"), "POS_MANAGE alone");
        assertEquals(200, send(put("/api/settings/pos"), as("SETTINGS_POS_MANAGE", "CUSTOMERS_REWARDS_MANAGE"), "{\"loyaltyEnabled\":false}"));
        assertEquals(200, send(put("/api/settings/pos"), as("SETTINGS_POS_MANAGE", "LOYALTY_MANAGE"), "{\"loyaltyEnabled\":true}"));
        assertDenied(send(put("/api/settings/pos"), as("SETTINGS_POS_MANAGE", "CUSTOMERS_LOYALTY_ADJUST_POINTS"), "{\"loyaltyEnabled\":false}"), "adjusting points is not rewards management");
    }
}
