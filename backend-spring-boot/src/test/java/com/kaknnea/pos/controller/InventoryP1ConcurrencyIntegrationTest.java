package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.reset;

import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.dto.InventoryDtos;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.service.AuditService;
import com.kaknnea.pos.service.InventoryService;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Callable;
import java.util.concurrent.CyclicBarrier;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.mock.mockito.SpyBean;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.TestPropertySource;

/**
 * Inventory P1: concurrent stock-ins on the same (store, product) - including the first-ever stock row - lose nothing
 * and raise no unexplained error, and a failure after the stock write rolls the stock AND the movement back. These
 * tests COMMIT (real threads, real database) and clean up what they made.
 */
@SpringBootTest
@TestPropertySource(locations = "classpath:application-test.properties")
class InventoryP1ConcurrencyIntegrationTest {

    @Autowired private InventoryService inventoryService;
    @Autowired private StoreRepository storeRepository;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private StockItemRepository stockItemRepository;
    @Autowired private JdbcTemplate jdbc;
    @SpyBean private AuditService auditService;

    private final List<Long> storeIds = new ArrayList<>();
    private final List<Long> productIds = new ArrayList<>();
    private final List<Long> categoryIds = new ArrayList<>();
    private final ExecutorService pool = Executors.newFixedThreadPool(4);

    @AfterEach
    void cleanUp() {
        reset(auditService);
        pool.shutdownNow();
        SecurityContextHolder.clearContext();
        for (Long id : productIds) {
            jdbc.update("delete from stock_movements where product_id = ?", id);
            jdbc.update("delete from stock_items where product_id = ?", id);
            jdbc.update("delete from products where id = ?", id);
        }
        for (Long id : categoryIds) {
            jdbc.update("delete from categories where id = ?", id);
        }
        for (Long id : storeIds) {
            jdbc.update("delete from stores where id = ?", id);
        }
    }

    private static void asInventoryUser() {
        SecurityContextHolder.getContext().setAuthentication(new UsernamePasswordAuthenticationToken(
                "cashier@kaknnea.local", "x", List.of(new SimpleGrantedAuthority("PERM_INVENTORY_MANAGE"))));
    }

    private Store newStore() {
        Store s = new Store();
        s.setName("P1 concurrency " + UUID.randomUUID().toString().substring(0, 6));
        s = storeRepository.saveAndFlush(s);
        storeIds.add(s.getId());
        return s;
    }

    private Product newProduct() {
        Category c = new Category();
        c.setNameEn("P1C");
        c.setNameKm("P1C");
        c.setActive(true);
        c = categoryRepository.save(c);
        categoryIds.add(c.getId());
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("P1C-" + sfx);
        p.setBarcode("P1CBC-" + sfx);
        p.setNameEn("Item " + sfx);
        p.setNameKm("Item");
        p.setPrice(new BigDecimal("50"));
        p.setCost(new BigDecimal("20"));
        p.setTaxEnabled(false);
        p.setTaxRate(0);
        p.setActive(true);
        p.setSellable(true);
        p.setTrackInventory(true);
        p.setCategory(c);
        p = productRepository.saveAndFlush(p);
        productIds.add(p.getId());
        return p;
    }

    private InventoryDtos.StockInRequest stockInRequest(Product p, Store s, int qty) {
        InventoryDtos.StockInRequest r = new InventoryDtos.StockInRequest();
        r.setProductId(p.getId());
        r.setStoreId(s.getId());
        r.setQuantity(new BigDecimal(qty));
        return r;
    }

    private void runConcurrentStockIns(Product p, Store s, int threads, int qty) throws Exception {
        CyclicBarrier barrier = new CyclicBarrier(threads);
        List<Future<Void>> futures = new ArrayList<>();
        for (int i = 0; i < threads; i++) {
            Callable<Void> task = () -> {
                asInventoryUser();
                barrier.await(10, TimeUnit.SECONDS);
                inventoryService.stockIn(stockInRequest(p, s, qty));
                return null;
            };
            futures.add(pool.submit(task));
        }
        for (Future<Void> f : futures) {
            f.get(30, TimeUnit.SECONDS); // any exception from a request fails the test
        }
    }

    private double stock(Product p, Store s) {
        return jdbc.queryForObject("select quantity from stock_items where product_id = ? and store_id = ?",
                Double.class, p.getId(), s.getId());
    }

    private int count(String sql, Object... args) {
        return jdbc.queryForObject(sql, Integer.class, args);
    }

    @Test
    void concurrentStockInsOnAnExistingRowAllApply() throws Exception {
        Store s = newStore();
        Product p = newProduct();
        StockItem item = new StockItem();
        item.setProduct(p);
        item.setStore(s);
        item.setQuantity(new BigDecimal("10"));
        item.setLowStockThreshold(BigDecimal.ZERO);
        stockItemRepository.saveAndFlush(item);

        runConcurrentStockIns(p, s, 4, 5);

        assertEquals(30, stock(p, s), 0.001, "10 + 4 x 5");
        assertEquals(4, count("select count(*) from stock_movements where product_id = ? and movement_type = 'STOCK_IN'", p.getId()));
    }

    @Test
    void concurrentFirstEverStockInsCreateOneRowAndLoseNothing() throws Exception {
        Store s = newStore();
        Product p = newProduct();

        runConcurrentStockIns(p, s, 4, 5);

        assertEquals(1, count("select count(*) from stock_items where product_id = ? and store_id = ?", p.getId(), s.getId()));
        assertEquals(20, stock(p, s), 0.001);
        assertEquals(4, count("select count(*) from stock_movements where product_id = ? and movement_type = 'STOCK_IN'", p.getId()));
    }

    @Test
    void aFailureAfterTheStockWriteRollsBackStockAndMovement() throws Exception {
        Store s = newStore();
        Product p = newProduct();
        StockItem item = new StockItem();
        item.setProduct(p);
        item.setStore(s);
        item.setQuantity(new BigDecimal("10"));
        item.setLowStockThreshold(BigDecimal.ZERO);
        stockItemRepository.saveAndFlush(item);
        asInventoryUser();
        doThrow(new IllegalStateException("audit down")).when(auditService).log(any(), eq("STOCK_IN"), any(), any(), any(), any());
        doThrow(new IllegalStateException("audit down")).when(auditService).log(any(), eq("STOCK_ADJUST"), any(), any(), any(), any());

        assertThrows(IllegalStateException.class, () -> inventoryService.stockIn(stockInRequest(p, s, 5)));
        InventoryDtos.StockAdjustRequest adj = new InventoryDtos.StockAdjustRequest();
        adj.setProductId(p.getId());
        adj.setStoreId(s.getId());
        adj.setQuantity(new BigDecimal("-4"));
        assertThrows(IllegalStateException.class, () -> inventoryService.adjust(adj));

        assertEquals(10, stock(p, s), 0.001, "stock write rolled back");
        assertEquals(0, count("select count(*) from stock_movements where product_id = ?", p.getId()), "movement rolled back");
    }
}
