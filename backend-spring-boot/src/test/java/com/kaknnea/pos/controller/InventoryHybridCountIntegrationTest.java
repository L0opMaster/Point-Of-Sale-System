package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.dto.InventoryDtos;
import com.kaknnea.pos.dto.SaleDtos;
import com.kaknnea.pos.dto.ShiftDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.InventorySnapshotRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.service.InventoryService;
import com.kaknnea.pos.service.InventorySnapshotService;
import com.kaknnea.pos.service.SaleService;
import com.kaknnea.pos.service.ShiftService;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import org.hibernate.resource.jdbc.spi.StatementInspector;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.autoconfigure.orm.jpa.HibernatePropertiesCustomizer;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.TestPropertySource;

/**
 * Inventory P2B: the hybrid count. A physical count freezes {@code expected_at_count} (the stock row read under its
 * lock when the count is submitted) and {@code variance_quantity = counted - expected}; posting ADDS that variance to
 * the current stock instead of overwriting it with the counted quantity.
 *
 * <p>Real services, real database, real sales and refunds; these tests COMMIT and clean up. The concurrency tests have
 * no sleeps: one thread is paused right before it selects the stock row (it then holds its earlier locks), the other is
 * started and waits at a lock, and a statement hook tells the test when it got there.
 */
@SpringBootTest
@TestPropertySource(locations = "classpath:application-test.properties")
class InventoryHybridCountIntegrationTest {

    @Autowired private ShiftService shiftService;
    @Autowired private SaleService saleService;
    @Autowired private InventoryService inventoryService;
    @Autowired private InventorySnapshotService inventorySnapshotService;
    @Autowired private InventorySnapshotRepository inventorySnapshotRepository;
    @Autowired private RegisterRepository registerRepository;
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
    /** Where the paused thread stops: "STOCK_SELECT" (before its first stock-row lock) or "SECOND_PRODUCT_LOCK". */
    private static volatile String pauseMode = "STOCK_SELECT";
    /** What tells the test the waiting thread is about to run into a lock: "ANY_LOCK", "PRODUCT_LOCK" or "STOCK_SELECT". */
    private static volatile String waiterMode = "ANY_LOCK";
    private static final java.util.concurrent.atomic.AtomicInteger productLocksByPaused = new java.util.concurrent.atomic.AtomicInteger();

    private static boolean isProductLock(String lower) {
        return lower.contains("for update") && lower.contains("from products") && !lower.contains("stock_items");
    }

    private static boolean isStockSelect(String lower) {
        return lower.contains("for update") && lower.contains("from stock_items");
    }

    @TestConfiguration
    static class StatementHooks {
        @Bean
        HibernatePropertiesCustomizer hybridCountStatementHooks() {
            StatementInspector inspector = sql -> {
                String lower = sql.toLowerCase();
                Thread current = Thread.currentThread();
                if (current == waiterThread && waiterAtLock.getCount() > 0) {
                    boolean hit = switch (waiterMode) {
                        case "PRODUCT_LOCK" -> isProductLock(lower);
                        case "STOCK_SELECT" -> isStockSelect(lower);
                        default -> lower.contains("for update");
                    };
                    if (hit) {
                        waiterAtLock.countDown(); // the waiter is about to run (and possibly block on) this locking statement
                    }
                }
                if (current == pausedThread && pausedReached.getCount() > 0) {
                    boolean stop = "SECOND_PRODUCT_LOCK".equals(pauseMode)
                            ? isProductLock(lower) && productLocksByPaused.incrementAndGet() == 2
                            : isStockSelect(lower);
                    if (stop) {
                        pausedReached.countDown();
                        try {
                            release.await(30, TimeUnit.SECONDS);
                        } catch (InterruptedException e) {
                            Thread.currentThread().interrupt();
                        }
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
    private final List<Long> registerIds = new ArrayList<>();
    private final List<Long> saleIds = new ArrayList<>();
    private final ExecutorService pool = Executors.newFixedThreadPool(3);
    private final LocalDate date = LocalDate.of(2040, 1, 1).plusDays((long) (Math.random() * 3000));

    @BeforeEach
    void authenticate() {
        asCashier();
    }

    @AfterEach
    void cleanUp() {
        SeededUsersStoreAccess.revokeCommitted(jdbc);
        pausedThread = null;
        waiterThread = null;
        pauseMode = "STOCK_SELECT";
        waiterMode = "ANY_LOCK";
        productLocksByPaused.set(0);
        release.countDown();
        pool.shutdownNow();
        SecurityContextHolder.clearContext();
        for (Long saleId : saleIds) {
            quietly("delete from cash_events where sale_id = ?", saleId);
            quietly("delete from payments where sale_id = ?", saleId);
            quietly("delete from sale_lines where sale_id = ?", saleId);
            quietly("delete from sale_discounts where sale_id = ?", saleId);
            quietly("delete from order_audit_log where sale_id = ?", saleId);
            quietly("delete from audit_logs where entity = 'Sale' and entity_id = ?", String.valueOf(saleId));
        }
        for (Long registerId : registerIds) {
            for (Long shiftId : jdbc.queryForList("select id from shifts where register_id = ?", Long.class, registerId)) {
                quietly("delete from audit_logs where entity = 'Shift' and entity_id = ?", String.valueOf(shiftId));
                for (Long eventId : jdbc.queryForList("select id from cash_events where shift_id = ?", Long.class, shiftId)) {
                    quietly("delete from audit_logs where entity = 'CashEvent' and entity_id = ?", String.valueOf(eventId));
                }
                quietly("delete from payments where shift_id = ?", shiftId);
            }
            quietly("delete from cash_events where shift_id in (select id from shifts where register_id = ?)", registerId);
        }
        for (Long saleId : saleIds) {
            quietly("delete from sales where id = ?", saleId);
        }
        for (Long registerId : registerIds) {
            quietly("delete from shift_z_reports where shift_id in (select id from shifts where register_id = ?)", registerId);
            quietly("delete from shifts where register_id = ?", registerId);
            quietly("delete from registers where id = ?", registerId);
        }
        for (Long id : productIds) {
            quietly("delete from stock_movements where product_id = ?", id); // COUNT movements point at count lines
        }
        for (Long id : storeIds) {
            quietly("delete from audit_logs where entity = 'InventorySnapshot' and entity_id in "
                    + "(select cast(id as char) from inventory_snapshots where store_id = ?)", id);
            quietly("delete from inventory_snapshots where store_id = ?", id);
        }
        for (Long id : productIds) {
            quietly("delete from stock_items where product_id = ?", id);
            quietly("delete from products where id = ?", id);
        }
        for (Long id : categoryIds) {
            quietly("delete from categories where id = ?", id);
        }
        for (Long id : storeIds) {
            quietly("delete from stores where id = ?", id);
        }
    }

    private void quietly(String sql, Object arg) {
        try {
            jdbc.update(sql, arg);
        } catch (Exception ignored) {
            // a table this build does not have, or a row already gone
        }
    }

    private static void asCashier() {
        List<SimpleGrantedAuthority> auths = new ArrayList<>();
        for (String a : new String[] {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_POS_REFUND", "PERM_INVENTORY_MANAGE"}) {
            auths.add(new SimpleGrantedAuthority(a));
        }
        SecurityContextHolder.getContext()
                .setAuthentication(new UsernamePasswordAuthenticationToken("cashier@kaknnea.local", "x", auths));
    }

    // ── fixtures ────────────────────────────────────────────────────────

    private Store newStore() {
        Store s = new Store();
        s.setName("P2B " + UUID.randomUUID().toString().substring(0, 6));
        s = storeRepository.saveAndFlush(s);
        storeIds.add(s.getId());
        return s;
    }

    private Product newProduct() {
        Category c = new Category();
        c.setNameEn("P2B");
        c.setNameKm("P2B");
        c.setActive(true);
        c = categoryRepository.save(c);
        categoryIds.add(c.getId());
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("P2B-" + sfx);
        p.setBarcode("P2BBC-" + sfx);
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

    private record Fx(Store store, Product product) {}

    /** A store of its own with the product at {@code qty}, a register in it and an open shift (so real sales run there). */
    private Fx shopWithShift(String qty) {
        Store s = newStore();
        Product p = newProduct();
        stockRow(s, p, qty);
        Register r = new Register();
        r.setStore(s);
        r.setCode("HC-" + UUID.randomUUID().toString().substring(0, 8));
        r.setName("Hybrid count");
        r = registerRepository.saveAndFlush(r);
        registerIds.add(r.getId());
        SeededUsersStoreAccess.grantCommitted(jdbc, r.getStore().getId());
        ShiftDtos.OpenShiftRequest open = new ShiftDtos.OpenShiftRequest();
        open.setOpeningCash(new BigDecimal("100"));
        open.setRegisterId(r.getId());
        shiftService.open(open);
        return new Fx(s, p);
    }

    private long createSale(Fx f, int qty) {
        SaleDtos.SaleLineRequest line = new SaleDtos.SaleLineRequest();
        line.setProductId(f.product().getId());
        line.setQuantity(new BigDecimal(qty));
        SaleDtos.SaleCreateRequest create = new SaleDtos.SaleCreateRequest();
        create.setLines(List.of(line));
        Long id = saleService.create(create).getId();
        saleIds.add(id);
        return id;
    }

    private void pay(long saleId, int amount) {
        SaleDtos.PaymentRequest payment = new SaleDtos.PaymentRequest();
        payment.setMethod("CASH");
        payment.setAmount(new BigDecimal(amount));
        SaleDtos.PayRequest request = new SaleDtos.PayRequest();
        request.setPayments(List.of(payment));
        saleService.pay(saleId, request);
    }

    /** A paid sale of {@code qty} units (price 50): a SALE movement of -qty. Returns the sale id. */
    private long sell(Fx f, int qty) {
        long id = createSale(f, qty);
        pay(id, 50 * qty);
        return id;
    }

    private void refundAll(long saleId, int amount) {
        SaleDtos.RefundRequest r = new SaleDtos.RefundRequest();
        r.setAmount(new BigDecimal(amount));
        r.setMethod("CASH");
        r.setReason("hybrid count test");
        r.setManagerEmail("manager@kaknnea.local");
        r.setManagerPassword("Password123!");
        saleService.refund(saleId, r);
    }

    private void stockIn(Fx f, int qty) {
        InventoryDtos.StockInRequest r = new InventoryDtos.StockInRequest();
        r.setProductId(f.product().getId());
        r.setStoreId(f.store().getId());
        r.setQuantity(new BigDecimal(qty));
        inventoryService.stockIn(r);
    }

    private void adjust(Fx f, int delta) {
        InventoryDtos.StockAdjustRequest r = new InventoryDtos.StockAdjustRequest();
        r.setProductId(f.product().getId());
        r.setStoreId(f.store().getId());
        r.setQuantity(new BigDecimal(delta));
        inventoryService.adjust(r);
    }

    private void snapshot(Store s) {
        inventorySnapshotService.snapshot(date, s.getId());
    }

    private long line(Fx f) {
        return inventorySnapshotRepository.findAllBySnapshotDateAndStoreIdOrderByProduct_NameEnAsc(date, f.store().getId())
                .stream().filter(x -> x.getProduct().getId().equals(f.product().getId())).findFirst().orElseThrow().getId();
    }

    private InventoryDtos.InventoryCountEntryResponse count(Fx f, String counted) {
        return count(line(f), f.store(), counted);
    }

    private InventoryDtos.InventoryCountEntryResponse count(long lineId, Store s, String counted) {
        InventoryDtos.InventoryCountEntryRequest r = new InventoryDtos.InventoryCountEntryRequest();
        r.setSnapshotDate(date);
        r.setStoreId(s.getId());
        r.setSnapshotId(lineId);
        r.setCountedQuantity(new BigDecimal(counted));
        return inventoryService.recordCount(r);
    }

    private InventoryDtos.InventoryCountPostResponse post(Store s) {
        InventoryDtos.InventoryCountPostRequest r = new InventoryDtos.InventoryCountPostRequest();
        r.setSnapshotDate(date);
        r.setStoreId(s.getId());
        return inventoryService.postCount(r);
    }

    private double stock(Fx f) {
        return stock(f.store(), f.product());
    }

    private double stock(Store s, Product p) {
        return jdbc.queryForObject("select quantity from stock_items where product_id = ? and store_id = ?",
                Double.class, p.getId(), s.getId());
    }

    private Map<String, Object> row(long lineId) {
        return jdbc.queryForMap("select * from inventory_snapshots where id = ?", lineId);
    }

    private static double num(Object o) {
        return ((Number) o).doubleValue();
    }

    private int movements(Product p, String type) {
        return jdbc.queryForObject("select count(*) from stock_movements where product_id = ? and movement_type = ?",
                Integer.class, p.getId(), type);
    }

    private double countMovementQty(Product p) {
        return jdbc.queryForObject("select quantity from stock_movements where product_id = ? and movement_type = 'COUNT'",
                Double.class, p.getId());
    }

    /** The invariants of a posted line: stock after = stock before + applied_variance, applied = counted - expected. */
    private void assertPostedLine(long lineId, double stockBeforePost, double stockAfterPost, double expectedAtCount, double counted) {
        Map<String, Object> r = row(lineId);
        assertEquals("POSTED", r.get("count_status"));
        assertEquals(expectedAtCount, num(r.get("expected_at_count")), 0.001);
        assertEquals(counted - expectedAtCount, num(r.get("variance_quantity")), 0.001);
        assertEquals(counted - expectedAtCount, num(r.get("applied_variance")), 0.001);
        assertEquals(stockBeforePost + num(r.get("applied_variance")), stockAfterPost, 0.001);
        assertNotNull(r.get("counted_at"));
        assertNotNull(r.get("counted_by_id"));
        assertNotNull(r.get("posted_at"));
        assertNotNull(r.get("posted_by_id"));
    }

    // ── A-G: the model ──────────────────────────────────────────────────

    @Test
    void aBasicCount_noMovements() {
        Fx f = shopWithShift("10");
        snapshot(f.store());
        InventoryDtos.InventoryCountEntryResponse entry = count(f, "8");
        assertEquals(10, entry.getExpectedAtCount().doubleValue(), 0.001);
        assertEquals(-2, entry.getVarianceQuantity().doubleValue(), 0.001);
        assertEquals("COUNTED", entry.getCountStatus());
        assertNotNull(entry.getCountedAt());

        post(f.store());

        assertEquals(8, stock(f), 0.001);
        assertEquals(-2, countMovementQty(f.product()), 0.001);
        assertPostedLine(line(f), 10, 8, 10, 8);
    }

    @Test
    void bSaleBeforeThePhysicalCount() {
        Fx f = shopWithShift("10");
        snapshot(f.store());
        sell(f, 3); // 7
        InventoryDtos.InventoryCountEntryResponse entry = count(f, "8");
        assertEquals(7, entry.getExpectedAtCount().doubleValue(), 0.001, "the sale before the count is part of the expected quantity");
        assertEquals(1, entry.getVarianceQuantity().doubleValue(), 0.001);

        post(f.store());

        assertEquals(8, stock(f), 0.001);
        assertEquals(1, countMovementQty(f.product()), 0.001);
        assertEquals(1, movements(f.product(), "SALE"));
        assertPostedLine(line(f), 7, 8, 7, 8);
    }

    @Test
    void cSaleAfterThePhysicalCount_survivesThePost() {
        Fx f = shopWithShift("10");
        snapshot(f.store());
        sell(f, 3); // 7
        count(f, "8"); // expected 7, variance +1
        sell(f, 2); // 5, after the count
        assertEquals(5, stock(f), 0.001);

        post(f.store());

        assertEquals(6, stock(f), 0.001, "live 5 + frozen variance 1; NOT the counted 8");
        assertEquals(1, countMovementQty(f.product()), 0.001);
        assertEquals(2, movements(f.product(), "SALE"));
        assertPostedLine(line(f), 5, 6, 7, 8);
    }

    @Test
    void dStockInAfterThePhysicalCount_survivesThePost() {
        Fx f = shopWithShift("10");
        snapshot(f.store());
        sell(f, 3); // 7
        count(f, "8"); // expected 7, +1
        stockIn(f, 5); // 12
        post(f.store());
        assertEquals(13, stock(f), 0.001);
        assertPostedLine(line(f), 12, 13, 7, 8);
    }

    @Test
    void eRefundAfterThePhysicalCount_survivesThePost() {
        Fx f = shopWithShift("10");
        snapshot(f.store());
        long sale = sell(f, 3); // 7
        count(f, "8"); // expected 7, +1
        refundAll(sale, 150); // +3 back: 10
        assertEquals(10, stock(f), 0.001);
        post(f.store());
        assertEquals(11, stock(f), 0.001);
        assertPostedLine(line(f), 10, 11, 7, 8);
    }

    @Test
    void fAdjustmentAfterThePhysicalCount_survivesThePost() {
        Fx f = shopWithShift("10");
        snapshot(f.store());
        count(f, "8"); // expected 10, -2
        adjust(f, -1); // 9
        post(f.store());
        assertEquals(7, stock(f), 0.001);
        assertPostedLine(line(f), 9, 7, 10, 8);
    }

    @Test
    void gSeveralMovementsBetweenSnapshotCountAndPost() {
        Fx f = shopWithShift("10");
        snapshot(f.store());
        long firstSale = sell(f, 3); // 7
        stockIn(f, 4); // 11
        adjust(f, -1); // 10
        InventoryDtos.InventoryCountEntryResponse entry = count(f, "9");
        assertEquals(10, entry.getExpectedAtCount().doubleValue(), 0.001);
        assertEquals(-1, entry.getVarianceQuantity().doubleValue(), 0.001);
        refundAll(firstSale, 150); // 13
        stockIn(f, 2); // 15
        sell(f, 1); // 14
        adjust(f, -2); // 12
        assertEquals(12, stock(f), 0.001);

        post(f.store());

        assertEquals(11, stock(f), 0.001, "12 - 1");
        assertPostedLine(line(f), 12, 11, 10, 9);
    }

    // ── a correction that would take stock below zero is refused, atomically ─

    @Test
    void aPostThatWouldMakeStockNegativeIsRefused_andChangesNothing() {
        Fx f = shopWithShift("10");
        Product second = newProduct();
        stockRow(f.store(), second, "10");
        snapshot(f.store());
        count(f, "9"); // -1, would be fine
        long secondLine = inventorySnapshotRepository.findAllBySnapshotDateAndStoreIdOrderByProduct_NameEnAsc(date, f.store().getId())
                .stream().filter(x -> x.getProduct().getId().equals(second.getId())).findFirst().orElseThrow().getId();
        count(secondLine, f.store(), "2"); // -8
        adjust(new Fx(f.store(), second), -5); // live 5; 5 - 8 = -3
        double firstBefore = stock(f);

        ApiException e = assertThrows(ApiException.class, () -> post(f.store()));
        assertTrue(e.getMessage().contains("count it again"), e.getMessage());

        assertEquals(firstBefore, stock(f), 0.001, "the whole post is rolled back, not just the failing line");
        assertEquals(5, stock(f.store(), second), 0.001);
        assertEquals(0, movements(f.product(), "COUNT"));
        assertEquals(0, movements(second, "COUNT"));
        for (long lineId : List.of(line(f), secondLine)) {
            Map<String, Object> r = row(lineId);
            assertEquals("COUNTED", r.get("count_status"));
            assertNull(r.get("applied_variance"), "applied_variance stays unset after a refused post");
            assertNull(r.get("posted_at"), "posted_at stays unset");
            assertNull(r.get("posted_by_id"), "posted_by stays unset");
        }

        // counting it again freezes a fresh expected quantity and the post then works
        count(secondLine, f.store(), "4"); // expected 5, -1
        post(f.store());
        assertEquals(4, stock(f.store(), second), 0.001);
        assertEquals(9, stock(f), 0.001);
    }

    @Test
    void aLineEnteredBeforeTheHybridModelMustBeCountedAgainBeforePosting() {
        Fx f = shopWithShift("10");
        snapshot(f.store());
        long id = line(f);
        // what the old model left behind: counted, status COUNTED, nothing recording when or against what
        jdbc.update("update inventory_snapshots set counted_quantity = 8, variance_quantity = -2, count_status = 'COUNTED' where id = ?", id);

        assertThrows(ApiException.class, () -> post(f.store()));
        assertEquals(10, stock(f), 0.001);
        assertEquals(0, movements(f.product(), "COUNT"));
        assertNull(row(id).get("expected_at_count"), "legacy values are not invented");

        count(f, "8");
        post(f.store());
        assertEquals(8, stock(f), 0.001);
    }

    // ── I: count-entry concurrency ──────────────────────────────────────

    @Test
    void twoUsersCountingTheSameLineLeaveOneConsistentFrozenEvent() throws Exception {
        Fx f = shopWithShift("10");
        snapshot(f.store());
        long id = line(f);
        CountDownLatch reached = new CountDownLatch(1);
        CountDownLatch atLock = new CountDownLatch(1);
        CountDownLatch releaseLatch = new CountDownLatch(1);
        pausedReached = reached;
        waiterAtLock = atLock;
        release = releaseLatch;
        Future<?> a = pool.submit(() -> {
            pausedThread = Thread.currentThread();
            asCashier();
            count(id, f.store(), "6");
        });
        assertTrue(reached.await(20, TimeUnit.SECONDS), "A holds the line and the product, about to read the stock row");
        Future<?> b = pool.submit(() -> {
            waiterThread = Thread.currentThread();
            asCashier();
            count(id, f.store(), "9");
        });
        assertTrue(atLock.await(20, TimeUnit.SECONDS));
        releaseLatch.countDown();
        a.get(30, TimeUnit.SECONDS);
        b.get(30, TimeUnit.SECONDS);

        Map<String, Object> r = row(id);
        assertEquals(9, num(r.get("counted_quantity")), 0.001, "the second submission is the one that stands");
        assertEquals(10, num(r.get("expected_at_count")), 0.001);
        assertEquals(-1, num(r.get("variance_quantity")), 0.001, "variance always matches counted - expected of the same submission");
        assertEquals("COUNTED", r.get("count_status"));
        assertNotNull(r.get("counted_at"));
        assertNotNull(r.get("counted_by_id"));
    }

    // ── count entry versus a sale, both orders ──────────────────────────

    @Test
    void aCountEntryAndASaleOfTheSameProductAreSerialised_countFirst() throws Exception {
        Fx f = shopWithShift("10");
        long saleId = createSale(f, 3);
        snapshot(f.store());
        long id = line(f);
        CountDownLatch reached = new CountDownLatch(1);
        CountDownLatch atLock = new CountDownLatch(1);
        CountDownLatch releaseLatch = new CountDownLatch(1);
        pausedReached = reached;
        waiterAtLock = atLock;
        release = releaseLatch;
        Future<?> counting = pool.submit(() -> {
            pausedThread = Thread.currentThread();
            asCashier();
            count(id, f.store(), "8");
        });
        assertTrue(reached.await(20, TimeUnit.SECONDS));
        Future<?> selling = pool.submit(() -> {
            waiterThread = Thread.currentThread();
            asCashier();
            pay(saleId, 150);
        });
        assertTrue(atLock.await(20, TimeUnit.SECONDS));
        releaseLatch.countDown();
        counting.get(30, TimeUnit.SECONDS);
        selling.get(30, TimeUnit.SECONDS);

        assertEquals(10, num(row(id).get("expected_at_count")), 0.001, "the sale waited for the count: it is after it");
        assertEquals(7, stock(f), 0.001);
        post(f.store());
        assertEquals(5, stock(f), 0.001, "live 7 + (8 - 10)");
    }

    @Test
    void aCountEntryAndASaleOfTheSameProductAreSerialised_saleFirst() throws Exception {
        Fx f = shopWithShift("10");
        long saleId = createSale(f, 3);
        snapshot(f.store());
        long id = line(f);
        CountDownLatch reached = new CountDownLatch(1);
        CountDownLatch atLock = new CountDownLatch(1);
        CountDownLatch releaseLatch = new CountDownLatch(1);
        pausedReached = reached;
        waiterAtLock = atLock;
        release = releaseLatch;
        Future<?> selling = pool.submit(() -> {
            pausedThread = Thread.currentThread();
            asCashier();
            pay(saleId, 150);
        });
        assertTrue(reached.await(20, TimeUnit.SECONDS), "the sale holds the product and is about to lock the stock row");
        Future<?> counting = pool.submit(() -> {
            waiterThread = Thread.currentThread();
            asCashier();
            count(id, f.store(), "8");
        });
        assertTrue(atLock.await(20, TimeUnit.SECONDS));
        releaseLatch.countDown();
        selling.get(30, TimeUnit.SECONDS);
        counting.get(30, TimeUnit.SECONDS);

        assertEquals(7, num(row(id).get("expected_at_count")), 0.001, "the count waited for the sale: it sees it");
        assertEquals(7, stock(f), 0.001);
        post(f.store());
        assertEquals(8, stock(f), 0.001);
    }

    // ── J: store isolation ──────────────────────────────────────────────

    @Test
    void twoStoresWithTheSameProductNeverAffectEachOther() {
        Store a = newStore();
        Store b = newStore();
        Product p = newProduct();
        stockRow(a, p, "10");
        stockRow(b, p, "20");
        snapshot(a);
        snapshot(b);
        Fx inA = new Fx(a, p);
        Fx inB = new Fx(b, p);
        count(inB, "15"); // store B: expected 20, -5
        adjust(inA, -1); // store A moves on: 9
        post(b);

        assertEquals(9, stock(a, p), 0.001, "store A untouched by store B's count");
        assertEquals(15, stock(b, p), 0.001);
        assertEquals(20, num(row(line(inB)).get("expected_at_count")), 0.001, "expected comes from store B's own stock row");
        assertEquals("SNAPSHOT", row(line(inA)).get("count_status"));
        assertEquals(0, jdbc.queryForObject("select count(*) from stock_movements where product_id = ? and store_id = ? and movement_type = 'COUNT'",
                Integer.class, p.getId(), a.getId()));
    }

    // ── K / L: immutability, traceability, audit ────────────────────────

    @Test
    void aPostedLineIsFrozen_theCountMovementPointsAtIt_andBothStepsAreAudited() {
        Fx f = shopWithShift("10");
        snapshot(f.store());
        long id = line(f);
        count(f, "8");
        post(f.store());
        Map<String, Object> posted = row(id);

        assertThrows(ApiException.class, () -> count(id, f.store(), "3"));
        Map<String, Object> after = row(id);
        for (String column : List.of("counted_quantity", "counted_at", "counted_by_id", "expected_at_count", "variance_quantity",
                "applied_variance", "posted_at", "posted_by_id", "count_status")) {
            assertEquals(posted.get(column), after.get(column), column + " must not change once posted");
        }

        assertEquals(id, jdbc.queryForObject("select inventory_snapshot_id from stock_movements where product_id = ? and movement_type = 'COUNT'",
                Long.class, f.product().getId()), "the COUNT movement points at its count line");
        assertEquals(num(after.get("applied_variance")), countMovementQty(f.product()), 0.001);
        assertEquals(1, jdbc.queryForObject("select count(*) from audit_logs where entity = 'InventorySnapshot' and entity_id = ? and action = 'INVENTORY_COUNT_ENTRY'",
                Integer.class, String.valueOf(id)));
        assertEquals(1, jdbc.queryForObject("select count(*) from audit_logs where entity = 'InventorySnapshot' and entity_id = ? and action = 'INVENTORY_COUNT_POST'",
                Integer.class, String.valueOf(id)));
    }

    @Test
    void severalProductsInOneCountAreCalculatedIndependently() {
        Fx f = shopWithShift("10");
        Product second = newProduct();
        stockRow(f.store(), second, "30");
        snapshot(f.store());
        sell(f, 4); // product one: 6
        count(f, "5"); // expected 6, -1
        long secondLine = inventorySnapshotRepository.findAllBySnapshotDateAndStoreIdOrderByProduct_NameEnAsc(date, f.store().getId())
                .stream().filter(x -> x.getProduct().getId().equals(second.getId())).findFirst().orElseThrow().getId();
        count(secondLine, f.store(), "33"); // expected 30, +3
        InventoryDtos.InventoryCountPostResponse result = post(f.store());

        assertEquals(2, result.getItemsPosted());
        assertEquals(5, stock(f), 0.001);
        assertEquals(33, stock(f.store(), second), 0.001);
        assertEquals(6, num(row(line(f)).get("expected_at_count")), 0.001);
        assertEquals(30, num(row(secondLine).get("expected_at_count")), 0.001);
    }

    // ── the locking SELECT locks only the stock row (no product / store / unit join locks) ──

    /** A store with two products (10 each), a register and an open shift. */
    private record Fx2(Store store, Product first, Product second) {}

    private Fx2 shopWithTwoProducts() {
        Fx one = shopWithShift("10");
        Product second = newProduct();
        stockRow(one.store(), second, "10");
        return new Fx2(one.store(), one.product(), second);
    }

    private long createTwoLineSale(Fx2 f) {
        SaleDtos.SaleLineRequest l1 = new SaleDtos.SaleLineRequest();
        l1.setProductId(f.first().getId());
        l1.setQuantity(new BigDecimal("2"));
        SaleDtos.SaleLineRequest l2 = new SaleDtos.SaleLineRequest();
        l2.setProductId(f.second().getId());
        l2.setQuantity(new BigDecimal("3"));
        SaleDtos.SaleCreateRequest create = new SaleDtos.SaleCreateRequest();
        create.setLines(List.of(l1, l2));
        Long id = saleService.create(create).getId();
        saleIds.add(id);
        return id;
    }

    private void arm(String pause, String waiter) {
        pauseMode = pause;
        waiterMode = waiter;
        productLocksByPaused.set(0);
        pausedReached = new CountDownLatch(1);
        waiterAtLock = new CountDownLatch(1);
        release = new CountDownLatch(1);
    }

    /**
     * First runs, as thread A, a two-line sale (product 1 then product 2) and stops it right before it locks product 2 -
     * so it already holds everything its first line's stock lock took. Then thread B runs a single-product operation on
     * product 2. With the old joined FOR UPDATE, A's first line also held the store / unit rows that B's stock lock
     * needs while B held the product A needs next: an InnoDB deadlock. With a stock-row-only lock they do not touch.
     */
    private void multiLineSaleVersusSingleProductOperation(Fx2 f, Runnable operationOnSecondProduct) throws Exception {
        long saleId = createTwoLineSale(f);
        arm("SECOND_PRODUCT_LOCK", "STOCK_SELECT");
        Future<?> a = pool.submit(() -> {
            pausedThread = Thread.currentThread();
            asCashier();
            pay(saleId, 250);
        });
        assertTrue(pausedReached.await(20, TimeUnit.SECONDS), "the sale holds its first line's locks and is about to lock product 2");
        Future<?> b = pool.submit(() -> {
            waiterThread = Thread.currentThread();
            asCashier();
            operationOnSecondProduct.run();
        });
        assertTrue(waiterAtLock.await(20, TimeUnit.SECONDS), "B holds product 2 and is about to lock its stock row");
        release.countDown();
        a.get(30, TimeUnit.SECONDS); // a deadlock victim shows up here or below
        b.get(30, TimeUnit.SECONDS);
    }

    @Test
    void aMultiLineSaleAndAStockInOfItsSecondProductDoNotDeadlock() throws Exception {
        Fx2 f = shopWithTwoProducts();
        multiLineSaleVersusSingleProductOperation(f,
                () -> stockIn(new Fx(f.store(), f.second()), 5));
        assertEquals(8, stock(f.store(), f.first()), 0.001);
        assertEquals(12, stock(f.store(), f.second()), 0.001, "10 - 3 sold + 5 received");
        assertEquals(1, movements(f.second(), "SALE"));
        assertEquals(1, movements(f.second(), "STOCK_IN"));
    }

    @Test
    void aMultiLineSaleAndACountEntryOfItsSecondProductDoNotDeadlock() throws Exception {
        Fx2 f = shopWithTwoProducts();
        snapshot(f.store());
        long secondLine = inventorySnapshotRepository.findAllBySnapshotDateAndStoreIdOrderByProduct_NameEnAsc(date, f.store().getId())
                .stream().filter(x -> x.getProduct().getId().equals(f.second().getId())).findFirst().orElseThrow().getId();
        multiLineSaleVersusSingleProductOperation(f, () -> count(secondLine, f.store(), "9"));
        assertEquals(7, stock(f.store(), f.second()), 0.001);
        Map<String, Object> r = row(secondLine);
        assertEquals("COUNTED", r.get("count_status"));
        assertEquals(num(r.get("counted_quantity")) - num(r.get("expected_at_count")), num(r.get("variance_quantity")), 0.001);
        // the count holds product 2 before the sale reaches it, so it is first: the sale of product 2 comes after the count
        assertEquals(10, num(r.get("expected_at_count")), 0.001);
    }

    // ── count entry versus another stock mutation, both orders ──────────

    /**
     * @param countFirst true: the count entry takes its locks first and the mutation must wait for it;
     *     false: the mutation takes them first and the count entry must wait and then read the changed stock.
     */
    private volatile Fx currentFx;

    private void countVersusMutation(boolean countFirst, Runnable mutation, double expectedAtCount, double stockAfterBoth) throws Exception {
        Fx f = shopWithShift("10");
        currentFx = f;
        snapshot(f.store());
        long id = line(f);
        // the waiter's signal is its first PRODUCT lock statement: both operations take the product lock first
        arm("STOCK_SELECT", "PRODUCT_LOCK");
        Runnable counting = () -> count(id, f.store(), "8");
        Future<?> first = pool.submit(() -> {
            pausedThread = Thread.currentThread();
            asCashier();
            (countFirst ? counting : mutation).run();
        });
        assertTrue(pausedReached.await(20, TimeUnit.SECONDS), "the first operation holds the product and is about to lock the stock row");
        Future<?> second = pool.submit(() -> {
            waiterThread = Thread.currentThread();
            asCashier();
            (countFirst ? mutation : counting).run();
        });
        assertTrue(waiterAtLock.await(20, TimeUnit.SECONDS), "the second operation is at the product lock");
        release.countDown();
        first.get(30, TimeUnit.SECONDS);
        second.get(30, TimeUnit.SECONDS);

        Map<String, Object> r = row(id);
        assertEquals(expectedAtCount, num(r.get("expected_at_count")), 0.001);
        assertEquals(8 - expectedAtCount, num(r.get("variance_quantity")), 0.001, "variance is counted - expected of the same event");
        assertEquals(stockAfterBoth, stock(f), 0.001);
        // posting adds the frozen variance to whatever the stock is now
        post(f.store());
        assertEquals(stockAfterBoth + (8 - expectedAtCount), stock(f), 0.001);
        assertPostedLine(id, stockAfterBoth, stockAfterBoth + (8 - expectedAtCount), expectedAtCount, 8);
    }

    @Test
    void countEntryVersusStockIn_countFirst() throws Exception {
        // stock-in waits for the count: expected 10 (without the 5), stock 15 after both
        countVersusMutation(true, () -> stockIn(currentFx, 5), 10, 15);
    }

    @Test
    void countEntryVersusStockIn_stockInFirst() throws Exception {
        // count waits for the stock-in and reads 15
        countVersusMutation(false, () -> stockIn(currentFx, 5), 15, 15);
    }

    @Test
    void countEntryVersusAdjustment_countFirst() throws Exception {
        countVersusMutation(true, () -> adjust(currentFx, -2), 10, 8);
    }

    @Test
    void countEntryVersusAdjustment_adjustmentFirst() throws Exception {
        countVersusMutation(false, () -> adjust(currentFx, -2), 8, 8);
    }
}
