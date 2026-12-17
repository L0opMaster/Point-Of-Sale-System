package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.repository.StoreRepository;
import java.util.Arrays;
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
 * Settings, the granular permissions (V194): every guard accepts the new permission OR the legacy SETTINGS_MANAGE, except maintenance
 * (SETTINGS_MAINTENANCE_RUN only). Field-level splits inside one endpoint: the POS security fields, the loyalty fields and the approval
 * limits of PUT /pos, the exchange rate of a currency, the limits of the company / store values. The test database has exactly one store, so
 * a caller counts as "may use every store" unless a test adds more; no test here uses the OWNER role (it holds every permission).
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class SettingsGranularPermissionsIntegrationTest {

    private static final String JSON = MediaType.APPLICATION_JSON_VALUE;

    @Autowired private MockMvc mockMvc;
    @Autowired private StoreRepository storeRepository;

    /** A seeded user (the audit trail needs a real one), given ONLY the listed permissions: the role is not sent, so nothing is inherited from it. */
    private static RequestPostProcessor as(String... permissions) {
        return user("owner@kaknnea.local").authorities(Arrays.stream(permissions).map(p -> new SimpleGrantedAuthority("PERM_" + p)).toList());
    }

    private int send(MockHttpServletRequestBuilder request, RequestPostProcessor who, String body) throws Exception {
        return mockMvc.perform(request.with(who).contentType(JSON).content(body)).andReturn().getResponse().getStatus();
    }

    private int status(String path, RequestPostProcessor who) throws Exception {
        return mockMvc.perform(get(path).with(who)).andReturn().getResponse().getStatus();
    }

    private void severalStores() {
        for (String name : new String[] {"Granular A", "Granular B"}) {
            Store s = new Store();
            s.setName(name);
            storeRepository.saveAndFlush(s);
        }
    }

    // ── PUT /api/settings/pos ───────────────────────────────────────────

    @Test
    void posSecurityFieldsNeedThePosSecurityPermission() throws Exception {
        assertEquals(403, send(put("/api/settings/pos"), as("SETTINGS_POS_MANAGE"), "{\"requirePinForPos\":true}"));
        assertEquals(403, send(put("/api/settings/pos"), as("SETTINGS_POS_MANAGE"), "{\"requireDiscountReason\":true}"));
        // nothing was written by the refused calls
        assertTrue(mockMvc.perform(get("/api/settings/pos").with(as("SETTINGS_POS_MANAGE"))).andReturn().getResponse().getContentAsString()
                .contains("\"requirePinForPos\":false"));

        assertEquals(200, send(put("/api/settings/pos"), as("SETTINGS_POS_MANAGE", "SETTINGS_POS_SECURITY_MANAGE"), "{\"requirePinForPos\":true}"));
        String after = mockMvc.perform(get("/api/settings/pos").with(as("SETTINGS_POS_VIEW"))).andReturn().getResponse().getContentAsString();
        assertTrue(after.contains("\"requirePinForPos\":true"), after);
        // the legacy permission carries both
        assertEquals(200, send(put("/api/settings/pos"), as("SETTINGS_MANAGE"), "{\"requireDiscountReason\":true}"));
    }

    @Test
    void sendingTheCurrentSecurityValueIsNotAChange_andOtherFieldsNeedOnlyPosManage() throws Exception {
        // a form that re-sends the whole object must not need the security permission just to change the layout
        assertEquals(200, send(put("/api/settings/pos"), as("SETTINGS_POS_MANAGE"),
                "{\"saleScreenLayout\":\"LIST\",\"requirePinForPos\":false,\"requireDiscountReason\":false,\"loyaltyEnabled\":true}"));
    }

    @Test
    void thePosSecurityPermissionAloneDoesNotOpenTheBaseEndpoint() throws Exception {
        assertEquals(403, send(put("/api/settings/pos"), as("SETTINGS_POS_SECURITY_MANAGE"), "{\"requirePinForPos\":true}"));
        assertEquals(403, send(put("/api/settings/pos"), as("SETTINGS_POS_VIEW"), "{\"saleScreenLayout\":\"LIST\"}"));
    }

    @Test
    void loyaltyFieldsNeedLoyaltyManage() throws Exception {
        assertEquals(403, send(put("/api/settings/pos"), as("SETTINGS_POS_MANAGE"), "{\"loyaltyEnabled\":false}"));
        assertEquals(403, send(put("/api/settings/pos"), as("SETTINGS_POS_MANAGE"), "{\"loyaltyEarnRate\":500}"));
        assertEquals(200, send(put("/api/settings/pos"), as("SETTINGS_POS_MANAGE", "CUSTOMERS_REWARDS_MANAGE"), "{\"loyaltyEarnRate\":500}"));
        // the legacy SETTINGS_MANAGE (purged in 11.3, expanded here to the settings permissions it became) never carried the rewards right
        assertEquals(403, send(put("/api/settings/pos"), as("SETTINGS_MANAGE"), "{\"loyaltyEnabled\":false}"));
    }

    @Test
    void theApprovalLimitsInsidePosNeedLimitsManage() throws Exception {
        assertEquals(403, send(put("/api/settings/pos"), as("SETTINGS_POS_MANAGE"), "{\"cashOutLimit\":123}"));
        assertEquals(403, send(put("/api/settings/pos"), as("SETTINGS_POS_MANAGE", "SETTINGS_POS_SECURITY_MANAGE"), "{\"discountLimitPercent\":12}"));
        assertEquals(200, send(put("/api/settings/pos"), as("SETTINGS_POS_MANAGE", "SETTINGS_LIMITS_MANAGE"), "{\"cashOutLimit\":123}"));
    }

    @Test
    void discountPresetsNeedThePosSecurityPermission() throws Exception {
        String body = "{\"requireReason\":true}";
        assertEquals(403, send(put("/api/settings/discount-presets"), as("SETTINGS_POS_MANAGE"), body));
        assertEquals(200, send(put("/api/settings/discount-presets"), as("SETTINGS_POS_SECURITY_MANAGE"), body));
        assertEquals(200, send(put("/api/settings/discount-presets"), as("SETTINGS_MANAGE"), body));
    }

    // ── currencies ──────────────────────────────────────────────────────

    private static String currency(String code, String name, String rate) {
        return "{\"code\":\"" + code + "\",\"name\":\"" + name + "\",\"symbol\":\"x\",\"exchangeRate\":" + rate + "}";
    }

    private long createCurrency(String code) throws Exception {
        String json = mockMvc.perform(post("/api/settings/currencies").with(as("SETTINGS_MANAGE")).contentType(JSON)
                .content(currency(code, "Test " + code, "4000"))).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(json, "$.id")).longValue();
    }

    @Test
    void creatingACurrencyNeedsTheRatePermissionToo() throws Exception {
        assertEquals(403, send(post("/api/settings/currencies"), as("SETTINGS_CURRENCIES_MANAGE"), currency("ZZA", "Zed A", "4000")));
        assertEquals(403, send(post("/api/settings/currencies"), as("SETTINGS_CURRENCIES_RATE_MANAGE"), currency("ZZA", "Zed A", "4000")));
        assertEquals(200, send(post("/api/settings/currencies"), as("SETTINGS_CURRENCIES_MANAGE", "SETTINGS_CURRENCIES_RATE_MANAGE"),
                currency("ZZA", "Zed A", "4000")));
        assertEquals(200, send(post("/api/settings/currencies"), as("SETTINGS_MANAGE"), currency("ZZB", "Zed B", "1")));
    }

    @Test
    void changingAnExchangeRateNeedsTheRatePermission_butEditingTheNameDoesNot() throws Exception {
        long id = createCurrency("ZZC");
        String path = "/api/settings/currencies/" + id;

        // rate changed: refused without SETTINGS_CURRENCIES_RATE_MANAGE
        assertEquals(403, send(put(path), as("SETTINGS_CURRENCIES_MANAGE"), currency("ZZC", "Zed C", "4100")));
        assertTrue(mockMvc.perform(get(path).with(as("SETTINGS_CURRENCIES_VIEW"))).andReturn().getResponse().getContentAsString()
                .contains("\"exchangeRate\":4000"));
        // same rate (compared as a number: 4000.00 is 4000), new name: the base permission is enough
        assertEquals(200, send(put(path), as("SETTINGS_CURRENCIES_MANAGE"), currency("ZZC", "Zed C renamed", "4000.00")));
        // rate changed with the rate permission
        assertEquals(200, send(put(path), as("SETTINGS_CURRENCIES_MANAGE", "SETTINGS_CURRENCIES_RATE_MANAGE"), currency("ZZC", "Zed C renamed", "4100")));
        assertTrue(mockMvc.perform(get(path).with(as("SETTINGS_CURRENCIES_VIEW"))).andReturn().getResponse().getContentAsString()
                .contains("\"exchangeRate\":4100"));
        // the legacy permission carries both; the rate permission alone does not open the base endpoint
        assertEquals(200, send(put(path), as("SETTINGS_MANAGE"), currency("ZZC", "Zed C renamed", "4200")));
        assertEquals(403, send(put(path), as("SETTINGS_CURRENCIES_RATE_MANAGE"), currency("ZZC", "Zed C renamed", "4300")));
    }

    // ── company-wide writes: the permission AND the all-stores scope, never a role name ──

    @Test
    void aGranularPermissionOpensItsOwnEndpointOnly() throws Exception {
        String tax = "{\"itemTaxModeEnabled\":true,\"globalTaxModeEnabled\":false}";
        assertEquals(200, send(put("/api/settings/tax"), as("SETTINGS_TAX_MANAGE"), tax));
        assertEquals(403, send(put("/api/settings/tax"), as("SETTINGS_PRINTERS_MANAGE"), tax));
        assertEquals(200, send(put("/api/settings/general"), as("SETTINGS_GENERAL_MANAGE"), "{\"defaultLanguage\":\"en\"}"));
        assertEquals(200, send(put("/api/settings/company-profile"), as("SETTINGS_COMPANY_MANAGE"), "{\"businessName\":\"Shop\"}"));
        assertEquals(200, send(put("/api/settings/printers"), as("SETTINGS_PRINTERS_MANAGE"), "{\"invoiceFooter\":\"x\"}"));
        assertEquals(403, send(post("/api/settings/payment-methods"), as("SETTINGS_PAYMENT_METHODS_VIEW"), "{\"code\":\"P1\",\"name\":\"P1\"}"));
    }

    @Test
    void theGlobalScopeIsRequired_andARoleNameNoLongerGrantsIt() throws Exception {
        severalStores();
        String tax = "{\"itemTaxModeEnabled\":true,\"globalTaxModeEnabled\":false}";
        // the permission without every store is refused with the reason...
        assertEquals(403, send(put("/api/settings/tax"), as("SETTINGS_TAX_MANAGE"), tax));
        assertEquals(403, send(put("/api/settings/tax"), as("SETTINGS_MANAGE", "SETTINGS_COMPANY_DEFAULTS_MANAGE"), tax));
        // ...and SYSTEM_ADMIN is only a role name now: it gets nothing from its name
        RequestPostProcessor sysadmin = user("admin@kaknnea.local").authorities(new SimpleGrantedAuthority("ROLE_SYSTEM_ADMIN"),
                new SimpleGrantedAuthority("PERM_SETTINGS_MANAGE"));
        assertEquals(403, send(put("/api/settings/tax"), sysadmin, tax));
        // the OWNER role is the all-stores scope (and holds every permission)
        RequestPostProcessor owner = user("owner@kaknnea.local").authorities(new SimpleGrantedAuthority("ROLE_OWNER"),
                new SimpleGrantedAuthority("PERM_SETTINGS_TAX_MANAGE"));
        assertEquals(200, send(put("/api/settings/tax"), owner, tax));
    }

    @Test
    void theCompanyDefaultsPermissionAloneDoesNotOpenAnEndpointItDoesNotGuard() throws Exception {
        // @PreAuthorize still decides which endpoints a permission reaches; the company-defaults permission is not a master key for them
        assertEquals(403, send(put("/api/settings/tax"), as("SETTINGS_COMPANY_DEFAULTS_MANAGE"), "{\"itemTaxModeEnabled\":true,\"globalTaxModeEnabled\":false}"));
    }

    // ── reads ───────────────────────────────────────────────────────────

    @Test
    void readsNeedTheirViewPermission_orManage_orTheLegacyOne() throws Exception {
        assertEquals(200, status("/api/settings/tax", as("SETTINGS_TAX_VIEW")));
        assertEquals(200, status("/api/settings/tax", as("SETTINGS_TAX_MANAGE")));
        assertEquals(200, status("/api/settings/tax", as("SETTINGS_MANAGE")));
        assertEquals(403, status("/api/settings/tax", as("SETTINGS_PRINTERS_VIEW")));
        assertEquals(200, status("/api/settings/printers", as("SETTINGS_PRINTERS_VIEW")));
        assertEquals(200, status("/api/settings/company-profile", as("SETTINGS_COMPANY_VIEW")));
        assertEquals(403, status("/api/settings/company-profile", as("SETTINGS_GENERAL_VIEW")));
        assertEquals(200, status("/api/settings/payment-methods", as("SETTINGS_PAYMENT_METHODS_VIEW")));
        assertEquals(200, status("/api/settings/pos-layout", as("SETTINGS_POS_VIEW")));
        assertEquals(200, status("/api/settings/open-tickets", as("SETTINGS_POS_VIEW")));
        assertEquals(403, status("/api/settings/pos-layout", as("SETTINGS_TAX_VIEW")));
        assertEquals(200, status("/api/settings/import-templates/products", as("SETTINGS_GENERAL_VIEW")));
        assertEquals(403, status("/api/settings/company", as("SETTINGS_TAX_VIEW")));
        assertEquals(200, status("/api/settings/company", as("SETTINGS_STORE_VIEW")));
    }

    @Test
    void theCashierSharedReadsAreKept() throws Exception {
        for (String path : new String[] {"/api/settings/payment-methods", "/api/settings/pos", "/api/settings/discount-presets"}) {
            assertEquals(200, status(path, as("POS_REGISTER_VIEW")), path);
            assertEquals(200, status(path, as("POS_SALE")), path);
        }
    }

    // ── company and store values (StoreSettingsController) ──────────────

    private long onlyStoreId() {
        return storeRepository.findAll().get(0).getId();
    }

    @Test
    void storeValuesNeedStoreManage_andTheirLimitsNeedLimitsManage() throws Exception {
        String path = "/api/settings/stores/" + onlyStoreId();
        String footer = "{\"values\":{\"receiptFooter\":\"Thanks\"}}";
        String limit = "{\"values\":{\"cashOutLimit\":\"50\"}}";
        String clearLimit = "{\"clear\":[\"discountLimitPercent\"]}";

        assertEquals(200, send(put(path), as("SETTINGS_STORE_MANAGE"), footer));
        assertEquals(403, send(put(path), as("SETTINGS_STORE_MANAGE"), limit));
        assertEquals(403, send(put(path), as("SETTINGS_STORE_MANAGE"), clearLimit));
        assertEquals(200, send(put(path), as("SETTINGS_STORE_MANAGE", "SETTINGS_LIMITS_MANAGE"), limit));
        assertEquals(200, send(put(path), as("SETTINGS_MANAGE"), clearLimit));
        // the limits permission alone does not open the store endpoint; a view permission does not write
        assertEquals(403, send(put(path), as("SETTINGS_LIMITS_MANAGE"), limit));
        assertEquals(403, send(put(path), as("SETTINGS_STORE_VIEW"), footer));
        assertEquals(200, status(path, as("SETTINGS_STORE_VIEW")));
    }

    @Test
    void companyValuesNeedCompanyDefaultsManage_andTheirLimitsNeedLimitsManage() throws Exception {
        String footer = "{\"values\":{\"receiptFooter\":\"Thanks\"}}";
        String limit = "{\"values\":{\"cashOutLimit\":\"50\"}}";
        assertEquals(403, send(put("/api/settings/company"), as("SETTINGS_STORE_MANAGE"), footer));
        assertEquals(200, send(put("/api/settings/company"), as("SETTINGS_COMPANY_DEFAULTS_MANAGE"), footer));
        assertEquals(403, send(put("/api/settings/company"), as("SETTINGS_COMPANY_DEFAULTS_MANAGE"), limit));
        assertEquals(200, send(put("/api/settings/company"), as("SETTINGS_COMPANY_DEFAULTS_MANAGE", "SETTINGS_LIMITS_MANAGE"), limit));
        assertEquals(200, send(put("/api/settings/company"), as("SETTINGS_MANAGE"), limit));
    }

    // ── maintenance: SETTINGS_MAINTENANCE_RUN only ──────────────────────

    @Test
    void maintenanceNeedsTheMaintenancePermission_andSettingsManageIsNotEnough() throws Exception {
        for (MockHttpServletRequestBuilder job : new MockHttpServletRequestBuilder[] {
                post("/api/pos/sales/maintenance/migrate-legacy-confirmed-holds"), post("/api/recurring-invoices/generate-now")}) {
            assertEquals(403, send(job, as("SETTINGS_MANAGE"), "{}"), "SETTINGS_MANAGE is no fallback");
            assertEquals(403, send(job, as("SETTINGS_MANAGE", "SETTINGS_COMPANY_DEFAULTS_MANAGE", "SETTINGS_GENERAL_MANAGE"), "{}"));
            assertEquals(200, send(job, as("SETTINGS_MAINTENANCE_RUN"), "{}"));
        }
    }

    @Test
    void theStatusPatchesFollowTheirOwnPermission() throws Exception {
        long id = createCurrency("ZZD");
        assertEquals(200, send(patch("/api/settings/currencies/" + id + "/status"), as("SETTINGS_CURRENCIES_MANAGE"), "{\"active\":false}"));
        assertEquals(403, send(patch("/api/settings/currencies/" + id + "/status"), as("SETTINGS_CURRENCIES_RATE_MANAGE"), "{\"active\":true}"));
    }
}
