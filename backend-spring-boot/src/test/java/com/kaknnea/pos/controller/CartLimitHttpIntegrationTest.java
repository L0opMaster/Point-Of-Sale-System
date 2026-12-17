package com.kaknnea.pos.controller;

import com.kaknnea.pos.testsupport.AsSeededRole;
import static org.hamcrest.Matchers.containsString;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Product;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.http.MediaType;
import org.springframework.security.test.context.support.WithMockUser;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;

/** Cart limit violations are client errors: HTTP 400 with the standard {"message": ...} body, never the catch-all 500. */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
@AsSeededRole("CASHIER")
class CartLimitHttpIntegrationTest {

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;

    private Product product;
    private long cartId;

    @BeforeEach
    void setUp() throws Exception {
        product = new Phase1Fixtures(ctx).product("Cart limit", "1");
        String cart = mockMvc.perform(post("/api/carts").contentType(MediaType.APPLICATION_JSON).content("{}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        cartId = ((Number) JsonPath.read(cart, "$.id")).longValue();
    }

    private org.springframework.test.web.servlet.ResultActions add(int quantity) throws Exception {
        return mockMvc.perform(post("/api/carts/{id}/items", cartId).contentType(MediaType.APPLICATION_JSON)
                .content("{\"productId\":%d,\"quantity\":%d}".formatted(product.getId(), quantity)));
    }

    @Test
    void aQuantityOverThePerRequestLimitIsA400WithTheStandardBody() throws Exception {
        add(10_001).andExpect(status().isBadRequest()).andExpect(jsonPath("$.message", containsString("10000")));
    }

    @Test
    void aQuantityOverTheMergedLimitIsA400WithTheStandardBody() throws Exception {
        for (int i = 0; i < 10; i++) {
            add(10_000).andExpect(status().isCreated());
        }
        add(1).andExpect(status().isBadRequest()).andExpect(jsonPath("$.message", containsString("100,000")));
    }

    @Test
    void aValidQuantityIsStillAccepted() throws Exception {
        add(5).andExpect(status().isCreated());
    }
}
