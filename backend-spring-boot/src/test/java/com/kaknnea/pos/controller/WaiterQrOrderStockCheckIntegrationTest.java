package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import com.kaknnea.pos.testsupport.LegacyAuditMode;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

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
import jakarta.persistence.EntityManager;
import java.math.BigDecimal;
import java.util.UUID;
import org.junit.jupiter.api.Assumptions;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.test.context.support.WithMockUser;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;

/**
 * Pins the order-time stock check for waiter orders (POST /api/pos/waiter-orders) and customer QR orders
 * (POST /api/public/qr/orders).
 *
 * WHY it is skipped on a multi-store installation: neither order has a store when it is created. The sale has no shift yet (it is
 * HOLD / SUBMITTED), restaurant_tables, dining_sessions and sales carry no store column, the QR caller is anonymous and the waiter's
 * device sends no terminal id. The store of a sale's stock is the store of the shift that PAYS it (InventoryStoreResolver), which
 * is chosen later. With exactly one store in the system that store is unambiguous and the check runs; with several there is no
 * reliable answer, so SaleService#resolveSaleStoreForAvailabilityCheck returns null and the optional check is skipped. The
 * strict check (the stock is locked and taken) happens at payment, against the shift's store. These tests pin both behaviours so
 * a change is deliberate; they do not claim the multi-store behaviour is desirable (see LOCAL_STAGE14_REPORT.md).
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@LegacyAuditMode
@TestPropertySource(locations = "classpath:application-test.properties")
@WithMockUser(username = "cashier@kaknnea.local", authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT"})
class WaiterQrOrderStockCheckIntegrationTest {

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager em;
    @Autowired private StoreRepository storeRepository;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private StockItemRepository stockItemRepository;
    @Autowired private TableRepository tableRepository;

    private Store firstStore;
    private Product product;
    private RestaurantTable table;

    @BeforeEach
    void setUp() {
        firstStore = storeRepository.findAll().get(0);
        Category c = new Category();
        c.setNameEn("Stock check");
        c.setNameKm("Stock check");
        c.setActive(true);
        c = categoryRepository.save(c);
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("WQ-" + sfx);
        p.setBarcode("WQBC-" + sfx);
        p.setNameEn("Stock check item " + sfx);
        p.setNameKm("Stock check item");
        p.setPrice(new BigDecimal("3.00"));
        p.setCost(new BigDecimal("1.00"));
        p.setTaxEnabled(false);
        p.setTaxRate(0);
        p.setActive(true);
        p.setSellable(true);
        p.setTrackInventory(true);
        p.setCategory(c);
        product = productRepository.saveAndFlush(p);
        StockItem item = new StockItem();
        item.setProduct(product);
        item.setStore(firstStore);
        item.setQuantity(new BigDecimal("1"));
        item.setLowStockThreshold(BigDecimal.ZERO);
        stockItemRepository.saveAndFlush(item);

        RestaurantTable t = new RestaurantTable();
        t.setTableNumber("WQ-T-" + sfx);
        t.setDisplayName("WQ table");
        t.setStatus("AVAILABLE");
        t.setIsActive(true);
        t.setQrToken("qrtok-" + UUID.randomUUID());
        table = tableRepository.saveAndFlush(t);
    }

    private int waiterOrder(int quantity, String roundId) throws Exception {
        return mockMvc.perform(post("/api/pos/waiter-orders").contentType(MediaType.APPLICATION_JSON).content("""
                { "tableId": %d, "roundId": "%s", "items": [ { "productId": %d, "quantity": %d } ] }
                """.formatted(table.getId(), roundId, product.getId(), quantity))).andReturn().getResponse().getStatus();
    }

    private int qrOrder(int quantity, String roundId) throws Exception {
        return mockMvc.perform(post("/api/public/qr/orders").contentType(MediaType.APPLICATION_JSON).content("""
                { "tableToken": "%s", "roundId": "%s", "items": [ { "productId": %d, "quantity": %d } ] }
                """.formatted(table.getQrToken(), roundId, product.getId(), quantity))).andReturn().getResponse().getStatus();
    }

    private BigDecimal stock() {
        em.flush();
        em.clear();
        return (BigDecimal) em.createNativeQuery("select quantity from stock_items where product_id = ?1 and store_id = ?2")
                .setParameter(1, product.getId()).setParameter(2, firstStore.getId()).getSingleResult();
    }

    private int saleLinesFor(Product p) {
        em.flush();
        return ((Number) em.createNativeQuery("select count(*) from sale_lines where product_id = ?1")
                .setParameter(1, p.getId()).getSingleResult()).intValue();
    }

    @Test
    void withExactlyOneStore_anOrderBeyondTheStockIsRejectedAtOrderTime() throws Exception {
        Assumptions.assumeTrue(storeRepository.count() == 1, "needs a database with exactly one store");
        assertEquals(400, waiterOrder(5, "wq-single-w"));
        assertEquals(400, qrOrder(5, "wq-single-q"));
        assertEquals(0, saleLinesFor(product), "nothing was created");
        assertEquals(200, waiterOrder(1, "wq-single-ok"), "an order the stock covers still goes through");
    }

    @Test
    void withSeveralStores_theOrderTimeCheckIsSkipped_becauseTheOrderHasNoStoreYet() throws Exception {
        Store second = new Store();
        second.setName("Second " + UUID.randomUUID().toString().substring(0, 6));
        storeRepository.saveAndFlush(second);
        assertTrue(storeRepository.count() >= 2);

        // 5 ordered, 1 on hand in the only store that holds any: accepted, because there is no store to check against yet
        assertEquals(200, waiterOrder(5, "wq-multi-w"));
        assertEquals(200, qrOrder(5, "wq-multi-q"));
        assertEquals(2, saleLinesFor(product), "both orders were created");
        assertEquals(0, new BigDecimal("1").compareTo(stock()), "no stock moves at order time: it is taken (and strictly checked) at payment");
    }
}
