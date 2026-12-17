package com.kaknnea.pos.controller;

import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.TableRepository;
import java.math.BigDecimal;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;

import static org.hamcrest.Matchers.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

/**
 * Exercises /api/public/qr/** end-to-end (real Spring context + DB, no
 * auth) — the one API surface in this backend an unauthenticated caller can
 * reach, so it's worth verifying the full request path rather than just the
 * service layer.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class QrMenuControllerIntegrationTest {

    @Autowired
    private MockMvc mockMvc;
    @Autowired
    private TableRepository tableRepository;
    @Autowired
    private CategoryRepository categoryRepository;
    @Autowired
    private ProductRepository productRepository;
    @Autowired
    private StockItemRepository stockItemRepository;
    @Autowired
    private StoreRepository storeRepository;

    private RestaurantTable table;
    private Product product;

    @BeforeEach
    void setUp() {
        table = new RestaurantTable();
        table.setTableNumber("QR-T-" + UUID.randomUUID().toString().substring(0, 8));
        table.setDisplayName("Table 5");
        table.setSection("First Floor");
        table.setStatus("AVAILABLE");
        table.setIsActive(true);
        table.setQrToken("qrtok-" + UUID.randomUUID());
        table = tableRepository.save(table);

        Category category = new Category();
        category.setNameEn("Drinks");
        category.setNameKm("ភេសជ្ជៈ");
        category.setActive(true);
        category = categoryRepository.save(category);

        String uniqueSuffix = UUID.randomUUID().toString().substring(0, 8);
        product = new Product();
        product.setSku("QR-SKU-" + uniqueSuffix);
        product.setBarcode("QR-BC-" + uniqueSuffix);
        product.setNameEn("QR Test Iced Coffee " + uniqueSuffix);
        product.setNameKm("កាហ្វេទឹកកកសាកល្បង");
        product.setPrice(new BigDecimal("7000"));
        product.setCost(new BigDecimal("3000"));
        product.setActive(true);
        product.setSellable(true);
        product.setCategory(category);
        product = productRepository.save(product);
    }

    @Test
    void getTable_validToken_returnsTableInfo() throws Exception {
        mockMvc.perform(get("/api/public/qr/tables/{token}", table.getQrToken()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.tableNumber", is(table.getTableNumber())))
                .andExpect(jsonPath("$.canOrder", is(true)));
    }

    @Test
    void getTable_unknownToken_returnsBadRequest() throws Exception {
        mockMvc.perform(get("/api/public/qr/tables/{token}", "does-not-exist"))
                .andExpect(status().isBadRequest());
    }

    @Test
    void getTable_inactiveTable_returnsBadRequest() throws Exception {
        table.setIsActive(false);
        tableRepository.save(table);

        mockMvc.perform(get("/api/public/qr/tables/{token}", table.getQrToken()))
                .andExpect(status().isBadRequest());
    }

    @Test
    void getTable_outOfOrder_reportsCannotOrderButStillResolves() throws Exception {
        table.setStatus("OUT_OF_ORDER");
        tableRepository.save(table);

        mockMvc.perform(get("/api/public/qr/tables/{token}", table.getQrToken()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.canOrder", is(false)));
    }

    @Test
    void listProducts_pagedAndFilteredByCategory_stitchesBackToTheWholeCategory() throws Exception {
        Category category = product.getCategory();
        saveProduct("QR Page B", "ខ", null, category, true);
        saveProduct("QR Page A", "ក", null, category, true);
        saveProduct("QR Page Inactive", "គ", null, category, false);
        // A product in another category must never appear under this one.
        Category other = new Category();
        other.setNameEn("Other");
        other.setNameKm("Other");
        other.setActive(true);
        saveProduct("QR Page Elsewhere", "ឃ", null, categoryRepository.save(other), true);

        String filter = "categoryId=" + category.getId();
        // By name: "QR Page A", "QR Page B", then "QR Test Iced Coffee ...".
        mockMvc.perform(get("/api/public/qr/products?" + filter + "&page=0&size=2"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$", hasSize(2)))
                .andExpect(jsonPath("$[0].nameEn", is("QR Page A")))
                .andExpect(jsonPath("$[1].nameEn", is("QR Page B")));
        mockMvc.perform(get("/api/public/qr/products?" + filter + "&page=1&size=2"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$", hasSize(1)))
                .andExpect(jsonPath("$[0].nameEn", is(product.getNameEn())));
        mockMvc.perform(get("/api/public/qr/products?" + filter + "&page=2&size=2"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$", hasSize(0)));
        // Filter without paging: every match, unchanged contract.
        mockMvc.perform(get("/api/public/qr/products?" + filter))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$", hasSize(3)));
    }

    @Test
    void listProducts_search_matchesEnglishKhmerAndDescription_caseInsensitively() throws Exception {
        Category category = product.getCategory();
        saveProduct("Zq Lemonade", "ទឹកក្រូចឆ្មារ", "Fresh and sour", category, true);
        saveProduct("Zq Tea", "តែ", "Served with lemon slice", category, true);
        saveProduct("Zq Hidden Lemon", "ស្ងាត់", null, category, false);

        // Scoped to this category: the seeded menu may have its own lemon items.
        String inCategory = "&categoryId=" + category.getId();
        mockMvc.perform(get("/api/public/qr/products?q=LEMON&page=0&size=10" + inCategory))
                .andExpect(status().isOk())
                // English name (Lemonade) + description (lemon slice); the inactive one stays out.
                .andExpect(jsonPath("$", hasSize(2)))
                .andExpect(jsonPath("$[0].nameEn", is("Zq Lemonade")))
                .andExpect(jsonPath("$[1].nameEn", is("Zq Tea")));
        mockMvc.perform(get("/api/public/qr/products?q=ក្រូច&page=0&size=10" + inCategory))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$", hasSize(1)))
                .andExpect(jsonPath("$[0].nameEn", is("Zq Lemonade")));
        mockMvc.perform(get("/api/public/qr/products?q=nothing-matches-this"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$", hasSize(0)));
    }

    @Test
    void listProducts_withoutParams_stillReturnsTheWholeMenu() throws Exception {
        Category category = product.getCategory();
        for (int i = 0; i < 25; i++) {
            saveProduct("QR Bulk %02d".formatted(i), "x", null, category, true);
        }

        // More than any page size the apps use, and no page/size sent — older
        // builds depend on getting everything back in one response.
        mockMvc.perform(get("/api/public/qr/products"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[?(@.nameEn =~ /QR Bulk .*/)]", hasSize(25)));
    }

    private Product saveProduct(String nameEn, String nameKm, String description, Category category, boolean active) {
        String suffix = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("QR-P-" + suffix);
        p.setBarcode("QR-PB-" + suffix);
        p.setNameEn(nameEn);
        p.setNameKm(nameKm);
        p.setDescription(description);
        p.setPrice(new BigDecimal("1000"));
        p.setCost(BigDecimal.ZERO);
        p.setActive(active);
        p.setSellable(true);
        p.setCategory(category);
        return productRepository.save(p);
    }

    @Test
    void listProducts_onlyReturnsActiveSellableProducts() throws Exception {
        String hiddenName = "QR Test Hidden Item " + UUID.randomUUID().toString().substring(0, 8);
        Product hidden = new Product();
        hidden.setSku("QR-HIDDEN-" + UUID.randomUUID().toString().substring(0, 8));
        hidden.setBarcode("QR-HBC-" + UUID.randomUUID().toString().substring(0, 8));
        hidden.setNameEn(hiddenName);
        hidden.setNameKm("Hidden");
        hidden.setPrice(new BigDecimal("1000"));
        hidden.setCost(BigDecimal.ZERO);
        hidden.setActive(false);
        hidden.setSellable(true);
        hidden.setCategory(product.getCategory());
        productRepository.save(hidden);

        mockMvc.perform(get("/api/public/qr/products"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[?(@.nameEn == '" + product.getNameEn() + "')]", hasSize(1)))
                .andExpect(jsonPath("$[?(@.nameEn == '" + hiddenName + "')]", hasSize(0)));
    }

    @Test
    void submitOrder_validRequest_createsHeldTicket() throws Exception {
        String body = """
                {
                  "tableToken": "%s",
                  "roundId": "round-abc",
                  "items": [ { "productId": %d, "quantity": 2 } ]
                }
                """.formatted(table.getQrToken(), product.getId());

        mockMvc.perform(post("/api/public/qr/orders")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.created", is(true)))
                .andExpect(jsonPath("$.itemCount", is(2)))
                .andExpect(jsonPath("$.grandTotal", is(14000.0)));
    }

    @Test
    void submitOrder_duplicateRoundId_doesNotCreateSecondOrder() throws Exception {
        String body = """
                {
                  "tableToken": "%s",
                  "roundId": "round-dup",
                  "items": [ { "productId": %d, "quantity": 1 } ]
                }
                """.formatted(table.getQrToken(), product.getId());

        String firstResponse = mockMvc.perform(post("/api/public/qr/orders")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();

        String secondResponse = mockMvc.perform(post("/api/public/qr/orders")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();

        assertSameSaleId(firstResponse, secondResponse);
    }

    @Test
    void submitOrder_secondRound_createsSeparateNewSale() throws Exception {
        String firstBody = """
                {
                  "tableToken": "%s",
                  "roundId": "round-1",
                  "items": [ { "productId": %d, "quantity": 1 } ]
                }
                """.formatted(table.getQrToken(), product.getId());
        mockMvc.perform(post("/api/public/qr/orders")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(firstBody))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.created", is(true)));

        String secondBody = """
                {
                  "tableToken": "%s",
                  "roundId": "round-2",
                  "items": [ { "productId": %d, "quantity": 1 } ]
                }
                """.formatted(table.getQrToken(), product.getId());

        // Every submission is now its own new Sale (mirrors the waiter-app
        // flow) — never merged onto a still-pending prior round.
        mockMvc.perform(post("/api/public/qr/orders")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(secondBody))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.created", is(true)))
                .andExpect(jsonPath("$.itemCount", is(1)));
    }

    @Test
    void submitOrder_unavailableProduct_returnsBadRequest() throws Exception {
        product.setSellable(false);
        productRepository.save(product);

        String body = """
                {
                  "tableToken": "%s",
                  "roundId": "round-unavail",
                  "items": [ { "productId": %d, "quantity": 1 } ]
                }
                """.formatted(table.getQrToken(), product.getId());

        mockMvc.perform(post("/api/public/qr/orders")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body))
                .andExpect(status().isBadRequest());
    }

    @Test
    void submitOrder_trackedProductWithNoStock_returnsBadRequest() throws Exception {
        product.setTrackInventory(true);
        productRepository.save(product);

        Store store = storeRepository.findAll().stream().findFirst()
                .orElseGet(() -> {
                    Store s = new Store();
                    s.setName("Test Store");
                    return storeRepository.save(s);
                });
        StockItem stockItem = new StockItem();
        stockItem.setProduct(product);
        stockItem.setStore(store);
        stockItem.setQuantity(BigDecimal.ZERO);
        stockItem.setLowStockThreshold(BigDecimal.TEN);
        stockItemRepository.save(stockItem);

        String body = """
                {
                  "tableToken": "%s",
                  "roundId": "round-outofstock",
                  "items": [ { "productId": %d, "quantity": 1 } ]
                }
                """.formatted(table.getQrToken(), product.getId());

        mockMvc.perform(post("/api/public/qr/orders")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message", containsString("Insufficient stock")));
    }

    @Test
    void submitOrder_trackedProductWithStock_succeeds() throws Exception {
        product.setTrackInventory(true);
        productRepository.save(product);

        Store store = storeRepository.findAll().stream().findFirst()
                .orElseGet(() -> {
                    Store s = new Store();
                    s.setName("Test Store");
                    return storeRepository.save(s);
                });
        StockItem stockItem = new StockItem();
        stockItem.setProduct(product);
        stockItem.setStore(store);
        stockItem.setQuantity(new BigDecimal("10"));
        stockItem.setLowStockThreshold(BigDecimal.ONE);
        stockItemRepository.save(stockItem);

        String body = """
                {
                  "tableToken": "%s",
                  "roundId": "round-instock",
                  "items": [ { "productId": %d, "quantity": 2 } ]
                }
                """.formatted(table.getQrToken(), product.getId());

        mockMvc.perform(post("/api/public/qr/orders")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.itemCount", is(2)));
    }

    @Test
    void listProducts_exposesLiveStockFields() throws Exception {
        product.setTrackInventory(true);
        productRepository.save(product);

        Store store = storeRepository.findAll().stream().findFirst()
                .orElseGet(() -> {
                    Store s = new Store();
                    s.setName("Test Store");
                    return storeRepository.save(s);
                });
        StockItem stockItem = new StockItem();
        stockItem.setProduct(product);
        stockItem.setStore(store);
        stockItem.setQuantity(new BigDecimal("2"));
        stockItem.setLowStockThreshold(new BigDecimal("5"));
        stockItemRepository.save(stockItem);

        mockMvc.perform(get("/api/public/qr/products"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[?(@.id == " + product.getId() + ")].trackInventory", contains(true)))
                .andExpect(jsonPath("$[?(@.id == " + product.getId() + ")].outOfStock", contains(false)))
                .andExpect(jsonPath("$[?(@.id == " + product.getId() + ")].lowStock", contains(true)));
    }

    @Test
    void submitOrder_unknownTable_returnsBadRequest() throws Exception {
        String body = """
                {
                  "tableToken": "does-not-exist",
                  "roundId": "round-x",
                  "items": [ { "productId": %d, "quantity": 1 } ]
                }
                """.formatted(product.getId());

        mockMvc.perform(post("/api/public/qr/orders")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body))
                .andExpect(status().isBadRequest());
    }

    private void assertSameSaleId(String firstJson, String secondJson) {
        String firstId = firstJson.split("\"saleId\":")[1].split(",")[0];
        String secondId = secondJson.split("\"saleId\":")[1].split(",")[0];
        org.junit.jupiter.api.Assertions.assertEquals(firstId, secondId);
    }
}
