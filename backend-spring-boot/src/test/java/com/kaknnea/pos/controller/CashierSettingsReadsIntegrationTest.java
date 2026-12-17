package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import java.util.Arrays;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * The settings the register READS (payment methods, POS settings, discount presets) are open to a till user - POS_REGISTER_VIEW or the
 * legacy POS_SALE - and to SETTINGS_MANAGE. Nothing else changed: every settings WRITE still needs SETTINGS_MANAGE.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class CashierSettingsReadsIntegrationTest {

    @Autowired private MockMvc mockMvc;

    private static RequestPostProcessor as(String... permissions) {
        return user("till@kaknnea.local").authorities(Arrays.stream(permissions).map(p -> new SimpleGrantedAuthority("PERM_" + p)).toList());
    }

    private int status(String path, RequestPostProcessor who) throws Exception {
        return mockMvc.perform(get(path).with(who)).andReturn().getResponse().getStatus();
    }

    private static final String[] READS = {"/api/settings/payment-methods", "/api/settings/pos", "/api/settings/discount-presets"};

    @Test
    void aTillUserMayReadTheThreeSettings_withTheNewPermissionOrTheLegacyOne() throws Exception {
        for (String path : READS) {
            assertEquals(200, status(path, as("POS_REGISTER_VIEW")), path + " as POS_REGISTER_VIEW");
            assertEquals(200, status(path, as("POS_SALE")), path + " as POS_SALE");
            assertEquals(200, status(path, as("SETTINGS_MANAGE")), path + " as SETTINGS_MANAGE");
        }
    }

    @Test
    void aUserWithoutARegisterOrSettingsRightStillGetsNothing() throws Exception {
        for (String path : READS) {
            assertEquals(403, status(path, as("POS_RECEIPTS_VIEW")), path + " as a receipts-only user");
            assertEquals(403, status(path, as("POS_REGISTER_SELL", "POS_REGISTER_PAY")), path + " with actions but no register view");
            assertEquals(403, status(path, as("REPORTS_VIEW", "INV_STOCK_LEVELS_VIEW")), path + " as an unrelated user");
            assertEquals(403, status(path, as()), path + " with no permission");
        }
    }

    @Test
    void everyOtherSettingsReadStaysSettingsManageOnly() throws Exception {
        for (String path : List.of("/api/settings", "/api/settings/tax", "/api/settings/printers", "/api/settings/pos-layout",
                "/api/settings/company-profile", "/api/settings/open-tickets")) {
            assertEquals(403, status(path, as("POS_REGISTER_VIEW", "POS_SALE")), path);
        }
    }

    @Test
    void theWritesAreUntouched_aTillUserCannotChangeAnySetting() throws Exception {
        for (RequestPostProcessor till : List.of(as("POS_REGISTER_VIEW"), as("POS_SALE"))) {
            assertEquals(403, mockMvc.perform(put("/api/settings/pos").with(till).contentType(MediaType.APPLICATION_JSON).content("{}"))
                    .andReturn().getResponse().getStatus());
            assertEquals(403, mockMvc.perform(put("/api/settings/discount-presets").with(till).contentType(MediaType.APPLICATION_JSON).content("{}"))
                    .andReturn().getResponse().getStatus());
            assertEquals(403, mockMvc.perform(patch("/api/settings/payment-methods/1/status").with(till).contentType(MediaType.APPLICATION_JSON)
                    .content("{\"active\":false}")).andReturn().getResponse().getStatus());
        }
    }
}
