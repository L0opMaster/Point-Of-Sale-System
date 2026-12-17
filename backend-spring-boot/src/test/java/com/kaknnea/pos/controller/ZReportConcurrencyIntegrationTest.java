package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.dto.ShiftDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.service.ShiftService;
import com.kaknnea.pos.service.ZReportService;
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
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.TestPropertySource;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;

/**
 * Phase 2F-2b: the Z Report is created exactly once, atomically with the close, and numbered without gaps or
 * duplicates under concurrency. Real concurrency against the real database: these tests COMMIT and clean up.
 */
@SpringBootTest
@TestPropertySource(locations = "classpath:application-test.properties")
class ZReportConcurrencyIntegrationTest {

    @Autowired private ShiftService shiftService;
    @Autowired private ZReportService zReportService;
    @Autowired private RegisterRepository registerRepository;
    @Autowired private ShiftRepository shiftRepository;
    @Autowired private StoreRepository storeRepository;
    @Autowired private PlatformTransactionManager txManager;
    @Autowired private JdbcTemplate jdbc;

    private final List<Long> registerIds = new ArrayList<>();
    private final ExecutorService pool = Executors.newFixedThreadPool(8);

    @AfterEach
    void cleanUp() {
        SeededUsersStoreAccess.revokeCommitted(jdbc);
        pool.shutdownNow();
        SecurityContextHolder.clearContext();
        for (Long id : registerIds) {
            for (Long shiftId : jdbc.queryForList("select id from shifts where register_id = ?", Long.class, id)) {
                jdbc.update("delete from audit_logs where entity = 'Shift' and entity_id = ?", String.valueOf(shiftId));
                for (Long eventId : jdbc.queryForList("select id from cash_events where shift_id = ?", Long.class, shiftId)) {
                    jdbc.update("delete from audit_logs where entity = 'CashEvent' and entity_id = ?", String.valueOf(eventId));
                }
            }
            jdbc.update("delete from shift_z_reports where shift_id in (select id from shifts where register_id = ?)", id);
            jdbc.update("delete from cash_events where shift_id in (select id from shifts where register_id = ?)", id);
            jdbc.update("delete from shifts where register_id = ?", id);
            jdbc.update("delete from registers where id = ?", id);
        }
    }

    private static void as(String email, String... authorities) {
        List<SimpleGrantedAuthority> auths = new ArrayList<>();
        for (String a : authorities) {
            auths.add(new SimpleGrantedAuthority(a));
        }
        SecurityContextHolder.getContext().setAuthentication(new UsernamePasswordAuthenticationToken(email, "x", auths));
    }

    private static final String[] CASHIER = {"ROLE_CASHIER", "PERM_POS_SALE"};
    private static final String[] OWNER = {"ROLE_OWNER", "PERM_SHIFT_MANAGE", "PERM_POS_SALE"};

    private Register newRegister() {
        Register r = new Register();
        r.setStore(storeRepository.findAll().get(0));
        r.setCode("ZC-" + UUID.randomUUID().toString().substring(0, 8));
        r.setName("Z concurrency");
        r = registerRepository.saveAndFlush(r);
        registerIds.add(r.getId());
        SeededUsersStoreAccess.grantCommitted(jdbc, r.getStore().getId());
        return r;
    }

    /** A fresh shift (opening 100) for the cashier on its own register. */
    private long openShift() {
        Register r = newRegister();
        as("cashier@kaknnea.local", CASHIER);
        try {
            ShiftDtos.OpenShiftRequest open = new ShiftDtos.OpenShiftRequest();
            open.setOpeningCash(new BigDecimal("100"));
            open.setRegisterId(r.getId());
            return shiftService.open(open).getId();
        } finally {
            SecurityContextHolder.clearContext();
        }
    }

    private static ShiftDtos.CloseShiftRequest close(String count) {
        ShiftDtos.CloseShiftRequest r = new ShiftDtos.CloseShiftRequest();
        r.setClosingCash(new BigDecimal(count));
        return r;
    }

    private static ShiftDtos.CloseShiftRequest ownerForceClose(String count) {
        ShiftDtos.CloseShiftRequest r = close(count);
        r.setForceClose(true);
        r.setManagerEmail("manager@kaknnea.local");
        r.setManagerPassword("Password123!");
        r.setOverrideReason("race");
        return r;
    }

    private int zRows(long shiftId) {
        return jdbc.queryForObject("select count(*) from shift_z_reports where shift_id = ?", Integer.class, shiftId);
    }

    private int closeEvents(long shiftId) {
        return jdbc.queryForObject("select count(*) from cash_events where shift_id = ? and type = 'CLOSE_SHIFT'", Integer.class, shiftId);
    }

    private String status(long shiftId) {
        return jdbc.queryForObject("select status from shifts where id = ?", String.class, shiftId);
    }

    private Callable<Object> race(CyclicBarrier gate, String email, String[] authorities, Callable<Object> call) {
        return () -> {
            as(email, authorities);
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

    private static boolean failed(Object r) {
        return r instanceof Throwable;
    }

    @Test
    void twoSimultaneousClosesOfOneShiftProduceExactlyOneZReport() throws Exception {
        for (int round = 0; round < 5; round++) {
            long shiftId = openShift();
            CyclicBarrier gate = new CyclicBarrier(2);
            Future<Object> a = pool.submit(race(gate, "cashier@kaknnea.local", CASHIER, () -> shiftService.close(shiftId, close("100"))));
            Future<Object> b = pool.submit(race(gate, "owner@kaknnea.local", OWNER, () -> shiftService.close(shiftId, ownerForceClose("100"))));
            Object ra = a.get(30, TimeUnit.SECONDS);
            Object rb = b.get(30, TimeUnit.SECONDS);
            assertEquals(1, (failed(ra) ? 0 : 1) + (failed(rb) ? 0 : 1), "one close only: " + ra + " / " + rb);
            assertEquals("CLOSED", status(shiftId));
            assertEquals(1, zRows(shiftId), "exactly one Z Report");
            assertEquals(1, closeEvents(shiftId));
        }
    }

    @Test
    void twoApprovalsRacingOnOnePendingShiftProduceExactlyOneZReport() throws Exception {
        for (int round = 0; round < 5; round++) {
            long shiftId = openShift();
            as("cashier@kaknnea.local", CASHIER);
            assertEquals("PENDING_APPROVAL", shiftService.close(shiftId, close("900")).getStatus());
            SecurityContextHolder.clearContext();
            assertEquals(0, zRows(shiftId)); // pending: nothing yet

            ShiftDtos.ApproveVarianceRequest approve = new ShiftDtos.ApproveVarianceRequest();
            approve.setManagerEmail("manager@kaknnea.local");
            approve.setPassword("Password123!");
            CyclicBarrier gate = new CyclicBarrier(2);
            Future<Object> a = pool.submit(race(gate, "owner@kaknnea.local", OWNER, () -> shiftService.approveVariance(shiftId, approve)));
            Future<Object> b = pool.submit(race(gate, "owner@kaknnea.local", OWNER, () -> shiftService.approveVariance(shiftId, approve)));
            Object ra = a.get(30, TimeUnit.SECONDS);
            Object rb = b.get(30, TimeUnit.SECONDS);
            assertEquals(1, (failed(ra) ? 0 : 1) + (failed(rb) ? 0 : 1), "one approval only: " + ra + " / " + rb);
            assertEquals("CLOSED", status(shiftId));
            assertEquals(1, zRows(shiftId));
        }
    }

    @Test
    void anApprovalRacingARejectionGivesEitherAReportAndClosedOrNeitherAndOpen() throws Exception {
        int approved = 0;
        int rejected = 0;
        for (int round = 0; round < 8; round++) {
            long shiftId = openShift();
            as("cashier@kaknnea.local", CASHIER);
            shiftService.close(shiftId, close("900"));
            SecurityContextHolder.clearContext();
            ShiftDtos.ApproveVarianceRequest approve = new ShiftDtos.ApproveVarianceRequest();
            approve.setManagerEmail("manager@kaknnea.local");
            approve.setPassword("Password123!");
            ShiftDtos.RejectVarianceRequest reject = new ShiftDtos.RejectVarianceRequest();
            reject.setManagerEmail("manager@kaknnea.local");
            reject.setPassword("Password123!");
            reject.setReason("recount");
            CyclicBarrier gate = new CyclicBarrier(2);
            Future<Object> a = pool.submit(race(gate, "owner@kaknnea.local", OWNER, () -> shiftService.approveVariance(shiftId, approve)));
            Future<Object> r = pool.submit(race(gate, "owner@kaknnea.local", OWNER, () -> shiftService.rejectVariance(shiftId, reject)));
            Object ra = a.get(30, TimeUnit.SECONDS);
            Object rr = r.get(30, TimeUnit.SECONDS);
            assertEquals(1, (failed(ra) ? 0 : 1) + (failed(rr) ? 0 : 1), "one decision only: " + ra + " / " + rr);
            if (failed(ra)) {
                rejected++;
                assertEquals("OPEN", status(shiftId));
                assertEquals(0, zRows(shiftId), "a rejected count creates no Z Report");
            } else {
                approved++;
                assertEquals("CLOSED", status(shiftId));
                assertEquals(1, zRows(shiftId));
            }
        }
        assertEquals(8, approved + rejected);
    }

    @Test
    void ifTheZReportCannotBeWrittenTheShiftDoesNotCloseEither() throws Exception {
        long shiftId = openShift();
        // a stray Z row for this still-open shift makes finalization fail inside the closing transaction
        jdbc.update("insert into shift_z_reports (shift_id, report_number, schema_version, finalized_at, snapshot_json)"
                + " values (?, ?, 1, now(3), '{}')", shiftId, "Z-TEST-" + UUID.randomUUID().toString().substring(0, 8));
        as("cashier@kaknnea.local", CASHIER);
        try {
            assertThrows(IllegalStateException.class, () -> shiftService.close(shiftId, close("100")));
        } finally {
            SecurityContextHolder.clearContext();
        }
        // all or nothing: no CLOSED shift without its report - the close itself was rolled back
        assertEquals("OPEN", status(shiftId));
        assertEquals(0, closeEvents(shiftId));
        assertEquals(null, jdbc.queryForObject("select closing_cash from shifts where id = ?", BigDecimal.class, shiftId));
        assertEquals(null, jdbc.queryForObject("select closed_at from shifts where id = ?", java.sql.Timestamp.class, shiftId));
    }

    @Test
    void aSecondFinalizationOfTheSameShiftIsRefusedByCodeAndByTheDatabase() throws Exception {
        long shiftId = openShift();
        as("cashier@kaknnea.local", CASHIER);
        try {
            shiftService.close(shiftId, close("100"));
        } finally {
            SecurityContextHolder.clearContext();
        }
        assertEquals(1, zRows(shiftId));

        // by code: the service refuses
        TransactionTemplate tt = new TransactionTemplate(txManager);
        assertThrows(IllegalStateException.class, () -> tt.executeWithoutResult(s -> zReportService.finalizeShift(
                shiftRepository.findById(shiftId).orElseThrow(),
                new ZReportService.Finalization("CASHIER_CLOSE", null, null, null, new BigDecimal("10.00"), 0, 0, BigDecimal.ZERO))));
        // by the database: UNIQUE(shift_id) refuses a second row no matter what the code does
        assertThrows(DataIntegrityViolationException.class, () -> jdbc.update(
                "insert into shift_z_reports (shift_id, report_number, schema_version, finalized_at, snapshot_json)"
                        + " values (?, ?, 1, now(3), '{}')", shiftId, "Z-TEST-" + UUID.randomUUID().toString().substring(0, 8)));
        assertEquals(1, zRows(shiftId));
    }

    @Test
    void reportNumbersAreUniqueAndGaplessWhenManyShiftsAreFinalizedAtOnce() throws Exception {
        int n = 6;
        List<Long> shifts = new ArrayList<>();
        for (int i = 0; i < n; i++) {
            shifts.add(openShift());
        }
        CyclicBarrier gate = new CyclicBarrier(n);
        List<Future<Object>> closes = new ArrayList<>();
        for (Long shiftId : shifts) {
            closes.add(pool.submit(race(gate, "cashier@kaknnea.local", CASHIER, () -> shiftService.close(shiftId, close("100")))));
        }
        for (Future<Object> f : closes) {
            assertTrue(!failed(f.get(60, TimeUnit.SECONDS)));
        }
        List<Long> numbers = new ArrayList<>();
        for (Long shiftId : shifts) {
            assertEquals(1, zRows(shiftId));
            String number = jdbc.queryForObject("select report_number from shift_z_reports where shift_id = ?", String.class, shiftId);
            assertTrue(number.matches("Z-\\d{4}-\\d{6}"), number);
            numbers.add(Long.parseLong(number.substring(number.lastIndexOf('-') + 1)));
        }
        assertEquals(n, numbers.stream().distinct().count(), "no duplicate numbers: " + numbers);
        long min = numbers.stream().mapToLong(Long::longValue).min().orElseThrow();
        long max = numbers.stream().mapToLong(Long::longValue).max().orElseThrow();
        assertEquals(n - 1, max - min, "consecutive numbers, no gaps: " + numbers);
    }

    /** K: a failed finalization must not lose the cashier's submitted state: the approval rolls back as a whole. */
    @Test
    void ifTheFinalZReportCannotBeWrittenTheApprovalRollsBackAndThePendingStateIsKept() throws Exception {
        long shiftId = openShift();
        as("cashier@kaknnea.local", CASHIER);
        try {
            assertEquals("PENDING_APPROVAL", shiftService.close(shiftId, close("900")).getStatus());
        } finally {
            SecurityContextHolder.clearContext();
        }
        String pending = jdbc.queryForObject("select pending_z_figures from shifts where id = ?", String.class, shiftId);
        assertTrue(pending != null && pending.contains("CASHIER_COUNT"), "pending without its snapshot must be impossible");

        // a stray Z row makes the final write fail inside the approval transaction
        jdbc.update("insert into shift_z_reports (shift_id, report_number, schema_version, finalized_at, snapshot_json)"
                + " values (?, ?, 1, now(3), '{}')", shiftId, "Z-TEST-" + UUID.randomUUID().toString().substring(0, 8));
        ShiftDtos.ApproveVarianceRequest approve = new ShiftDtos.ApproveVarianceRequest();
        approve.setManagerEmail("manager@kaknnea.local");
        approve.setPassword("Password123!");
        as("owner@kaknnea.local", OWNER);
        try {
            assertThrows(IllegalStateException.class, () -> shiftService.approveVariance(shiftId, approve));
        } finally {
            SecurityContextHolder.clearContext();
        }
        // all or nothing: still PENDING, the cashier's frozen figures intact, nothing half-approved, no CLOSED-without-Z
        assertEquals("PENDING_APPROVAL", status(shiftId));
        assertEquals(pending, jdbc.queryForObject("select pending_z_figures from shifts where id = ?", String.class, shiftId));
        assertEquals(null, jdbc.queryForObject("select closed_at from shifts where id = ?", java.sql.Timestamp.class, shiftId));
        assertEquals(null, jdbc.queryForObject("select approved_by_id from shifts where id = ?", Long.class, shiftId));
        assertEquals(0, closeEvents(shiftId));
        assertEquals(1, zRows(shiftId)); // only the stray row

        // once the obstacle is gone the same stored count is approved - nothing was lost
        jdbc.update("delete from shift_z_reports where shift_id = ?", shiftId);
        as("owner@kaknnea.local", OWNER);
        try {
            shiftService.approveVariance(shiftId, approve);
        } finally {
            SecurityContextHolder.clearContext();
        }
        assertEquals("CLOSED", status(shiftId));
        assertEquals(1, zRows(shiftId));
        assertEquals(null, jdbc.queryForObject("select pending_z_figures from shifts where id = ?", String.class, shiftId));
        String zjson = jdbc.queryForObject("select snapshot_json from shift_z_reports where shift_id = ?", String.class, shiftId);
        assertTrue(zjson.contains("\"figuresBasis\":\"CASHIER_COUNT\""), zjson);
    }

    /** Whatever the interleaving of several counts, a PENDING shift always has its frozen figures. */
    @Test
    void severalCountsAtOnceNeverLeaveAPendingShiftWithoutItsSnapshot() throws Exception {
        int n = 6;
        List<Long> shifts = new ArrayList<>();
        for (int i = 0; i < n; i++) {
            shifts.add(openShift());
        }
        CyclicBarrier gate = new CyclicBarrier(n);
        List<Future<Object>> closes = new ArrayList<>();
        for (Long shiftId : shifts) {
            closes.add(pool.submit(race(gate, "cashier@kaknnea.local", CASHIER, () -> shiftService.close(shiftId, close("900")))));
        }
        for (Future<Object> f : closes) {
            assertTrue(!failed(f.get(60, TimeUnit.SECONDS)));
        }
        for (Long shiftId : shifts) {
            assertEquals("PENDING_APPROVAL", status(shiftId));
            assertTrue(jdbc.queryForObject("select pending_z_figures from shifts where id = ?", String.class, shiftId) != null);
            assertEquals(0, zRows(shiftId));
        }
    }
}
