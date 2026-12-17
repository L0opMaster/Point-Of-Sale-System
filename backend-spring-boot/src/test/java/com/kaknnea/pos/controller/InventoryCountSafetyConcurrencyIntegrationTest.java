package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.dto.InventoryDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.InventorySnapshotRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.service.InventoryService;
import com.kaknnea.pos.service.InventorySnapshotService;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.CyclicBarrier;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import org.hibernate.resource.jdbc.spi.StatementInspector;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.autoconfigure.orm.jpa.HibernatePropertiesCustomizer;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.TestPropertySource;

/**
 * Inventory P2A (count safety) against the real database, with real threads. These tests COMMIT and clean up.
 *
 * <p>The double-post test has no sleeps: thread A is paused after it has locked its count lines and the product and
 * right before it selects the stock row; thread B is then started and the test waits until B is about to run its first
 * locking statement (a statement inspector signals it); only then is A released. With the old code B had already read
 * the lines as "not posted" and posted them a second time; with the line lock B waits for A and finds them posted.
 */
@SpringBootTest
@TestPropertySource(locations = "classpath:application-test.properties")
class InventoryCountSafetyConcurrencyIntegrationTest {

    @Autowired private InventoryService inventoryService;
    @Autowired private InventorySnapshotService inventorySnapshotService;
    @Autowired private InventorySnapshotRepository inventorySnapshotRepository;
    @Autowired private StoreRepository storeRepository;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private StockItemRepository stockItemRepository;
    @Autowired private JdbcTemplate jdbc;

    private static volatile Thread pausedThread;
    private static volatile Thread waiterThread;
    private static volatile CountDownLatch pausedReached = new CountDownLatch(0);
    private static volatile CountDownLatch waiterAtLock = new CountDownLatch(0);
    private static volatile CountDownLatch release = new CountDownLatch(0);

    @TestConfiguration
    static class StatementHooks {
        @Bean
        HibernatePropertiesCustomizer countStatementHooks() {
            StatementInspector inspector = sql -> {
                String lower = sql.toLowerCase();
                Thread current = Thread.currentThread();
                if (current == waiterThread && waiterAtLock.getCount() > 0 && lower.contains("for update")) {
                    waiterAtLock.countDown(); // B is about to run (and possibly block on) its first locking statement
                }
                if (current == pausedThread && pausedReached.getCount() > 0
                        && lower.contains("from stock_items") && lower.contains("for update")) {
                    pausedReached.countDown();
                    try {
                        release.await(30, TimeUnit.SECONDS);
                    } catch (InterruptedException e) {
                        Thread.currentThread().interrupt();
                    }
                }
                return sql;
            };
            return props -> props.put("hibernate.session_factory.statement_inspector", inspector);
        }
    }

    private final List<Long> storeIds = new ArrayList<>();
    private final List<Long> productIds = new ArrayList<>();
    private final List<Long> categoryIds = new ArrayList<>();
    private final ExecutorService pool = Executors.newFixedThreadPool(3);

    @AfterEach
    void cleanUp() {
        pausedThread = null;
        waiterThread = null;
        release.countDown();
        pool.shutdownNow();
        SecurityContextHolder.clearContext();
        for (Long id : productIds) {
            jdbc.update("delete from stock_movements where product_id = ?", id); // COUNT movements point at count lines
        }
        for (Long id : storeIds) {
            jdbc.update("delete from inventory_snapshots where store_id = ?", id);
        }
        for (Long id : productIds) {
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
        s.setName("P2A " + UUID.randomUUID().toString().substring(0, 6));
        s = storeRepository.saveAndFlush(s);
        storeIds.add(s.getId());
        return s;
    }

    private Product newProduct() {
        Category c = new Category();
        c.setNameEn("P2A");
        c.setNameKm("P2A");
        c.setActive(true);
        c = categoryRepository.save(c);
        categoryIds.add(c.getId());
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("P2A-" + sfx);
        p.setBarcode("P2ABC-" + sfx);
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

    private void stockRow(Store s, Product p, String qty) {
        StockItem item = new StockItem();
        item.setProduct(p);
        item.setStore(s);
        item.setQuantity(new BigDecimal(qty));
        item.setLowStockThreshold(BigDecimal.ZERO);
        stockItemRepository.saveAndFlush(item);
    }

    private static LocalDate randomDate() {
        return LocalDate.of(2040, 1, 1).plusDays((long) (Math.random() * 3000));
    }

    private InventoryDtos.InventoryCountPostRequest postRequest(LocalDate date, Store s) {
        InventoryDtos.InventoryCountPostRequest r = new InventoryDtos.InventoryCountPostRequest();
        r.setSnapshotDate(date);
        r.setStoreId(s.getId());
        return r;
    }

    private double stock(Store s, Product p) {
        return jdbc.queryForObject("select quantity from stock_items where product_id = ? and store_id = ?",
                Double.class, p.getId(), s.getId());
    }

    // ── Bug 2: two simultaneous posts of the same count ─────────────────

    @Test
    void twoConcurrentPostsOfTheSameCountApplyItOnce() throws Exception {
        Store s = newStore();
        Product p = newProduct();
        stockRow(s, p, "10");
        LocalDate date = randomDate();
        asInventoryUser();
        inventorySnapshotService.snapshot(date, s.getId());
        long snapshotId = inventorySnapshotRepository
                .findAllBySnapshotDateAndStoreIdOrderByProduct_NameEnAsc(date, s.getId()).get(0).getId();
        InventoryDtos.InventoryCountEntryRequest entry = new InventoryDtos.InventoryCountEntryRequest();
        entry.setSnapshotDate(date);
        entry.setStoreId(s.getId());
        entry.setSnapshotId(snapshotId);
        entry.setCountedQuantity(new BigDecimal("8"));
        inventoryService.recordCount(entry);
        // counted 8 against 10 in the system at count time: frozen variance -2. A sale then takes live stock to 7.
        jdbc.update("update stock_items set quantity = 7 where product_id = ? and store_id = ?", p.getId(), s.getId());
        SecurityContextHolder.clearContext();

        CountDownLatch reached = new CountDownLatch(1);
        CountDownLatch atLock = new CountDownLatch(1);
        CountDownLatch releaseLatch = new CountDownLatch(1);
        pausedReached = reached;
        waiterAtLock = atLock;
        release = releaseLatch;
        Future<?> a = pool.submit(() -> {
            pausedThread = Thread.currentThread();
            asInventoryUser();
            inventoryService.postCount(postRequest(date, s));
        });
        assertTrue(reached.await(20, TimeUnit.SECONDS), "A holds the count lines and the product, about to lock the stock row");
        Future<?> b = pool.submit(() -> {
            waiterThread = Thread.currentThread();
            asInventoryUser();
            inventoryService.postCount(postRequest(date, s));
        });
        assertTrue(atLock.await(20, TimeUnit.SECONDS), "B is at its first locking statement");
        releaseLatch.countDown();
        a.get(30, TimeUnit.SECONDS);
        Object postedAtAfterA = jdbc.queryForObject("select posted_at from inventory_snapshots where id = ?", Object.class, snapshotId);
        b.get(30, TimeUnit.SECONDS); // B either fails cleanly or returns without writing; any other exception fails the test

        assertEquals(5, stock(s, p), 0.001, "live 7 + frozen variance -2, applied once");
        assertEquals(1, jdbc.queryForObject(
                "select count(*) from stock_movements where product_id = ? and movement_type = 'COUNT'", Integer.class, p.getId()),
                "exactly one COUNT movement");
        assertEquals(-2.0, jdbc.queryForObject(
                "select quantity from stock_movements where product_id = ? and movement_type = 'COUNT'", Double.class, p.getId()), 0.001);
        assertEquals(-2.0, jdbc.queryForObject("select variance_quantity from inventory_snapshots where id = ?", Double.class, snapshotId),
                0.001, "the frozen variance is not overwritten");
        assertEquals(-2.0, jdbc.queryForObject("select applied_variance from inventory_snapshots where id = ?", Double.class, snapshotId),
                0.001);
        assertEquals("POSTED", jdbc.queryForObject("select count_status from inventory_snapshots where id = ?", String.class, snapshotId));
        assertNotNull(postedAtAfterA);
        assertEquals(postedAtAfterA, jdbc.queryForObject("select posted_at from inventory_snapshots where id = ?", Object.class, snapshotId),
                "posted_at stays from the first successful post");
    }

    // ── Bug 4: the database itself refuses a duplicate count line ────────

    @Test
    void theDatabaseRefusesTwoCountLinesForTheSameDateStoreAndProduct() {
        Store s = newStore();
        Product p = newProduct();
        LocalDate date = randomDate();
        String insert = "insert into inventory_snapshots (snapshot_date, product_id, store_id, quantity, count_status, created_at)"
                + " values (?, ?, ?, 5, 'SNAPSHOT', now())";
        jdbc.update(insert, date, p.getId(), s.getId());
        assertThrows(DataIntegrityViolationException.class, () -> jdbc.update(insert, date, p.getId(), s.getId()));
        // a different date or store is fine
        jdbc.update(insert, date.plusDays(1), p.getId(), s.getId());
        Store other = newStore();
        jdbc.update(insert, date, p.getId(), other.getId());
    }

    @Test
    void twoSimultaneousStartsOfTheSameCountCreateItOnce() throws Exception {
        Store s = newStore();
        Product p1 = newProduct();
        Product p2 = newProduct();
        stockRow(s, p1, "3");
        stockRow(s, p2, "4");
        LocalDate date = randomDate();
        CyclicBarrier barrier = new CyclicBarrier(2);
        List<Future<Boolean>> results = new ArrayList<>();
        for (int i = 0; i < 2; i++) {
            results.add(pool.submit(() -> {
                asInventoryUser();
                barrier.await(10, TimeUnit.SECONDS);
                try {
                    inventorySnapshotService.snapshot(date, s.getId());
                    return true;
                } catch (ApiException e) {
                    return false; // a clean business error: the count already exists
                }
            }));
        }
        int created = 0;
        for (Future<Boolean> f : results) {
            if (f.get(30, TimeUnit.SECONDS)) {
                created++;
            }
        }
        assertEquals(1, created, "exactly one start wins; the other gets a business error, not a server error");
        assertEquals(2, jdbc.queryForObject("select count(*) from inventory_snapshots where store_id = ? and snapshot_date = ?",
                Integer.class, s.getId(), date), "one line per product, no duplicates");
    }
}
