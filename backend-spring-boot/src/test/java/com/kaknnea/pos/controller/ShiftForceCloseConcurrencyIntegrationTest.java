package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.dto.CashEventDtos;
import com.kaknnea.pos.dto.ShiftDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.service.CashEventService;
import com.kaknnea.pos.service.ShiftResolver;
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
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.TestPropertySource;

/**
 * Phase 2D: manager force-close racing a cash event, a decision, and another force-close. Same approach as
 * ShiftConcurrencyIntegrationTest.
 *
 * Real concurrency against the real database: these tests COMMIT (so they are not @Transactional) and clean up
 * what they created. They show that the register's unique constraint and the shift row lock - not Java checks -
 * are what keep two simultaneous requests from producing an invalid state.
 */
@SpringBootTest
@TestPropertySource(locations = "classpath:application-test.properties")
class ShiftForceCloseConcurrencyIntegrationTest {

    @Autowired private ShiftService shiftService;
    @Autowired private CashEventService cashEventService;
    @Autowired private RegisterRepository registerRepository;
    @Autowired private ShiftRepository shiftRepository;
    @Autowired private StoreRepository storeRepository;
    @Autowired private JdbcTemplate jdbc;

    private final List<Long> registerIds = new ArrayList<>();
    private final ExecutorService pool = Executors.newFixedThreadPool(4);

    @AfterEach
    void cleanUp() {
        SeededUsersStoreAccess.revokeCommitted(jdbc);
        pool.shutdownNow();
        for (Long id : registerIds) {
            for (Long shiftId : jdbc.queryForList("select id from shifts where register_id = ?", Long.class, id)) {
                jdbc.update("delete from audit_logs where entity = 'Shift' and entity_id = ?", String.valueOf(shiftId));
                for (Long eventId : jdbc.queryForList("select id from cash_events where shift_id = ?", Long.class, shiftId)) {
                    jdbc.update("delete from audit_logs where entity = 'CashEvent' and entity_id = ?", String.valueOf(eventId));
                }
            }
            jdbc.update("delete from cash_events where shift_id in (select id from shifts where register_id = ?)", id);
            jdbc.update("delete from shift_z_reports where shift_id in (select id from shifts where register_id = ?)", id);
            jdbc.update("delete from shifts where register_id = ?", id);
            jdbc.update("delete from registers where id = ?", id);
        }
        SecurityContextHolder.clearContext();
    }

    private Register newRegister() {
        Store store = storeRepository.findAll().get(0);
        Register r = new Register();
        r.setStore(store);
        r.setCode("FCC-" + UUID.randomUUID().toString().substring(0, 8));
        r.setName("ForceClose concurrency");
        r = registerRepository.saveAndFlush(r);
        registerIds.add(r.getId());
        SeededUsersStoreAccess.grantCommitted(jdbc, r.getStore().getId());
        return r;
    }

    private static void as(String email, String... authorities) {
        List<SimpleGrantedAuthority> auths = new ArrayList<>();
        for (String a : authorities) {
            auths.add(new SimpleGrantedAuthority(a));
        }
        SecurityContextHolder.getContext().setAuthentication(new UsernamePasswordAuthenticationToken(email, "x", auths));
    }

    private <T> Future<Object> run(CyclicBarrier gate, String email, String[] authorities, Callable<T> call) {
        return pool.submit(() -> {
            as(email, authorities);
            try {
                gate.await();
                return call.call();
            } catch (ApiException | org.springframework.security.access.AccessDeniedException e) {
                return e;
            } finally {
                SecurityContextHolder.clearContext();
            }
        });
    }

    private static boolean failed(Object result) {
        return result instanceof Throwable;
    }

    private ShiftDtos.OpenShiftRequest open(Long registerId) {
        ShiftDtos.OpenShiftRequest r = new ShiftDtos.OpenShiftRequest();
        r.setOpeningCash(new BigDecimal("100"));
        r.setRegisterId(registerId);
        return r;
    }

    private static final String[] CASHIER = {"ROLE_CASHIER", "PERM_POS_SALE"};
    private static final String[] OWNER = {"ROLE_OWNER", "PERM_SHIFT_MANAGE", "PERM_POS_SALE", "PERM_SHIFTS_CURRENT_FORCE_CLOSE", "PERM_SHIFTS_REPORTS_VIEW_ALL", "PERM_SHIFTS_VARIANCE_APPROVE"};

    private ShiftDtos.CloseShiftRequest force(String count) {
        ShiftDtos.CloseShiftRequest r = new ShiftDtos.CloseShiftRequest();
        r.setClosingCash(new BigDecimal(count));
        r.setForceClose(true);
        r.setManagerEmail("manager@kaknnea.local");
        r.setManagerPassword("Password123!");
        r.setOverrideReason("race");
        return r;
    }

    private Long openAs(Register r, String email) {
        as(email, CASHIER);
        try {
            return shiftService.open(open(r.getId())).getId();
        } finally {
            SecurityContextHolder.clearContext();
        }
    }

    private int count(String sql, Object arg) {
        return jdbc.queryForObject(sql, Integer.class, arg);
    }

    /** A cash event racing a force-close lands before the count (and is counted) or is refused - never after. */
    @Test
    void aCashEventRacingAForceCloseIsCountedOrRefusedNeverLost() throws Exception {
        int landed = 0;
        int refused = 0;
        for (int round = 0; round < 12; round++) {
            Register r = newRegister();
            Long shiftId = openAs(r, "cashier@kaknnea.local");
            CashEventDtos.CashEventRequest in = new CashEventDtos.CashEventRequest();
            in.setType("CASH_IN");
            in.setAmount(new BigDecimal("25"));
            in.setReason("race");

            CyclicBarrier gate = new CyclicBarrier(2);
            Future<Object> eventF = run(gate, "cashier@kaknnea.local", CASHIER, () -> cashEventService.create(shiftId, in));
            Future<Object> closeF = run(gate, "owner@kaknnea.local", OWNER, () -> shiftService.close(shiftId, force("125")));
            Object eventResult = eventF.get();
            Object closeResult = closeF.get();

            assertTrue(!failed(closeResult), "the force-close itself must succeed: " + closeResult);
            var shift = shiftRepository.findById(shiftId).orElseThrow();
            assertEquals("CLOSED", shift.getStatus());
            int events = count("select count(*) from cash_events where shift_id = ? and type = 'CASH_IN'", shiftId);
            if (failed(eventResult)) {
                refused++;
                assertEquals(0, events);
                assertEquals(0, new BigDecimal("100").compareTo(shift.getExpectedCash()));
            } else {
                landed++;
                assertEquals(1, events);
                assertEquals(0, new BigDecimal("125").compareTo(shift.getExpectedCash()));
            }
            assertEquals(1, count("select count(*) from cash_events where shift_id = ? and type = 'CLOSE_SHIFT'", shiftId));
        }
        assertEquals(12, landed + refused);
    }

    /** Two force-closes of one shift: exactly one wins, one CLOSE_SHIFT event, one force-close audit. */
    @Test
    void twoForceClosesOfOneShiftProduceExactlyOneClose() throws Exception {
        for (int round = 0; round < 5; round++) {
            Register r = newRegister();
            Long shiftId = openAs(r, "cashier@kaknnea.local");
            CyclicBarrier gate = new CyclicBarrier(2);
            Future<Object> a = run(gate, "owner@kaknnea.local", OWNER, () -> shiftService.close(shiftId, force("100")));
            Future<Object> b = run(gate, "owner@kaknnea.local", OWNER, () -> shiftService.close(shiftId, force("100")));
            Object ra = a.get();
            Object rb = b.get();
            assertEquals(1, (failed(ra) ? 0 : 1) + (failed(rb) ? 0 : 1), "one close only: " + ra + " / " + rb);
            assertEquals("CLOSED", shiftRepository.findById(shiftId).orElseThrow().getStatus());
            assertEquals(1, count("select count(*) from cash_events where shift_id = ? and type = 'CLOSE_SHIFT'", shiftId));
            assertEquals(1, count("select count(*) from audit_logs where entity = 'Shift' and entity_id = ? and action = 'SHIFT_FORCE_CLOSE'", String.valueOf(shiftId)));
        }
    }

    /** A pending shift: an approval racing a force-close - the force-close can never win; the approval closes it once. */
    @Test
    void anApprovalRacingAForceCloseOfAPendingShiftClosesItOnlyOnce() throws Exception {
        for (int round = 0; round < 5; round++) {
            Register r = newRegister();
            Long shiftId = openAs(r, "cashier@kaknnea.local");
            as("cashier@kaknnea.local", CASHIER);
            ShiftDtos.CloseShiftRequest close = new ShiftDtos.CloseShiftRequest();
            close.setClosingCash(new BigDecimal("900"));
            assertEquals("PENDING_APPROVAL", shiftService.close(shiftId, close).getStatus());
            SecurityContextHolder.clearContext();

            ShiftDtos.ApproveVarianceRequest approve = new ShiftDtos.ApproveVarianceRequest();
            approve.setManagerEmail("manager@kaknnea.local");
            approve.setPassword("Password123!");
            CyclicBarrier gate = new CyclicBarrier(2);
            Future<Object> a = run(gate, "owner@kaknnea.local", OWNER, () -> shiftService.approveVariance(shiftId, approve));
            Future<Object> f = run(gate, "owner@kaknnea.local", OWNER, () -> shiftService.close(shiftId, force("100")));
            Object ra = a.get();
            Object rf = f.get();

            assertTrue(!failed(ra), "the approval wins: " + ra);
            assertTrue(failed(rf), "a force-close of a pending shift is refused: " + rf);
            assertEquals("CLOSED", shiftRepository.findById(shiftId).orElseThrow().getStatus());
            assertEquals(900.0, shiftRepository.findById(shiftId).orElseThrow().getClosingCash().doubleValue(), 0.001);
            assertEquals(1, count("select count(*) from cash_events where shift_id = ? and type = 'CLOSE_SHIFT'", shiftId));
            assertEquals(0, count("select count(*) from audit_logs where entity = 'Shift' and entity_id = ? and action = 'SHIFT_FORCE_CLOSE'", String.valueOf(shiftId)));
        }
    }

    /** Reject racing a force-close on a pending shift: either order is valid, a double final outcome is not. */
    @Test
    void aRejectionRacingAForceCloseNeverLeavesTwoOutcomes() throws Exception {
        int reopened = 0;
        int closed = 0;
        for (int round = 0; round < 8; round++) {
            Register r = newRegister();
            Long shiftId = openAs(r, "cashier@kaknnea.local");
            as("cashier@kaknnea.local", CASHIER);
            ShiftDtos.CloseShiftRequest close = new ShiftDtos.CloseShiftRequest();
            close.setClosingCash(new BigDecimal("900"));
            shiftService.close(shiftId, close);
            SecurityContextHolder.clearContext();

            ShiftDtos.RejectVarianceRequest reject = new ShiftDtos.RejectVarianceRequest();
            reject.setManagerEmail("manager@kaknnea.local");
            reject.setPassword("Password123!");
            reject.setReason("recount");
            CyclicBarrier gate = new CyclicBarrier(2);
            Future<Object> a = run(gate, "owner@kaknnea.local", OWNER, () -> shiftService.rejectVariance(shiftId, reject));
            Future<Object> f = run(gate, "owner@kaknnea.local", OWNER, () -> shiftService.close(shiftId, force("100")));
            Object ra = a.get();
            Object rf = f.get();

            assertTrue(!failed(ra), "the rejection always succeeds (it takes the lock first or the pending state is still there): " + ra);
            String status = shiftRepository.findById(shiftId).orElseThrow().getStatus();
            int closeEvents = count("select count(*) from cash_events where shift_id = ? and type = 'CLOSE_SHIFT'", shiftId);
            if (failed(rf)) {
                reopened++;
                assertEquals("OPEN", status);
                assertEquals(0, closeEvents);
            } else {
                closed++;
                assertEquals("CLOSED", status);
                assertEquals(1, closeEvents);
            }
        }
        assertEquals(8, reopened + closed);
    }
}
