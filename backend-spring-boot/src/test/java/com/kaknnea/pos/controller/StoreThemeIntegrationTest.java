package com.kaknnea.pos.controller;

import static org.hamcrest.Matchers.nullValue;
import com.kaknnea.pos.testsupport.LegacyAuditMode;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.repository.StoreRepository;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.test.context.support.WithMockUser;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;

/** V184 (store_settings.primary_color) and the store theme colour through /api/settings/stores/{id} and /theme, on a real MySQL. */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@LegacyAuditMode
@TestPropertySource(locations = "classpath:application-test.properties")
// a seeded owner: the settings audit log needs a real acting user
@WithMockUser(username = "owner@kaknnea.local", authorities = {"ROLE_OWNER", "PERM_SETTINGS_MANAGE"})
class StoreThemeIntegrationTest {

    @Autowired private MockMvc mockMvc;
    @Autowired private StoreRepository storeRepository;
    @Autowired private JdbcTemplate jdbc;

    private Long newStore(String name) {
        Store s = new Store();
        s.setName(name);
        return storeRepository.saveAndFlush(s).getId();
    }

    private String body(String json) {
        return json;
    }

    @Test
    void theColumnExistsWithTheTealDefault() {
        Long id = newStore("Theme Default");
        jdbc.update("insert into store_settings (store_id) values (?)", id);
        String color = jdbc.queryForObject("select primary_color from store_settings where store_id = ?", String.class, id);
        org.junit.jupiter.api.Assertions.assertEquals("#00897B", color);
    }

    @Test
    void aStoreColourIsSavedNormalisedAndReadBackBothWays() throws Exception {
        Long id = newStore("Theme A");
        mockMvc.perform(put("/api/settings/stores/{id}", id).contentType(MediaType.APPLICATION_JSON)
                        .content(body("{\"values\":{\"primaryColor\":\"#e53935\"}}")))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.fields.primaryColor.value").value("#E53935"));
        mockMvc.perform(get("/api/settings/stores/{id}", id))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.fields.primaryColor.value").value("#E53935"));
        mockMvc.perform(get("/api/settings/stores/{id}/theme", id))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.storeId").value(id))
                .andExpect(jsonPath("$.primaryColor").value("#E53935"));
    }

    @Test
    void anInvalidColourIsRefusedAndNothingIsChanged() throws Exception {
        Long id = newStore("Theme B");
        for (String bad : new String[] {"red", "#FFF", "#GGGGGG", "#12345678"}) {
            mockMvc.perform(put("/api/settings/stores/{id}", id).contentType(MediaType.APPLICATION_JSON)
                            .content(body("{\"values\":{\"primaryColor\":\"" + bad + "\"}}")))
                    .andExpect(status().isBadRequest());
        }
        mockMvc.perform(get("/api/settings/stores/{id}/theme", id)).andExpect(jsonPath("$.primaryColor").value(nullValue()));
    }

    @Test
    void clearingOrBlankingTheColourPutsItBackToNone() throws Exception {
        Long id = newStore("Theme C");
        mockMvc.perform(put("/api/settings/stores/{id}", id).contentType(MediaType.APPLICATION_JSON)
                .content(body("{\"values\":{\"primaryColor\":\"#1E88E5\"}}"))).andExpect(status().isOk());
        mockMvc.perform(put("/api/settings/stores/{id}", id).contentType(MediaType.APPLICATION_JSON)
                        .content(body("{\"clear\":[\"primaryColor\"]}")))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.fields.primaryColor.value").value(nullValue()))
                .andExpect(jsonPath("$.fields.primaryColor.inherited").value(true));
        mockMvc.perform(get("/api/settings/stores/{id}/theme", id)).andExpect(jsonPath("$.primaryColor").value(nullValue()));
    }

    @Test
    @WithMockUser(username = "cashier@kaknnea.local", authorities = {"ROLE_CASHIER", "PERM_POS_SALE"})
    void aTerminalWithoutSettingsRightsCanReadTheColourButNotChangeIt() throws Exception {
        Long id = newStore("Theme D");
        mockMvc.perform(get("/api/settings/stores/{id}/theme", id)).andExpect(status().isOk());
        mockMvc.perform(put("/api/settings/stores/{id}", id).contentType(MediaType.APPLICATION_JSON)
                        .content(body("{\"values\":{\"primaryColor\":\"#E53935\"}}")))
                .andExpect(status().isForbidden());
        mockMvc.perform(get("/api/settings/stores/{id}", id)).andExpect(status().isForbidden());
    }
}
