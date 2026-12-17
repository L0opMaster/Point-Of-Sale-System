package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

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

import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;

/**
 * GET /api/pos/sales/active-shift backs the receipts screen's "sales from my
 * current shift" list. Without page/size it stays the whole shift (matches
 * {@link ShiftCashEventIntegrationTest}'s existing coverage); with them the
 * screen can load a small first page and fetch more as it scrolls, mirroring
 * {@link PosCatalogPagingIntegrationTest}'s coverage of pos-catalog paging.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
@WithMockUser(username = "owner@kaknnea.local", authorities = { "ROLE_OWNER", "PERM_SHIFT_MANAGE", "PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT" })
class ActiveShiftSalesPagingIntegrationTest {
    @org.springframework.beans.factory.annotation.Autowired private org.springframework.context.ApplicationContext openShiftCtx;

    private static final TypeReference<List<Map<String, Object>>> SALE_LIST = new TypeReference<>() {
    };

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private ObjectMapper objectMapper;

    @Autowired
    private CategoryRepository categoryRepository;

    @Autowired
    private ProductRepository productRepository;

    private Product product;

    /** Paid sale ids, in the order they were created (oldest first). */
    private List<Long> paidSaleIds;

    @BeforeEach
    void setUp() throws Exception {
        Category category = new Category();
        category.setNameEn("Active Shift Paging Fixtures");
        category.setNameKm("Active Shift Paging Fixtures");
        category.setActive(true);
        category = categoryRepository.save(category);

        String suffix = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("ASP-" + suffix);
        p.setBarcode("BAR-ASP-" + suffix);
        p.setNameEn("Active Shift Paging Product");
        p.setNameKm("Active Shift Paging Product");
        p.setPrice(new BigDecimal("10.00"));
        p.setCost(new BigDecimal("4.00"));
        p.setActive(true);
        p.setTrackInventory(false);
        p.setCategory(category);
        product = productRepository.save(p);

        mockMvc.perform(post("/api/shifts/open").header(StoreTerminals.HEADER, OpenShiftTerminal.forOnlyStore(openShiftCtx))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"openingCash\":100.00}"))
                .andExpect(status().isOk());

        // 7 PAID sales — enough for a 3-item page size to exercise a full
        // page, a second full page, and a short last page (3 + 3 + 1).
        paidSaleIds = new ArrayList<>();
        for (int i = 0; i < 7; i++) {
            paidSaleIds.add(createAndPaySale("active-shift-paging-" + i));
        }

        // A DRAFT (unpaid) sale in the SAME shift — must never appear, paged
        // or not: the endpoint's default status filter is PAID.
        createSale("active-shift-paging-draft");
    }

    @Test
    void withoutPageParams_theWholeShiftComesBack() throws Exception {
        List<Map<String, Object>> all = fetch("/api/pos/sales/active-shift");

        assertEquals(idSet(paidSaleIds), idsOf(all), "every paid sale, and only those");
    }

    @Test
    void pagesAddUpToTheWholeShift_withNoGapOrRepeat_newestFirst() throws Exception {
        List<Map<String, Object>> all = fetch("/api/pos/sales/active-shift");

        List<Map<String, Object>> stitched = new ArrayList<>();
        for (int page = 0; page < 1000; page++) {
            List<Map<String, Object>> chunk = fetch("/api/pos/sales/active-shift?page=" + page + "&size=3");
            assertTrue(chunk.size() <= 3, "a page never exceeds the requested size");
            stitched.addAll(chunk);
            if (chunk.size() < 3) {
                break;
            }
        }

        assertEquals(all.size(), stitched.size(), "same number of sales as the unpaged list");
        // Jackson deserializes a JSON number into Object as an Integer, not a
        // Long — idsOf() normalizes both sides to long so this compares by
        // value instead of failing on a type mismatch that prints identically.
        Set<Long> ids = new HashSet<>();
        for (Map<String, Object> sale : stitched) {
            assertTrue(ids.add(((Number) sale.get("id")).longValue()),
                    "sale " + sale.get("id") + " appeared on two pages");
        }
        assertEquals(idSet(paidSaleIds), ids, "the same sales, none missing");
        // Newest-first: the LAST sale created (paidSaleIds' last entry) is
        // page 0's first row.
        assertEquals(paidSaleIds.get(paidSaleIds.size() - 1), ((Number) stitched.get(0).get("id")).longValue());
        assertEquals(paidSaleIds.get(0), ((Number) stitched.get(stitched.size() - 1).get("id")).longValue());
    }

    @Test
    void theLastPageIsShort_andAPagePastTheEndIsEmpty() throws Exception {
        // 7 sales, size 3 → pages of 3, 3, 1.
        assertEquals(3, fetch("/api/pos/sales/active-shift?page=0&size=3").size());
        assertEquals(3, fetch("/api/pos/sales/active-shift?page=1&size=3").size());
        assertEquals(1, fetch("/api/pos/sales/active-shift?page=2&size=3").size());
        assertTrue(fetch("/api/pos/sales/active-shift?page=3&size=3").isEmpty());
        assertTrue(fetch("/api/pos/sales/active-shift?page=100000&size=3").isEmpty());
    }

    @Test
    void statusFilterStillAppliesWhilePaging() throws Exception {
        List<Map<String, Object>> page = fetch("/api/pos/sales/active-shift?page=0&size=3");

        for (Map<String, Object> sale : page) {
            assertEquals("PAID", sale.get("status"));
        }
        // The DRAFT sale never appears, on any page.
        for (int page2 = 0; page2 < 3; page2++) {
            List<Map<String, Object>> chunk = fetch("/api/pos/sales/active-shift?page=" + page2 + "&size=3");
            assertFalse(chunk.stream().anyMatch(s -> "DRAFT".equals(s.get("status"))));
        }
    }

    @Test
    void aShiftSmallerThanOnePageComesBackInFull() throws Exception {
        assertEquals(7, fetch("/api/pos/sales/active-shift?page=0&size=500").size());
    }

    @Test
    void sizeAlone_meansTheFirstPage() throws Exception {
        assertEquals(idsOf(fetch("/api/pos/sales/active-shift?page=0&size=4")),
                idsOf(fetch("/api/pos/sales/active-shift?size=4")));
        assertEquals(4, fetch("/api/pos/sales/active-shift?size=4").size());
    }

    @Test
    void nonsenseValuesAreClampedInsteadOfFailing() throws Exception {
        assertEquals(1, fetch("/api/pos/sales/active-shift?page=0&size=0").size(), "size 0 → 1");
        assertEquals(1, fetch("/api/pos/sales/active-shift?page=0&size=-5").size(), "negative size → 1");
        assertEquals(idsOf(fetch("/api/pos/sales/active-shift?page=0&size=2")),
                idsOf(fetch("/api/pos/sales/active-shift?page=-3&size=2")), "negative page → first page");
        assertEquals(7, fetch("/api/pos/sales/active-shift?page=0&size=1000000").size(),
                "an absurd size is served, not rejected (the 7 sales here don't reach the 500 cap)");
    }

    // ------------------------------------------------------------------

    private List<Map<String, Object>> fetch(String url) throws Exception {
        String body = mockMvc.perform(get(url))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        return objectMapper.readValue(body, SALE_LIST);
    }

    private static Set<Long> idsOf(List<Map<String, Object>> sales) {
        Set<Long> ids = new HashSet<>();
        for (Map<String, Object> sale : sales) {
            ids.add(((Number) sale.get("id")).longValue());
        }
        return ids;
    }

    private static Set<Long> idSet(List<Long> ids) {
        return new HashSet<>(ids);
    }

    private Long createAndPaySale(String clientRef) throws Exception {
        Long saleId = createSale(clientRef);
        mockMvc.perform(post("/api/pos/sales/" + saleId + "/pay")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"payments\":[{\"method\":\"CASH\",\"amount\":11.00}]}"))
                .andExpect(status().isOk())
                .andExpect(org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath("$.status")
                        .value("PAID"));
        return saleId;
    }

    private Long createSale(String clientRef) throws Exception {
        String createSaleJson = """
                {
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
                """.formatted(clientRef, product.getId());

        MvcResult result = mockMvc.perform(post("/api/pos/sales")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(createSaleJson))
                .andReturn();
        assertEquals(200, result.getResponse().getStatus(),
                "creating fixture sale '" + clientRef + "' failed: " + result.getResponse().getContentAsString());
        return asLong(result.getResponse().getContentAsString(), "id");
    }

    private Long asLong(String json, String key) throws Exception {
        JsonNode root = objectMapper.readTree(json);
        return root.get(key).asLong();
    }
}
