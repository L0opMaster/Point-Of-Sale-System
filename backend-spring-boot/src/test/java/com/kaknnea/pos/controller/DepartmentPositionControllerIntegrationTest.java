package com.kaknnea.pos.controller;

import static org.hamcrest.Matchers.hasItems;
import static org.hamcrest.Matchers.hasSize;
import static org.hamcrest.Matchers.not;
import static org.hamcrest.Matchers.hasItem;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.test.context.support.WithMockUser;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;

/** V182 (seeded departments and positions) and the /api/departments, /api/positions endpoints, against a real MySQL. */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class DepartmentPositionControllerIntegrationTest {

    @Autowired private MockMvc mockMvc;

    @Test
    @WithMockUser(authorities = {"PERM_EMPLOYEE_VIEW"})
    void v182SeedsTheDefaultDepartmentsAndPositions() throws Exception {
        mockMvc.perform(get("/api/departments"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[*].name", hasItems("FOH", "BOH", "Inventory", "Management", "Accounting")));
        mockMvc.perform(get("/api/positions"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[*].title",
                        hasItems("Cashier", "Store Manager", "Waiter", "Chef", "Inventory Clerk", "Supervisor", "Admin")))
                .andExpect(jsonPath("$[?(@.title == 'Cashier')].departmentName").value(hasItem("FOH")))
                .andExpect(jsonPath("$[?(@.title == 'Chef')].departmentName").value(hasItem("BOH")));
    }

    @Test
    @WithMockUser(authorities = {"PERM_SETTINGS_MANAGE"})
    void aSettingsManagerCanAddADepartmentAndAPositionInIt() throws Exception {
        String dept = mockMvc.perform(post("/api/departments").contentType(MediaType.APPLICATION_JSON)
                        .content("{\"name\":\"  Delivery  \",\"code\":\"DEL\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.name").value("Delivery"))
                .andExpect(jsonPath("$.active").value(true))
                .andReturn().getResponse().getContentAsString();
        int departmentId = com.jayway.jsonpath.JsonPath.read(dept, "$.id");

        mockMvc.perform(post("/api/positions").contentType(MediaType.APPLICATION_JSON)
                        .content("{\"title\":\"Rider\",\"departmentId\":" + departmentId + "}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.title").value("Rider"))
                .andExpect(jsonPath("$.departmentName").value("Delivery"));

        mockMvc.perform(get("/api/departments")).andExpect(jsonPath("$[*].name", hasItem("Delivery")));
        mockMvc.perform(get("/api/positions")).andExpect(jsonPath("$[*].title", hasItem("Rider")));
    }

    @Test
    @WithMockUser(authorities = {"PERM_USERS_MANAGE"})
    void aUserManagerMayAddToo() throws Exception {
        mockMvc.perform(post("/api/positions").contentType(MediaType.APPLICATION_JSON).content("{\"title\":\"Barista\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.departmentId").doesNotExist());
    }

    @Test
    @WithMockUser(authorities = {"PERM_SETTINGS_MANAGE"})
    void aDuplicateNameIsRefusedCaseInsensitively() throws Exception {
        mockMvc.perform(post("/api/departments").contentType(MediaType.APPLICATION_JSON).content("{\"name\":\"foh\"}"))
                .andExpect(status().isBadRequest());
        mockMvc.perform(post("/api/positions").contentType(MediaType.APPLICATION_JSON).content("{\"title\":\"CASHIER\"}"))
                .andExpect(status().isBadRequest());
    }

    @Test
    @WithMockUser(authorities = {"PERM_SETTINGS_MANAGE"})
    void aBlankNameOrUnknownDepartmentIsRefused() throws Exception {
        mockMvc.perform(post("/api/departments").contentType(MediaType.APPLICATION_JSON).content("{\"name\":\"  \"}"))
                .andExpect(status().isBadRequest());
        mockMvc.perform(post("/api/positions").contentType(MediaType.APPLICATION_JSON)
                        .content("{\"title\":\"Ghost\",\"departmentId\":999999}"))
                .andExpect(status().isBadRequest());
    }

    @Test
    @WithMockUser(authorities = {"PERM_EMPLOYEE_VIEW"})
    void anEmployeeViewerCanReadButNotAdd() throws Exception {
        mockMvc.perform(post("/api/departments").contentType(MediaType.APPLICATION_JSON).content("{\"name\":\"Nope\"}"))
                .andExpect(status().isForbidden());
        mockMvc.perform(post("/api/positions").contentType(MediaType.APPLICATION_JSON).content("{\"title\":\"Nope\"}"))
                .andExpect(status().isForbidden());
    }

    @Test
    @WithMockUser(authorities = {"PERM_POS_SALE"})
    void aCashierWithoutEmployeeAccessCannotEvenRead() throws Exception {
        mockMvc.perform(get("/api/departments")).andExpect(status().isForbidden());
        mockMvc.perform(get("/api/positions")).andExpect(status().isForbidden());
    }

    @Test
    @WithMockUser(authorities = {"PERM_SETTINGS_MANAGE"})
    void listsAreSortedAndOnlyActive() throws Exception {
        mockMvc.perform(get("/api/departments"))
                .andExpect(jsonPath("$", hasSize(5)))
                .andExpect(jsonPath("$[0].name").value("Accounting"))
                .andExpect(jsonPath("$[*].active", not(hasItem(false))));
    }
}
