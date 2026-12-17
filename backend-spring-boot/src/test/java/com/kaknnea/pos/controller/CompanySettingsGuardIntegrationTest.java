package com.kaknnea.pos.controller;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.repository.StoreRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.test.context.support.WithMockUser;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.annotation.Transactional;

/**
 * The company-wide settings writes (company profile, tax, general defaults, printers, payment methods, currencies) are for Top Management.
 * A branch manager holds PERM_SETTINGS_MANAGE for their own store and must get 403 here - while still changing their own store's values.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class CompanySettingsGuardIntegrationTest {

    private static final String JSON = MediaType.APPLICATION_JSON_VALUE;
    private static final String DENIED = "Only Top Management can modify global company settings.";

    @Autowired private MockMvc mockMvc;
    @Autowired private StoreRepository storeRepository;

    /** More than one store, so "may use the only store" never makes a manager an all-stores caller. */
    @BeforeEach
    void severalStores() {
        for (String name : new String[] {"Guard A", "Guard B"}) {
            Store s = new Store();
            s.setName(name);
            storeRepository.saveAndFlush(s);
        }
    }

    private MockHttpServletRequestBuilder withBody(MockHttpServletRequestBuilder b, String body) {
        return b.contentType(JSON).content(body);
    }

    @Test
    @WithMockUser(username = "manager@kaknnea.local", authorities = {"ROLE_MANAGER", "PERM_SETTINGS_MANAGE"})
    void aBranchManagerGets403OnEveryCompanyWideWrite() throws Exception {
        MockHttpServletRequestBuilder[] writes = {
            withBody(put("/api/settings/general"), "{\"defaultLanguage\":\"en\"}"),
            withBody(put("/api/settings/company-profile"), "{\"businessName\":\"Hijacked\"}"),
            withBody(put("/api/settings/tax"), "{\"itemTaxModeEnabled\":false,\"globalTaxModeEnabled\":false}"),
            withBody(put("/api/settings/printers"), "{\"invoiceFooter\":\"x\"}"),
            withBody(post("/api/settings/payment-methods"), "{\"code\":\"X1\",\"name\":\"X1\"}"),
            withBody(put("/api/settings/payment-methods/1"), "{\"code\":\"X1\",\"name\":\"X1\"}"),
            withBody(patch("/api/settings/payment-methods/1/status"), "{\"active\":false}"),
            withBody(post("/api/settings/currencies"), "{\"code\":\"XXX\",\"name\":\"X\",\"symbol\":\"x\",\"exchangeRate\":1}"),
            withBody(put("/api/settings/currencies/1"), "{\"code\":\"XXX\",\"name\":\"X\",\"symbol\":\"x\",\"exchangeRate\":1}"),
            withBody(patch("/api/settings/currencies/1/status"), "{\"active\":false}"),
        };
        for (MockHttpServletRequestBuilder write : writes) {
            mockMvc.perform(write).andExpect(status().isForbidden());
        }
    }

    @Test
    @WithMockUser(username = "manager@kaknnea.local", authorities = {"ROLE_MANAGER", "PERM_SETTINGS_MANAGE"})
    void theRefusalSaysWhy() throws Exception {
        mockMvc.perform(withBody(put("/api/settings/tax"), "{\"itemTaxModeEnabled\":false,\"globalTaxModeEnabled\":false}"))
                .andExpect(status().isForbidden())
                .andExpect(jsonPath("$.message").value(DENIED));
    }

    @Test
    @WithMockUser(username = "owner@kaknnea.local", authorities = {"ROLE_OWNER", "PERM_SETTINGS_MANAGE"})
    void anOwnerStillChangesTheCompanySettings() throws Exception {
        mockMvc.perform(withBody(put("/api/settings/tax"), "{\"itemTaxModeEnabled\":true,\"globalTaxModeEnabled\":false}"))
                .andExpect(status().isOk());
        mockMvc.perform(withBody(put("/api/settings/general"), "{\"defaultLanguage\":\"en\"}")).andExpect(status().isOk());
    }

    @Test
    @WithMockUser(username = "admin@kaknnea.local", authorities = {"ROLE_SYSTEM_ADMIN", "PERM_SETTINGS_MANAGE"})
    void aSystemAdminIsNotTopManagementByRoleName() throws Exception {
        // Top Management = the permission AND every store; the role name SYSTEM_ADMIN grants neither (see SettingsGranularPermissionsIntegrationTest)
        mockMvc.perform(withBody(put("/api/settings/tax"), "{\"itemTaxModeEnabled\":true,\"globalTaxModeEnabled\":false}"))
                .andExpect(status().isForbidden())
                .andExpect(jsonPath("$.message").value(DENIED));
    }

    @Test
    @WithMockUser(username = "manager@kaknnea.local", authorities = {"ROLE_MANAGER", "PERM_SETTINGS_MANAGE", "PERM_POS_SALE"})
    void thePosOperationOptionsKeepTheirOwnRules() throws Exception {
        // not company business data: still SETTINGS_MANAGE (the company LIMITS inside /pos have their own all-stores rule)
        mockMvc.perform(withBody(put("/api/settings/open-tickets"), "{}")).andExpect(status().is(org.hamcrest.Matchers.not(403)));
    }
}
