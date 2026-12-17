package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.repository.StoreRepository;
import java.util.Arrays;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * Creating or editing a store (POST/PUT /api/stores): the OWNER or ADMIN role, or the PERM_STORE_MANAGE permission.
 * PERM_STORE_MANAGE is created by no migration, so the role rule is what lets an owner create a store at all.
 * A MANAGER, an ACCOUNTANT and a CASHIER may not.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class StoreManageAuthorizationIntegrationTest {

    @Autowired private MockMvc mockMvc;
    @Autowired private StoreRepository storeRepository;

    private static RequestPostProcessor as(String... authorities) {
        return user("store-admin@kaknnea.test").authorities(Arrays.stream(authorities).map(SimpleGrantedAuthority::new).toList());
    }

    private MvcResult create(RequestPostProcessor who, String name) throws Exception {
        return mockMvc.perform(post("/api/stores").contentType(MediaType.APPLICATION_JSON)
                .content("{\"name\":\"%s\",\"address\":\"Phnom Penh\"}".formatted(name)).with(who)).andReturn();
    }

    @Test
    void anOwnerAndAnAdminCanCreateAStore_andAnEditIsAllowedToo() throws Exception {
        String name = "Owner store " + UUID.randomUUID().toString().substring(0, 6);
        MvcResult created = create(as("ROLE_OWNER"), name);
        assertEquals(200, created.getResponse().getStatus(), created.getResponse().getContentAsString());
        long id = ((Number) JsonPath.read(created.getResponse().getContentAsString(), "$.id")).longValue();
        assertEquals(name, JsonPath.read(created.getResponse().getContentAsString(), "$.name"));

        MvcResult edited = mockMvc.perform(put("/api/stores/{id}", id).contentType(MediaType.APPLICATION_JSON)
                .content("{\"name\":\"%s renamed\"}".formatted(name)).with(as("ROLE_ADMIN"))).andReturn();
        assertEquals(200, edited.getResponse().getStatus(), edited.getResponse().getContentAsString());

        assertEquals(200, create(as("ROLE_ADMIN"), "Admin store " + UUID.randomUUID().toString().substring(0, 6)).getResponse().getStatus());
    }

    @Test
    void thePermissionAloneAlsoAllowsIt() throws Exception {
        assertEquals(200, create(as("PERM_STORE_MANAGE"), "Perm store " + UUID.randomUUID().toString().substring(0, 6)).getResponse().getStatus());
    }

    @Test
    void aManagerAnAccountantAndACashierCannot_andNothingIsCreated() throws Exception {
        long before = storeRepository.count();
        for (String role : new String[] {"ROLE_MANAGER", "ROLE_ACCOUNTANT", "ROLE_CASHIER"}) {
            assertEquals(403, create(as(role, "PERM_POS_SALE", "PERM_SHIFT_MANAGE"), "Refused " + role).getResponse().getStatus(), role);
        }
        MvcResult edit = mockMvc.perform(put("/api/stores/{id}", storeRepository.findAll().get(0).getId())
                .contentType(MediaType.APPLICATION_JSON).content("{\"name\":\"Hijacked\"}").with(as("ROLE_MANAGER"))).andReturn();
        assertEquals(403, edit.getResponse().getStatus());
        assertEquals(before, storeRepository.count());
    }
}
