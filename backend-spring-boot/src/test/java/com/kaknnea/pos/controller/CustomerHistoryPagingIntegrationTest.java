package com.kaknnea.pos.controller;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Customer;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.UserRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.test.context.support.WithMockUser;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * The customer screens page a customer's purchase history like the POS grid
 * pages the catalog: no page/size is the whole history, unchanged; with
 * either, one NEWEST-FIRST slice, and a short page marks the end.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class CustomerHistoryPagingIntegrationTest {
    @org.springframework.beans.factory.annotation.Autowired private org.springframework.context.ApplicationContext openShiftCtx;

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private ObjectMapper objectMapper;

    @Autowired
    private UserRepository userRepository;

    @Autowired
    private CategoryRepository categoryRepository;

    @Autowired
    private ProductRepository productRepository;

    @Autowired
    private CustomerRepository customerRepository;

    private Product product;

    @BeforeEach
    void setUp() {
        userRepository.findByEmail("owner@kaknnea.local").orElseGet(() -> {
            User u = new User();
            u.setEmail("owner@kaknnea.local");
            u.setPasswordHash("test-hash");
            u.setFullName("Owner Test");
            u.setActive(true);
            return userRepository.save(u);
        });

        Category category = new Category();
        category.setNameEn("History Category");
        category.setNameKm("History Category");
        category.setActive(true);
        category = categoryRepository.save(category);

        String suffix = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("HIST-" + suffix);
        p.setBarcode("BAR-HIST-" + suffix);
        p.setNameEn("History Product");
        p.setNameKm("History Product");
        p.setPrice(new BigDecimal("10.00"));
        p.setCost(new BigDecimal("4.00"));
        p.setActive(true);
        p.setTrackInventory(false);
        p.setCategory(category);
        product = productRepository.save(p);
    }

    @Test
    @WithMockUser(username = "owner@kaknnea.local", authorities = {
            "PERM_SHIFT_MANAGE", "PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_CUSTOMER_MANAGE"
    })
    void history_canBePagedNewestFirst_scopedToTheCustomer_andUnpagedStillReturnsEverything() throws Exception {
        mockMvc.perform(post("/api/shifts/open").header(StoreTerminals.HEADER, OpenShiftTerminal.forOnlyStore(openShiftCtx))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"openingCash\":100.00}"))
                .andExpect(status().isOk());

        Customer customer = newCustomer("Paged Customer");
        Customer other = newCustomer("Someone Else");
        for (int i = 1; i <= 5; i++) {
            createSale(customer, "hist-paging-" + i);
        }
        createSale(other, "hist-paging-other"); // must never appear below

        String url = "/api/customers/" + customer.getId() + "/history";

        // No page/size: everything this customer bought, and nobody else's.
        JsonNode all = getJson(url);
        assertEquals(5, all.size());

        // size 2: two full pages, then the short last page, then empty.
        JsonNode page0 = getJson(url, "page", "0", "size", "2");
        JsonNode page1 = getJson(url, "page", "1", "size", "2");
        JsonNode page2 = getJson(url, "page", "2", "size", "2");
        JsonNode page3 = getJson(url, "page", "3", "size", "2");
        assertEquals(2, page0.size());
        assertEquals(2, page1.size());
        assertEquals(1, page2.size());
        assertEquals(0, page3.size());

        // Newest first with no gaps and no repeats across page boundaries:
        // the pages joined together are exactly the whole set, ids strictly
        // descending (ids grow with creation order).
        List<Long> pagedIds = new ArrayList<>();
        for (JsonNode page : List.of(page0, page1, page2)) {
            page.forEach(n -> pagedIds.add(n.get("saleId").asLong()));
        }
        List<Long> allIds = new ArrayList<>();
        all.forEach(n -> allIds.add(n.get("saleId").asLong()));
        assertEquals(new HashSet<>(allIds), new HashSet<>(pagedIds));
        assertEquals(5, new HashSet<>(pagedIds).size());
        for (int i = 1; i < pagedIds.size(); i++) {
            assertTrue(pagedIds.get(i - 1) > pagedIds.get(i), "expected newest-first ids, got " + pagedIds);
        }

        // Either param alone still pages: page only → default size (15),
        // size only → page 0.
        assertEquals(5, getJson(url, "page", "0").size());
        assertEquals(3, getJson(url, "size", "3").size());
    }

    private Customer newCustomer(String name) {
        Customer customer = new Customer();
        customer.setCustomerCode("HIST-CUST-" + UUID.randomUUID().toString().substring(0, 8));
        customer.setNameEn(name);
        customer.setNameKm(name);
        customer.setStatus("ACTIVE");
        customer.setType("RETAIL");
        customer.setCreditLimit(new BigDecimal("1000.00"));
        return customerRepository.save(customer);
    }

    private void createSale(Customer customer, String clientRef) throws Exception {
        mockMvc.perform(post("/api/pos/sales")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "customerId": %d,
                                  "taxRate": 0.10,
                                  "invoiceDiscount": 0.00,
                                  "clientRef": "%s",
                                  "lines": [
                                    {
                                      "productId": %d,
                                      "quantity": 1,
                                      "unitPrice": 10.00,
                                      "lineDiscount": 0.00
                                    }
                                  ]
                                }
                                """.formatted(customer.getId(), clientRef, product.getId())))
                .andExpect(status().isOk());
    }

    private JsonNode getJson(String url, String... params) throws Exception {
        var request = get(url);
        for (int i = 0; i < params.length; i += 2) {
            request = request.param(params[i], params[i + 1]);
        }
        MvcResult result = mockMvc.perform(request)
                .andExpect(status().isOk())
                .andReturn();
        return objectMapper.readTree(result.getResponse().getContentAsString());
    }
}
