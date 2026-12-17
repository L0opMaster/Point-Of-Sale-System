package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.dto.SaleDtos;
import com.kaknnea.pos.dto.ShiftDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.service.SaleService;
import com.kaknnea.pos.service.ShiftService;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Callable;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.CyclicBarrier;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.TestPropertySource;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;

/**
 * Phase 2F-2a: a payment is attributed to a shift only while that shift is OPEN, and it takes the shift's lock to
 * do so (resolve -> lock -> revalidate) - cash and non-cash alike. Real concurrency against the real database:
 * these tests COMMIT and clean up what they created.
 *
 * The two deterministic tests per method hold one transaction open while the other runs, so each of the two
 * possible orders is exercised on purpose rather than hoped for:
 *   A. the payment gets the lock first  -> the close waits, then counts it;
 *   B. the close gets the lock first    -> the payment is refused (never attached to the finalized shift).
 */
@SpringBootTest
@TestPropertySource(locations = "classpath:application-test.properties")
class ShiftPaymentAttributionConcurrencyIntegrationTest {

    private static final String[] CASHIER = {"ROLE_CASHIER", "PERM_POS_SALE"};

    @Autowired private ShiftService shiftService;
    @Autowired private SaleService saleService;
    @Autowired private RegisterRepository registerRepository;
    @Autowired private ShiftRepository shiftRepository;
    @Autowired private StoreRepository storeRepository;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private PlatformTransactionManager txManager;
    @Autowired private JdbcTemplate jdbc;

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
            cleanupStatement("delete from sale_items where sale_id = ?", saleId);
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
            cleanupStatement("delete from products where id = ?", id);
        }
        for (Long id : categoryIds) {
            cleanupStatement("delete from categories where id = ?", id);
        }
        failIfCleanupFailed();
    }

    private static void as(String email) {
        List<SimpleGrantedAuthority> auths = new ArrayList<>();
        for (String a : CASHIER) {
            auths.add(new SimpleGrantedAuthority(a));
        }
        SecurityContextHolder.getContext().setAuthentication(new UsernamePasswordAuthenticationToken(email, "x", auths));
    }

    private static void asManager() {
        List<SimpleGrantedAuthority> auths = new ArrayList<>();
        for (String a : new String[] {"ROLE_MANAGER", "PERM_POS_SALE", "PERM_SHIFT_MANAGE", "PERM_SHIFTS_CURRENT_FORCE_CLOSE"}) {
            auths.add(new SimpleGrantedAuthority(a));
        }
        SecurityContextHolder.getContext()
                .setAuthentication(new UsernamePasswordAuthenticationToken("manager@kaknnea.local", "x", auths));
    }

    /** A manager closing the cashier's shift: the in-progress (unpaid) sale does not block a manager, who must
     *  present their credentials and a reason for another cashier's shift (Phase 2D.1). */
    private static ShiftDtos.CloseShiftRequest managerClose(String count) {
        ShiftDtos.CloseShiftRequest r = close(count);
        r.setForceClose(true);
        r.setManagerEmail("manager@kaknnea.local");
        r.setManagerPassword("Password123!");
        r.setOverrideReason("attribution test");
        return r;
    }

    private Register newRegister() {
        Register r = new Register();
        r.setStore(storeRepository.findAll().get(0));
        r.setCode("PA-" + UUID.randomUUID().toString().substring(0, 8));
        r.setName("Attribution");
        r = registerRepository.saveAndFlush(r);
        registerIds.add(r.getId());
        SeededUsersStoreAccess.grantCommitted(jdbc, r.getStore().getId());
        return r;
    }

    private Product newProduct() {
        Category c = new Category();
        c.setNameEn("PA");
        c.setNameKm("PA");
        c.setActive(true);
        c = categoryRepository.save(c);
        categoryIds.add(c.getId());
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("PA-" + sfx);
        p.setBarcode("PABC-" + sfx);
        p.setNameEn("Item " + sfx);
        p.setNameKm("Item");
        p.setPrice(new BigDecimal("50"));
        p.setCost(new BigDecimal("1"));
        p.setTaxEnabled(false);
        p.setTaxRate(0);
        p.setActive(true);
        p.setSellable(true);
        p.setTrackInventory(false);
        p.setCategory(c);
        p = productRepository.saveAndFlush(p);
        productIds.add(p.getId());
        return p;
    }

    /** Opens a shift (opening 100) for the cashier and creates one 50.00 sale in it. Returns {shiftId, saleId}. */
    private long[] shiftWithSale() {
        Register r = newRegister();
        as("cashier@kaknnea.local");
        try {
            ShiftDtos.OpenShiftRequest open = new ShiftDtos.OpenShiftRequest();
            open.setOpeningCash(new BigDecimal("100"));
            open.setRegisterId(r.getId());
            Long shiftId = shiftService.open(open).getId();
            SaleDtos.SaleLineRequest line = new SaleDtos.SaleLineRequest();
            line.setProductId(newProduct().getId());
            line.setQuantity(BigDecimal.ONE);
            SaleDtos.SaleCreateRequest create = new SaleDtos.SaleCreateRequest();
            create.setLines(List.of(line));
            Long saleId = saleService.create(create).getId();
            saleIds.add(saleId);
            return new long[] {shiftId, saleId};
        } finally {
            SecurityContextHolder.clearContext();
        }
    }

    private static SaleDtos.PayRequest pay(String method) {
        SaleDtos.PaymentRequest p = new SaleDtos.PaymentRequest();
        p.setMethod(method);
        p.setAmount(new BigDecimal("50"));
        SaleDtos.PayRequest r = new SaleDtos.PayRequest();
        r.setPayments(List.of(p));
        return r;
    }

    private static ShiftDtos.CloseShiftRequest close(String count) {
        ShiftDtos.CloseShiftRequest r = new ShiftDtos.CloseShiftRequest();
        r.setClosingCash(new BigDecimal(count));
        return r;
    }

    private int paymentRows(long saleId) {
        return jdbc.queryForObject("select count(*) from payments where sale_id = ?", Integer.class, saleId);
    }

    private Long paymentShift(long saleId) {
        return jdbc.queryForObject("select shift_id from payments where sale_id = ?", Long.class, saleId);
    }

    /** A: the payment holds the shift lock first; the close must WAIT, then count it. */
    private void paymentFirst(String method, String closingCount, String expectedCash) throws Exception {
        long[] ids = shiftWithSale();
        long shiftId = ids[0];
        long saleId = ids[1];
        CountDownLatch paid = new CountDownLatch(1);
        CountDownLatch commit = new CountDownLatch(1);
        TransactionTemplate tt = new TransactionTemplate(txManager);
        Future<Object> payment = pool.submit(() -> {
            as("cashier@kaknnea.local");
            try {
                return tt.execute(s -> {
                    saleService.pay(saleId, pay(method));
                    paid.countDown(); // paid, lock held, NOT yet committed
                    try {
                        commit.await(20, TimeUnit.SECONDS);
                    } catch (InterruptedException e) {
                        Thread.currentThread().interrupt();
                    }
                    return "paid";
                });
            } finally {
                SecurityContextHolder.clearContext();
            }
        });
        assertTrue(paid.await(20, TimeUnit.SECONDS), "the payment should have been taken");
        Future<Object> closing = pool.submit(() -> {
            as("cashier@kaknnea.local");
            try {
                return shiftService.close(shiftId, close(closingCount));
            } finally {
                SecurityContextHolder.clearContext();
            }
        });
        Thread.sleep(800);
        assertFalse(closing.isDone(), "the close must wait for the payment that holds the shift lock");
        commit.countDown();
        assertEquals("paid", payment.get(20, TimeUnit.SECONDS));
        closing.get(20, TimeUnit.SECONDS);

        var shift = shiftRepository.findById(shiftId).orElseThrow();
        assertEquals("CLOSED", shift.getStatus());
        assertEquals(shiftId, paymentShift(saleId)); // attributed to the shift that received it ...
        // ... and the close counted it: cash is in the expected cash it stored; non-cash leaves the drawer alone
        assertEquals(0, new BigDecimal(expectedCash).compareTo(shift.getExpectedCash()), "expected cash at close");
    }

    /** B: the close holds the shift lock first; the payment must be REFUSED, never attached to a finalized shift. */
    private void closeFirst(String method) throws Exception {
        long[] ids = shiftWithSale();
        long shiftId = ids[0];
        long saleId = ids[1];
        CountDownLatch closed = new CountDownLatch(1);
        CountDownLatch commit = new CountDownLatch(1);
        TransactionTemplate tt = new TransactionTemplate(txManager);
        Future<Object> closing = pool.submit(() -> {
            asManager();
            try {
                return tt.execute(s -> {
                    shiftService.close(shiftId, managerClose("100"));
                    closed.countDown(); // CLOSED in this transaction, lock held, NOT yet committed
                    try {
                        commit.await(20, TimeUnit.SECONDS);
                    } catch (InterruptedException e) {
                        Thread.currentThread().interrupt();
                    }
                    return "closed";
                });
            } finally {
                SecurityContextHolder.clearContext();
            }
        });
        assertTrue(closed.await(20, TimeUnit.SECONDS));
        Future<Object> payment = pool.submit(() -> {
            as("cashier@kaknnea.local");
            try {
                saleService.pay(saleId, pay(method));
                return "paid";
            } catch (ApiException e) {
                return e;
            } finally {
                SecurityContextHolder.clearContext();
            }
        });
        Thread.sleep(800);
        assertFalse(payment.isDone(), "the payment must wait for the close that holds the shift lock");
        commit.countDown();
        assertEquals("closed", closing.get(20, TimeUnit.SECONDS));
        Object result = payment.get(20, TimeUnit.SECONDS);

        assertInstanceOf(ApiException.class, result, "a payment must not be taken onto a shift that just closed");
        assertTrue(((ApiException) result).getMessage().contains("can no longer take payments"), result.toString());
        assertEquals("CLOSED", shiftRepository.findById(shiftId).orElseThrow().getStatus());
        assertEquals(0, paymentRows(saleId), "nothing was attributed to the finalized shift");
        assertNull(jdbc.queryForObject("select max(shift_id) from payments where sale_id = ?", Long.class, saleId));
    }

    @Test
    void aCashPaymentThatWinsTheLockIsCountedByTheClose() throws Exception {
        paymentFirst("CASH", "150", "150");
    }

    @Test
    void aNonCashPaymentThatWinsTheLockIsAttributedAndTheCloseWaitsForIt() throws Exception {
        paymentFirst("KHQR", "100", "100");
    }

    @Test
    void aCashPaymentAfterTheCloseWonTheLockIsRefused() throws Exception {
        closeFirst("CASH");
    }

    @Test
    void aNonCashPaymentAfterTheCloseWonTheLockIsRefused() throws Exception {
        closeFirst("KHQR");
    }

    /** Unscripted: whatever the order, the final state is one of the two valid ones. */
    @Test
    void aPaymentRacingAClosePlaysOutConsistentlyEitherWay() throws Exception {
        int paidFirst = 0;
        int refused = 0;
        for (int round = 0; round < 10; round++) {
            String method = round % 2 == 0 ? "KHQR" : "CASH";
            long[] ids = shiftWithSale();
            long shiftId = ids[0];
            long saleId = ids[1];
            CyclicBarrier gate = new CyclicBarrier(2);
            Future<Object> pay = pool.submit(race(gate, false, () -> {
                saleService.pay(saleId, pay(method));
                return "paid";
            }));
            Future<Object> closeF = pool.submit(race(gate, true,
                    () -> shiftService.close(shiftId, managerClose(method.equals("CASH") ? "150" : "100"))));
            Object payResult = pay.get(30, TimeUnit.SECONDS);
            Object closeResult = closeF.get(30, TimeUnit.SECONDS);

            assertFalse(closeResult instanceof Throwable, "the close itself must succeed: " + closeResult);
            var shift = shiftRepository.findById(shiftId).orElseThrow();
            if (payResult instanceof Throwable) {
                refused++;
                assertEquals(0, paymentRows(saleId), "a refused payment leaves no row");
                assertEquals(0, new BigDecimal("100").compareTo(shift.getExpectedCash()));
            } else {
                paidFirst++;
                assertEquals(shiftId, paymentShift(saleId));
                // the close ran after the payment committed, so a cash payment is in its expected cash
                BigDecimal expected = method.equals("CASH") ? new BigDecimal("150") : new BigDecimal("100");
                assertEquals(0, expected.compareTo(shift.getExpectedCash()), method + " expected cash");
            }
        }
        assertEquals(10, paidFirst + refused);
    }

    private Callable<Object> race(CyclicBarrier gate, boolean manager, Callable<Object> call) {
        return () -> {
            if (manager) {
                asManager();
            } else {
                as("cashier@kaknnea.local");
            }
            try {
                gate.await();
                return call.call();
            } catch (ApiException | org.springframework.security.access.AccessDeniedException e) {
                return e;
            } finally {
                SecurityContextHolder.clearContext();
            }
        };
    }
}
