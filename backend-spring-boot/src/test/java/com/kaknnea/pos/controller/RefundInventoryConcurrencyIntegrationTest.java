package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.reset;

import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.dto.SaleDtos;
import com.kaknnea.pos.dto.ShiftDtos;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.service.AuditService;
import com.kaknnea.pos.service.SaleService;
import com.kaknnea.pos.service.ShiftService;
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
 * Inventory phase 1: the refund and its stock restoration are ONE transaction, and two refunds of the same sale cannot
 * both take the last unit. Real concurrency against the real database: these tests COMMIT and clean up what they made.
 */
@SpringBootTest
@TestPropertySource(locations = "classpath:application-test.properties")
class RefundInventoryConcurrencyIntegrationTest {

    @Autowired private ShiftService shiftService;
    @Autowired private SaleService saleService;
    @Autowired private RegisterRepository registerRepository;
    @Autowired private StoreRepository storeRepository;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private StockItemRepository stockItemRepository;
    @Autowired private JdbcTemplate jdbc;
    @SpyBean private AuditService auditService;

    private final List<Long> registerIds = new ArrayList<>();
    private final List<Long> saleIds = new ArrayList<>();
    private final List<Long> productIds = new ArrayList<>();
    private final List<Long> categoryIds = new ArrayList<>();
    private final ExecutorService pool = Executors.newFixedThreadPool(4);

    private final List<String> cleanupFailures = new ArrayList<>();

    /** Runs one cleanup statement; a failure is recorded (not swallowed) and reported once cleanup has tried everything. */
    private void cleanupStatement(String sql, Object arg) {
        try {
            jdbc.update(sql, arg);
        } catch (Exception e) {
            cleanupFailures.add(sql + " [" + arg + "] -> " + e);
        }
    }

    private List<Long> idsOf(String sql, Object arg) {
        try {
            return jdbc.queryForList(sql, Long.class, arg);
        } catch (Exception e) {
            cleanupFailures.add(sql + " [" + arg + "] -> " + e);
            return List.of();
        }
    }

    /**
     * The audit rows of the cash events THIS test created (those of its sales, and those of the shifts of its registers),
     * captured while the cash events still exist: the cash events are deleted afterwards, so their ids can no longer be found.
     */
    private void deleteCashEventAudits() {
        java.util.Set<Long> cashEventIds = new java.util.LinkedHashSet<>();
        for (Long saleId : saleIds) {
            cashEventIds.addAll(idsOf("select id from cash_events where sale_id = ?", saleId));
        }
        for (Long registerId : registerIds) {
            cashEventIds.addAll(idsOf("select id from cash_events where shift_id in (select id from shifts where register_id = ?)", registerId));
        }
        for (Long eventId : cashEventIds) {
            cleanupStatement("delete from audit_logs where entity = 'CashEvent' and entity_id = ?", String.valueOf(eventId));
        }
    }

    private void failIfCleanupFailed() {
        if (!cleanupFailures.isEmpty()) {
            IllegalStateException e = new IllegalStateException("test cleanup failed (" + cleanupFailures.size() + "): " + cleanupFailures);
            cleanupFailures.clear();
            throw e;
        }
    }

    @AfterEach
    void cleanUp() {
        SeededUsersStoreAccess.revokeCommitted(jdbc);
        reset(auditService);
        pool.shutdownNow();
        try {
            if (!pool.awaitTermination(30, java.util.concurrent.TimeUnit.SECONDS)) {
                cleanupFailures.add("worker threads did not finish within 30s before cleanup");
            }
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            cleanupFailures.add("interrupted while waiting for worker threads");
        }
        SecurityContextHolder.clearContext();
        deleteCashEventAudits();
        for (Long saleId : saleIds) {
            cleanupStatement("delete from cash_events where sale_id = ?", saleId);
            cleanupStatement("delete from payments where sale_id = ?", saleId);
            cleanupStatement("delete from sale_lines where sale_id = ?", saleId);
            cleanupStatement("delete from sale_discounts where sale_id = ?", saleId);
            cleanupStatement("delete from order_audit_log where sale_id = ?", saleId);
            cleanupStatement("delete from audit_logs where entity = 'Sale' and entity_id = ?", String.valueOf(saleId));
        }
        for (Long registerId : registerIds) {
            for (Long shiftId : jdbc.queryForList("select id from shifts where register_id = ?", Long.class, registerId)) {
                cleanupStatement("delete from audit_logs where entity = 'Shift' and entity_id = ?", String.valueOf(shiftId));
                for (Long eventId : jdbc.queryForList("select id from cash_events where shift_id = ?", Long.class, shiftId)) {
                    cleanupStatement("delete from audit_logs where entity = 'CashEvent' and entity_id = ?", String.valueOf(eventId));
                }
                cleanupStatement("delete from payments where shift_id = ?", shiftId);
            }
            cleanupStatement("delete from cash_events where shift_id in (select id from shifts where register_id = ?)", registerId);
        }
        for (Long saleId : saleIds) {
            cleanupStatement("delete from sales where id = ?", saleId);
        }
        for (Long registerId : registerIds) {
            cleanupStatement("delete from shift_z_reports where shift_id in (select id from shifts where register_id = ?)", registerId);
            cleanupStatement("delete from shifts where register_id = ?", registerId);
            cleanupStatement("delete from registers where id = ?", registerId);
        }
        for (Long id : productIds) {
            cleanupStatement("delete from stock_movements where product_id = ?", id);
            cleanupStatement("delete from stock_items where product_id = ?", id);
            cleanupStatement("delete from products where id = ?", id);
        }
        for (Long id : categoryIds) {
            cleanupStatement("delete from categories where id = ?", id);
        }
        failIfCleanupFailed();
    }

    private static void asCashier() {
        List<SimpleGrantedAuthority> auths = new ArrayList<>();
        for (String a : new String[] {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_POS_REFUND"}) {
            auths.add(new SimpleGrantedAuthority(a));
        }
        SecurityContextHolder.getContext()
                .setAuthentication(new UsernamePasswordAuthenticationToken("cashier@kaknnea.local", "x", auths));
    }

    /** A tracked product with {@code stock} units in the register's store, and a paid sale of {@code qty} of it. */
    private long[] paidSale(int stock, int qty) {
        Register r = new Register();
        r.setStore(storeRepository.findAll().get(0));
        r.setCode("RC-" + UUID.randomUUID().toString().substring(0, 8));
        r.setName("Refund concurrency");
        r = registerRepository.saveAndFlush(r);
        registerIds.add(r.getId());
        SeededUsersStoreAccess.grantCommitted(jdbc, r.getStore().getId());
        Category c = new Category();
        c.setNameEn("RC");
        c.setNameKm("RC");
        c.setActive(true);
        c = categoryRepository.save(c);
        categoryIds.add(c.getId());
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("RC-" + sfx);
        p.setBarcode("RCBC-" + sfx);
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
        item.setQuantity(new BigDecimal(stock));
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
            line.setQuantity(new BigDecimal(qty));
            SaleDtos.SaleCreateRequest create = new SaleDtos.SaleCreateRequest();
            create.setLines(List.of(line));
            Long saleId = saleService.create(create).getId();
            saleIds.add(saleId);
            SaleDtos.PaymentRequest pay = new SaleDtos.PaymentRequest();
            pay.setMethod("CASH");
            pay.setAmount(new BigDecimal(50 * qty));
            SaleDtos.PayRequest payRequest = new SaleDtos.PayRequest();
            payRequest.setPayments(List.of(pay));
            saleService.pay(saleId, payRequest);
            return new long[] {saleId, p.getId()};
        } finally {
            SecurityContextHolder.clearContext();
        }
    }

    private static SaleDtos.RefundRequest fullRefund(int amount) {
        SaleDtos.RefundRequest r = new SaleDtos.RefundRequest();
        r.setAmount(new BigDecimal(amount));
        r.setMethod("CASH");
        r.setReason("concurrency test");
        r.setManagerEmail("manager@kaknnea.local");
        r.setManagerPassword("Password123!");
        return r;
    }

    private BigDecimal stockOf(long productId) {
        return jdbc.queryForObject("select quantity from stock_items where product_id = ?", BigDecimal.class, productId);
    }

    private BigDecimal refundedQuantity(long saleId) {
        return jdbc.queryForObject("select sum(refunded_quantity) from sale_lines where sale_id = ?", BigDecimal.class, saleId);
    }

    private int movements(long productId, String type) {
        return jdbc.queryForObject("select count(*) from stock_movements where product_id = ? and movement_type = ?",
                Integer.class, productId, type);
    }

    private int refundPayments(long saleId) {
        return jdbc.queryForObject("select count(*) from payments where sale_id = ? and amount < 0", Integer.class, saleId);
    }

    @Test
    void twoSimultaneousFullRefundsOfTheLastUnit_onlyOneRestoresStock() throws Exception {
        long[] ids = paidSale(5, 1); // 5 in stock, 1 sold -> 4
        assertEquals(0, new BigDecimal("4").compareTo(stockOf(ids[1])));
        CyclicBarrier start = new CyclicBarrier(2);
        List<Callable<Boolean>> tasks = new ArrayList<>();
        for (int i = 0; i < 2; i++) {
            tasks.add(() -> {
                asCashier();
                try {
                    start.await(10, TimeUnit.SECONDS);
                    saleService.refund(ids[0], fullRefund(50));
                    return true;
                } catch (Exception e) {
                    return false;
                } finally {
                    SecurityContextHolder.clearContext();
                }
            });
        }
        int succeeded = 0;
        for (Future<Boolean> f : pool.invokeAll(tasks, 60, TimeUnit.SECONDS)) {
            if (f.get()) succeeded++;
        }

        assertEquals(1, succeeded, "exactly one refund may take the last unit");
        assertEquals(0, new BigDecimal("5").compareTo(stockOf(ids[1])), "4 + 1, never 4 + 2");
        assertEquals(0, BigDecimal.ONE.compareTo(refundedQuantity(ids[0])));
        assertEquals(1, movements(ids[1], "RETURN"));
        assertEquals(1, refundPayments(ids[0]));
    }

    @Test
    void twoSimultaneousItemRefundsOfTheSameLine_theQuantityIsConsumedOnce() throws Exception {
        long[] ids = paidSale(5, 2); // 5 in stock, 2 sold -> 3
        Long lineId = jdbc.queryForObject("select id from sale_lines where sale_id = ?", Long.class, ids[0]);
        CyclicBarrier start = new CyclicBarrier(2);
        List<Callable<Boolean>> tasks = new ArrayList<>();
        for (int i = 0; i < 2; i++) {
            tasks.add(() -> {
                asCashier();
                try {
                    SaleDtos.RefundLineRequest line = new SaleDtos.RefundLineRequest();
                    line.setSaleLineId(lineId);
                    line.setQuantity(new BigDecimal("2"));
                    SaleDtos.RefundRequest r = fullRefund(100);
                    r.setAmount(null);
                    r.setLines(List.of(line));
                    start.await(10, TimeUnit.SECONDS);
                    saleService.refund(ids[0], r);
                    return true;
                } catch (Exception e) {
                    return false;
                } finally {
                    SecurityContextHolder.clearContext();
                }
            });
        }
        int succeeded = 0;
        for (Future<Boolean> f : pool.invokeAll(tasks, 60, TimeUnit.SECONDS)) {
            if (f.get()) succeeded++;
        }

        assertEquals(1, succeeded);
        assertEquals(0, new BigDecimal("5").compareTo(stockOf(ids[1])));
        assertEquals(0, new BigDecimal("2").compareTo(refundedQuantity(ids[0])));
        assertEquals(1, refundPayments(ids[0]));
    }

    @Test
    void aFailureAfterTheStockWasRestoredRollsBackEverything() throws Exception {
        long[] ids = paidSale(5, 2); // -> 3
        // the audit write is the last step of the refund before the cash event: fail it after stock, line and payment changed
        doThrow(new IllegalStateException("forced failure after the stock was restored"))
                .when(auditService).log(any(), eq("SALE_REFUND"), any(), any(), any(), any());
        asCashier();
        try {
            assertThrows(RuntimeException.class, () -> saleService.refund(ids[0], fullRefund(100)));
        } finally {
            SecurityContextHolder.clearContext();
        }

        assertEquals(0, new BigDecimal("3").compareTo(stockOf(ids[1])), "stock NOT restored");
        assertEquals(0, BigDecimal.ZERO.compareTo(refundedQuantity(ids[0])), "no refunded quantity recorded");
        assertEquals(0, movements(ids[1], "RETURN"), "no RETURN movement");
        assertEquals(0, refundPayments(ids[0]), "no refund payment");
        assertEquals("PAID", jdbc.queryForObject("select status from sales where id = ?", String.class, ids[0]));

        // and the refund works once the fault is gone: nothing was left half done
        reset(auditService);
        asCashier();
        try {
            saleService.refund(ids[0], fullRefund(100));
        } finally {
            SecurityContextHolder.clearContext();
        }
        assertEquals(0, new BigDecimal("5").compareTo(stockOf(ids[1])));
        assertTrue(movements(ids[1], "RETURN") == 1);
    }
}
