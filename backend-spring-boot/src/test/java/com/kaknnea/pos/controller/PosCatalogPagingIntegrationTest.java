package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.test.context.support.WithMockUser;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.transaction.annotation.Transactional;

import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Unit;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.UnitRepository;

/**
 * GET /api/products/pos-catalog is the POS grid's "All" tab. Without
 * page/size it stays the whole catalog (other callers depend on that); with
 * them the grid can load a small first page and fetch more as it scrolls.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
@WithMockUser(username = "cashier@kaknnea.local", authorities = { "ROLE_CASHIER", "PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT" })
class PosCatalogPagingIntegrationTest {

    private static final TypeReference<List<Map<String, Object>>> PRODUCT_LIST = new TypeReference<>() {
    };
    private static final List<String> SELLABLE_NAMES = List.of(
            "Zz Page A", "Zz Page B", "Zz Page C", "Zz Page D", "Zz Page E");

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private ObjectMapper objectMapper;

    @Autowired
    private CategoryRepository categoryRepository;

    @Autowired
    private UnitRepository unitRepository;

    private Category category;
    private Unit each;

    @BeforeEach
    void seedProducts() throws Exception {
        category = new Category();
        category.setNameEn("Paging Fixtures");
        category.setNameKm("Paging Fixtures");
        category.setActive(true);
        category = categoryRepository.save(category);
        each = unitRepository.findByCode("EACH").orElseThrow();

        // Created out of order on purpose — the catalog is served by name.
        for (String name : List.of("Zz Page C", "Zz Page A", "Zz Page E", "Zz Page B", "Zz Page D")) {
            createProduct(name, true, true);
        }
        // Two products that share a name: their relative order must still be
        // the same on every request, or paging could skip one and repeat the other.
        createProduct("Zz Twin", true, true);
        createProduct("Zz Twin", true, true);
        // Never in the POS catalog.
        createProduct("Zz Page Hidden", true, false);
        createProduct("Zz Page Inactive", false, true);
    }

    @Test
    void withoutPageParams_theWholeCatalogComesBack() throws Exception {
        List<Map<String, Object>> all = fetch("/api/products/pos-catalog");

        List<String> names = names(all);
        assertTrue(names.containsAll(SELLABLE_NAMES), "every sellable product is in the catalog");
        assertFalse(names.contains("Zz Page Hidden"), "non-sellable products are excluded");
        assertFalse(names.contains("Zz Page Inactive"), "inactive products are excluded");
        assertEquals(2, names.stream().filter("Zz Twin"::equals).count());
    }

    @Test
    void pagesAddUpToTheWholeCatalog_withNoGapOrRepeat() throws Exception {
        List<Map<String, Object>> all = fetch("/api/products/pos-catalog");

        List<Map<String, Object>> stitched = new ArrayList<>();
        for (int page = 0; page < 1000; page++) {
            List<Map<String, Object>> chunk = fetch("/api/products/pos-catalog?page=" + page + "&size=2");
            assertTrue(chunk.size() <= 2, "a page never exceeds the requested size");
            stitched.addAll(chunk);
            if (chunk.size() < 2) {
                break;
            }
        }

        assertEquals(all.size(), stitched.size(), "same number of products as the unpaged catalog");
        Set<Object> ids = new HashSet<>();
        for (Map<String, Object> product : stitched) {
            assertTrue(ids.add(product.get("id")), "product " + product.get("id") + " appeared on two pages");
        }
        assertEquals(new HashSet<>(idsOf(all)), ids, "the same products, none missing");
        // Served in the same name order as the unpaged catalog (compared by
        // name, so it holds whatever the database's collation is).
        assertEquals(names(all), names(stitched), "pages are in the unpaged catalog's name order");
        assertEquals(SELLABLE_NAMES,
                names(stitched).stream().filter(SELLABLE_NAMES::contains).toList(),
                "A..E come back in that order although they were created shuffled");
    }

    @Test
    void sameNamedProductsAreNeitherSkippedNorRepeatedAcrossPages() throws Exception {
        List<Object> twinIds = new ArrayList<>();
        // One product per page: the twins land on different pages.
        for (int page = 0; page < 1000; page++) {
            List<Map<String, Object>> chunk = fetch("/api/products/pos-catalog?page=" + page + "&size=1");
            if (chunk.isEmpty()) {
                break;
            }
            if ("Zz Twin".equals(chunk.get(0).get("nameEn"))) {
                twinIds.add(chunk.get(0).get("id"));
            }
        }

        assertEquals(2, twinIds.size(), "both twins show up");
        assertEquals(2, new HashSet<>(twinIds).size(), "and they are two different products");
    }

    @Test
    void theLastPageIsShort_andAPagePastTheEndIsEmpty() throws Exception {
        int total = fetch("/api/products/pos-catalog").size();
        int size = 3;
        int fullPages = total / size;
        int remainder = total % size;

        // With a remainder the final page is short (that's how the client
        // knows it is done); with none, the page after the last full one is empty.
        if (remainder > 0) {
            assertEquals(remainder, fetch("/api/products/pos-catalog?page=" + fullPages + "&size=" + size).size());
        }
        int firstEmptyPage = fullPages + (remainder > 0 ? 1 : 0);
        assertTrue(fetch("/api/products/pos-catalog?page=" + firstEmptyPage + "&size=" + size).isEmpty());
        assertTrue(fetch("/api/products/pos-catalog?page=100000&size=" + size).isEmpty());
    }

    @Test
    void aCatalogSmallerThanOnePageComesBackInFull() throws Exception {
        int total = fetch("/api/products/pos-catalog").size();

        assertEquals(total, fetch("/api/products/pos-catalog?page=0&size=500").size());
    }

    @Test
    void sizeAlone_meansTheFirstPage() throws Exception {
        assertEquals(idsOf(fetch("/api/products/pos-catalog?page=0&size=4")),
                idsOf(fetch("/api/products/pos-catalog?size=4")));
        assertEquals(4, fetch("/api/products/pos-catalog?size=4").size());
    }

    @Test
    void pageAlone_usesTheDefaultPageSize() throws Exception {
        int total = fetch("/api/products/pos-catalog").size();

        assertEquals(Math.min(20, total), fetch("/api/products/pos-catalog?page=0").size());
    }

    @Test
    void nonsenseValuesAreClampedInsteadOfFailing() throws Exception {
        assertEquals(1, fetch("/api/products/pos-catalog?page=0&size=0").size(), "size 0 → 1");
        assertEquals(1, fetch("/api/products/pos-catalog?page=0&size=-5").size(), "negative size → 1");
        assertEquals(idsOf(fetch("/api/products/pos-catalog?page=0&size=2")),
                idsOf(fetch("/api/products/pos-catalog?page=-3&size=2")), "negative page → first page");
        int total = fetch("/api/products/pos-catalog").size();
        // (The 500 cap itself needs 500+ products to observe; here we only pin
        // that an absurd size is accepted rather than rejected.)
        assertEquals(Math.min(500, total), fetch("/api/products/pos-catalog?page=0&size=1000000").size(),
                "an absurd size is served, not rejected");
    }

    // The waiter grid searches/filters on the server so it can page; q and
    // categoryId narrow the same catalog and are paged like it.

    @Test
    void categoryId_narrowsTheCatalogToThatCategory_inNameOrder() throws Exception {
        List<Map<String, Object>> inCategory = fetch("/api/products/pos-catalog?categoryId=" + category.getId());

        assertEquals(List.of("Zz Page A", "Zz Page B", "Zz Page C", "Zz Page D", "Zz Page E", "Zz Twin", "Zz Twin"),
                names(inCategory), "only this category's sellable products, by name (hidden/inactive excluded)");
    }

    @Test
    void q_matchesNamesCaseInsensitively_andNeverLeaksNonCatalogProducts() throws Exception {
        assertEquals(List.of("Zz Page A"), names(fetch("/api/products/pos-catalog?q=zz page a")));
        // "Zz Page Hidden" / "Zz Page Inactive" match the term but are not in the catalog.
        assertEquals(SELLABLE_NAMES, names(fetch("/api/products/pos-catalog?q=ZZ PAGE")));
        assertTrue(fetch("/api/products/pos-catalog?q=no-such-product-xyz").isEmpty());
    }

    @Test
    void blankQ_isNoFilter() throws Exception {
        assertEquals(idsOf(fetch("/api/products/pos-catalog")), idsOf(fetch("/api/products/pos-catalog?q=  ")));
    }

    @Test
    void filteredPagesAddUpToTheFilteredCatalog_withNoGapOrRepeat() throws Exception {
        String filter = "q=zz&categoryId=" + category.getId();
        List<Map<String, Object>> all = fetch("/api/products/pos-catalog?" + filter);
        assertEquals(7, all.size());

        List<Map<String, Object>> stitched = new ArrayList<>();
        for (int page = 0; page < 1000; page++) {
            List<Map<String, Object>> chunk = fetch("/api/products/pos-catalog?" + filter + "&page=" + page + "&size=3");
            assertTrue(chunk.size() <= 3, "a page never exceeds the requested size");
            stitched.addAll(chunk);
            if (chunk.size() < 3) {
                break;
            }
        }

        assertEquals(idsOf(all), idsOf(stitched), "same products, same order, none skipped or repeated");
    }

    // ------------------------------------------------------------------

    private List<Map<String, Object>> fetch(String url) throws Exception {
        String body = mockMvc.perform(get(url))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        return objectMapper.readValue(body, PRODUCT_LIST);
    }

    private static List<String> names(List<Map<String, Object>> products) {
        return products.stream().map(p -> (String) p.get("nameEn")).toList();
    }

    private static List<Object> idsOf(List<Map<String, Object>> products) {
        return products.stream().map(p -> p.get("id")).toList();
    }

    private void createProduct(String nameEn, boolean active, boolean sellable) throws Exception {
        long unique = System.nanoTime();
        MvcResult result = mockMvc.perform(post("/api/products")
                        .with(user("owner@kaknnea.local").authorities(
                                new SimpleGrantedAuthority("ROLE_OWNER"),
                                new SimpleGrantedAuthority("PERM_CATALOG_ITEMS_CREATE")))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "sku": "PAGE-%d",
                                  "barcode": "PAGE-%d",
                                  "nameEn": "%s",
                                  "nameKm": "%s",
                                  "cost": 1.00,
                                  "price": 2.00,
                                  "taxRate": 0,
                                  "active": %b,
                                  "sellable": %b,
                                  "purchasable": false,
                                  "trackInventory": false,
                                  "productType": "SERVICE",
                                  "lowStockThreshold": 0,
                                  "categoryId": %d,
                                  "saleUnitId": %d,
                                  "purchaseUnitId": %d,
                                  "stockUnitId": %d
                                }
                                """.formatted(unique, unique, nameEn, nameEn, active, sellable, category.getId(),
                                each.getId(), each.getId(), each.getId())))
                .andReturn();
        assertEquals(200, result.getResponse().getStatus(),
                "creating fixture product '" + nameEn + "' failed: " + result.getResponse().getContentAsString());
    }
}
