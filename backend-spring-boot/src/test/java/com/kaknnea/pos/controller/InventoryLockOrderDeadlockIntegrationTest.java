package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.dto.InventoryDtos;
import com.kaknnea.pos.dto.SaleDtos;
import com.kaknnea.pos.dto.ShiftDtos;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.service.InventoryService;
import com.kaknnea.pos.service.SaleService;
import com.kaknnea.pos.service.ShiftService;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.hibernate.resource.jdbc.spi.StatementInspector;
import org.springframework.boot.autoconfigure.orm.jpa.HibernatePropertiesCustomizer;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.TestPropertySource;

/**
 * Inventory P1 lock order: every path that moves stock locks the Product row first, then the StockItem row (and then
 * inserts the movement). Stock-in / adjustment always did Product -> StockItem; the sale / refund paths used to lock
 * the StockItem first - and that statement also locks the joined product row (SELECT ... FOR UPDATE covers every joined
 * table) - so a stock-in holding the product while a sale held the stock row was a lock cycle (InnoDB deadlock).
 *
 * <p>Deterministic, no sleeps for ordering: the stock-in / adjustment thread is PAUSED after it has locked the product
 * and right before it selects the stock row, then the sale / refund is started and given time to run into it, and only
 * then is the first thread released. With the old sale-side order the sale holds the stock row while waiting for the
 * product, the stock-in then waits for the stock row, and InnoDB kills one transaction; with the consistent order the
 * sale waits for the product lock without holding anything and both complete. These tests COMMIT and clean up.
 */
@SpringBootTest
@TestPropertySource(locations = "classpath:application-test.properties")
class InventoryLockOrderDeadlockIntegrationTest {

    @Autowired private ShiftService shiftService;
    @Autowired private SaleService saleService;
    @Autowired private InventoryService inventoryService;
    @Autowired private RegisterRepository registerRepository;
    @Autowired private StoreRepository storeRepository;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private StockItemRepository stockItemRepository;
    @Autowired private JdbcTemplate jdbc;

    private static volatile Thread pausedThread;
    private static volatile CountDownLatch reached = new CountDownLatch(0);
    private static volatile CountDownLatch release = new CountDownLatch(0);

    /**
     * Pauses {@link #pausedThread} right before it executes its locking SELECT of the stock row - i.e. while it holds
     * whatever it has locked so far (the product) - until {@link #release} is counted down.
     */
    @TestConfiguration
    static class PauseBeforeMovementInsert {
        @Bean
        HibernatePropertiesCustomizer pauseBeforeMovementInsertCustomizer() {
            StatementInspector inspector = sql -> {
                String lower = sql.toLowerCase();
                if (Thread.currentThread() == pausedThread && reached.getCount() > 0
                        && lower.contains("from stock_items") && lower.contains("for update")) {
                    reached.countDown();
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

    private final List<Long> registerIds = new ArrayList<>();
    private final List<Long> saleIds = new ArrayList<>();
    private final List<Long> productIds = new ArrayList<>();
    private final List<Long> categoryIds = new ArrayList<>();
    private final ExecutorService pool = Executors.newFixedThreadPool(3);

    @AfterEach
    void cleanUp() {
        SeededUsersStoreAccess.revokeCommitted(jdbc);
        pausedThread = null;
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
            quietly("delete from stock_movements where product_id = ?", id);
            quietly("delete from stock_items where product_id = ?", id);
            quietly("delete from products where id = ?", id);
        }
        for (Long id : categoryIds) {
            quietly("delete from categories where id = ?", id);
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

    private record Fixture(long productId, long storeId, long saleId) {}

    /** A tracked product with 10 units in the register's store, an open shift, and an UNPAID sale of 3 units (price 50). */
    private Fixture unpaidSale() {
        Register r = new Register();
        r.setStore(storeRepository.findAll().get(0));
        r.setCode("LO-" + UUID.randomUUID().toString().substring(0, 8));
        r.setName("Lock order");
        r = registerRepository.saveAndFlush(r);
        registerIds.add(r.getId());
        SeededUsersStoreAccess.grantCommitted(jdbc, r.getStore().getId());
        Category c = new Category();
        c.setNameEn("LO");
        c.setNameKm("LO");
        c.setActive(true);
        c = categoryRepository.save(c);
        categoryIds.add(c.getId());
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("LO-" + sfx);
        p.setBarcode("LOBC-" + sfx);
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
        StockItem item = new StockItem();
        item.setProduct(p);
        item.setStore(r.getStore());
        item.setQuantity(new BigDecimal("10"));
        item.setLowStockThreshold(BigDecimal.ONE);
        stockItemRepository.saveAndFlush(item);
        asCashier();
        try {
            ShiftDtos.OpenShiftRequest open = new ShiftDtos.OpenShiftRequest();
            open.setOpeningCash(new BigDecimal("100"));
            open.setRegisterId(r.getId());
            shiftService.open(open);
            SaleDtos.SaleLineRequest line = new SaleDtos.SaleLineRequest();
            line.setProductId(p.getId());
            line.setQuantity(new BigDecimal("3"));
            SaleDtos.SaleCreateRequest create = new SaleDtos.SaleCreateRequest();
            create.setLines(List.of(line));
            Long saleId = saleService.create(create).getId();
            saleIds.add(saleId);
            return new Fixture(p.getId(), r.getStore().getId(), saleId);
        } finally {
            SecurityContextHolder.clearContext();
        }
    }

    private void pay(long saleId) {
        SaleDtos.PaymentRequest payment = new SaleDtos.PaymentRequest();
        payment.setMethod("CASH");
        payment.setAmount(new BigDecimal("150"));
        SaleDtos.PayRequest request = new SaleDtos.PayRequest();
        request.setPayments(List.of(payment));
        saleService.pay(saleId, request);
    }

    private void fullRefund(long saleId) {
        SaleDtos.RefundRequest r = new SaleDtos.RefundRequest();
        r.setAmount(new BigDecimal("150"));
        r.setMethod("CASH");
        r.setReason("lock order test");
        r.setManagerEmail("manager@kaknnea.local");
        r.setManagerPassword("Password123!");
        saleService.refund(saleId, r);
    }

    private void stockIn(Fixture f, int qty) {
        InventoryDtos.StockInRequest r = new InventoryDtos.StockInRequest();
        r.setProductId(f.productId());
        r.setStoreId(f.storeId());
        r.setQuantity(new BigDecimal(qty));
        inventoryService.stockIn(r);
    }

    private void adjust(Fixture f, int delta) {
        InventoryDtos.StockAdjustRequest r = new InventoryDtos.StockAdjustRequest();
        r.setProductId(f.productId());
        r.setStoreId(f.storeId());
        r.setQuantity(new BigDecimal(delta));
        inventoryService.adjust(r);
    }

    /** Waits until the second transaction is blocked on a lock (when the DB user may see it), else a short grace period. */
    private void letSecondRunIntoTheFirst() throws InterruptedException {
        long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5);
        while (System.nanoTime() < deadline) {
            Integer waiting;
            try {
                waiting = jdbc.queryForObject(
                        "select count(*) from information_schema.innodb_trx where trx_state = 'LOCK WAIT'", Integer.class);
            } catch (Exception e) {
                waiting = 0;
            }
            if (waiting != null && waiting > 0) {
                return;
            }
            Thread.sleep(50);
        }
        // innodb_trx not visible to this user (needs PROCESS) or the second transaction did not block: give it time to run
        Thread.sleep(1500);
    }

    private void runConflict(Runnable first, Runnable second) throws Exception {
        CountDownLatch reachedLatch = new CountDownLatch(1);
        CountDownLatch releaseLatch = new CountDownLatch(1);
        reached = reachedLatch;
        release = releaseLatch;
        Future<?> a = pool.submit(() -> {
            pausedThread = Thread.currentThread();
            asCashier();
            first.run();
        });
        assertTrue(reachedLatch.await(20, TimeUnit.SECONDS), "the first transaction holds the product and is about to lock the stock row");
        Future<?> b = pool.submit(() -> {
            asCashier();
            second.run();
        });
        letSecondRunIntoTheFirst();
        releaseLatch.countDown();
        a.get(30, TimeUnit.SECONDS); // a deadlock victim would surface here or below
        b.get(30, TimeUnit.SECONDS);
    }

    private double stock(Fixture f) {
        return jdbc.queryForObject("select quantity from stock_items where product_id = ? and store_id = ?",
                Double.class, f.productId(), f.storeId());
    }

    private int movements(Fixture f, String type) {
        return jdbc.queryForObject("select count(*) from stock_movements where product_id = ? and movement_type = ?",
                Integer.class, f.productId(), type);
    }

    @Test
    void aSaleAndAStockInOfTheSameProductDoNotDeadlock() throws Exception {
        Fixture f = unpaidSale();
        runConflict(() -> stockIn(f, 5), () -> pay(f.saleId()));
        assertEquals(12, stock(f), 0.001, "10 - 3 sold + 5 received");
        assertEquals(1, movements(f, "SALE"));
        assertEquals(1, movements(f, "STOCK_IN"));
    }

    @Test
    void aSaleAndAnAdjustmentOfTheSameProductDoNotDeadlock() throws Exception {
        Fixture f = unpaidSale();
        runConflict(() -> adjust(f, 4), () -> pay(f.saleId()));
        assertEquals(11, stock(f), 0.001, "10 - 3 sold + 4 adjusted");
        assertEquals(1, movements(f, "SALE"));
        assertEquals(1, movements(f, "ADJUSTMENT"));
    }

    @Test
    void aRefundAndAStockInOfTheSameProductDoNotDeadlock() throws Exception {
        Fixture f = unpaidSale();
        asCashier();
        pay(f.saleId()); // arranged before the conflict starts: stock is now 7
        SecurityContextHolder.clearContext();
        assertEquals(7, stock(f), 0.001);

        runConflict(() -> stockIn(f, 5), () -> fullRefund(f.saleId()));

        assertEquals(15, stock(f), 0.001, "7 + 3 returned + 5 received");
        assertEquals(1, movements(f, "RETURN"));
        assertEquals(1, movements(f, "STOCK_IN"));
        assertEquals(1, movements(f, "SALE"));
    }
}
