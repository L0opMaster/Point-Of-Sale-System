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
 * Real concurrency against the real database: these tests COMMIT (so they are not @Transactional) and clean up
 * what they created. They show that the register's unique constraint and the shift row lock - not Java checks -
 * are what keep two simultaneous requests from producing an invalid state.
 */
@SpringBootTest
@TestPropertySource(locations = "classpath:application-test.properties")
class ShiftConcurrencyIntegrationTest {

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
        r.setCode("CC-" + UUID.randomUUID().toString().substring(0, 8));
        r.setName("Concurrency");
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
    private static final String[] OWNER = {"ROLE_OWNER", "PERM_SHIFT_MANAGE", "PERM_POS_SALE"};

    @Test
    void twoSimultaneousOpensOnOneRegisterLeaveExactlyOneActiveShift() throws Exception {
        for (int round = 0; round < 5; round++) {
            Register r = newRegister();
            CyclicBarrier gate = new CyclicBarrier(2);
            Future<Object> a = run(gate, "cashier@kaknnea.local", CASHIER, () -> shiftService.open(open(r.getId())));
            Future<Object> b = run(gate, "accountant@kaknnea.local", CASHIER, () -> shiftService.open(open(r.getId())));
            Object ra = a.get();
            Object rb = b.get();

            assertEquals(1, (failed(ra) ? 0 : 1) + (failed(rb) ? 0 : 1), "exactly one open may win: " + ra + " / " + rb);
            assertEquals(1, shiftRepository.findByRegisterIdAndStatusIn(r.getId(), ShiftResolver.ACTIVE_STATUSES).size());
            assertEquals(1, jdbc.queryForObject("select count(*) from shifts where register_id = ?", Integer.class, r.getId()));
        }
    }

    /** A pending shift is decided by a close-time count; an approve and a reject racing must produce ONE outcome. */
    @Test
    void anApproveAndARejectRacingOnOnePendingShiftProduceExactlyOneOutcome() throws Exception {
        for (int round = 0; round < 5; round++) {
            Register r = newRegister();
            as("cashier@kaknnea.local", CASHIER);
            Long shiftId = shiftService.open(open(r.getId())).getId();
            ShiftDtos.CloseShiftRequest close = new ShiftDtos.CloseShiftRequest();
            close.setClosingCash(new BigDecimal("900"));
            assertEquals("PENDING_APPROVAL", shiftService.close(shiftId, close).getStatus());
            SecurityContextHolder.clearContext();

            ShiftDtos.ApproveVarianceRequest approve = new ShiftDtos.ApproveVarianceRequest();
            approve.setManagerEmail("manager@kaknnea.local");
            approve.setPassword("Password123!");
            ShiftDtos.RejectVarianceRequest reject = new ShiftDtos.RejectVarianceRequest();
            reject.setManagerEmail("manager@kaknnea.local");
            reject.setPassword("Password123!");
            reject.setReason("recount");

            CyclicBarrier gate = new CyclicBarrier(2);
            Future<Object> a = run(gate, "owner@kaknnea.local", OWNER, () -> shiftService.approveVariance(shiftId, approve));
            Future<Object> b = run(gate, "owner@kaknnea.local", OWNER, () -> shiftService.rejectVariance(shiftId, reject));
            Object ra = a.get();
            Object rb = b.get();

            assertEquals(1, (failed(ra) ? 0 : 1) + (failed(rb) ? 0 : 1), "one decision only: " + ra + " / " + rb);
            String status = shiftRepository.findById(shiftId).orElseThrow().getStatus();
            if (!failed(ra)) {
                assertEquals("CLOSED", status);
                assertEquals(1, jdbc.queryForObject("select count(*) from cash_events where shift_id = ? and type = 'CLOSE_SHIFT'", Integer.class, shiftId));
            } else {
                assertEquals("OPEN", status);
                assertEquals(0, jdbc.queryForObject("select count(*) from cash_events where shift_id = ? and type = 'CLOSE_SHIFT'", Integer.class, shiftId));
            }
        }
    }

    /**
     * Cash arriving while a close runs: the count either includes the cash event or the event is refused -
     * an event can never land AFTER the close has counted the drawer.
     */
    @Test
    void aCashEventRacingAClosePostsOnlyIfTheCloseCountedIt() throws Exception {
        int landedBeforeClose = 0;
        int refused = 0;
        for (int round = 0; round < 12; round++) {
            Register r = newRegister();
            as("cashier@kaknnea.local", CASHIER);
            Long shiftId = shiftService.open(open(r.getId())).getId();
            SecurityContextHolder.clearContext();

            CashEventDtos.CashEventRequest in = new CashEventDtos.CashEventRequest();
            in.setType("CASH_IN");
            in.setAmount(new BigDecimal("25"));
            in.setReason("race");
            ShiftDtos.CloseShiftRequest close = new ShiftDtos.CloseShiftRequest();
            close.setClosingCash(new BigDecimal("125"));

            CyclicBarrier gate = new CyclicBarrier(2);
            Future<Object> eventF = run(gate, "cashier@kaknnea.local", CASHIER, () -> cashEventService.create(shiftId, in));
            Future<Object> closeF = run(gate, "cashier@kaknnea.local", CASHIER, () -> shiftService.close(shiftId, close));
            Object eventResult = eventF.get();
            Object closeResult = closeF.get();

            assertTrue(!failed(closeResult), "the close itself must succeed: " + closeResult);
            BigDecimal expected = shiftRepository.findById(shiftId).orElseThrow().getExpectedCash();
            int events = jdbc.queryForObject("select count(*) from cash_events where shift_id = ? and type = 'CASH_IN'", Integer.class, shiftId);
            if (failed(eventResult)) {
                refused++;
                assertEquals(0, events);
                assertEquals(0, new BigDecimal("100").compareTo(expected), "close counted no event");
            } else {
                landedBeforeClose++;
                assertEquals(1, events);
                assertEquals(0, new BigDecimal("125").compareTo(expected), "the close counted the event it raced with");
            }
        }
        // (both outcomes are valid; what matters is that none was inconsistent)
        assertEquals(12, landedBeforeClose + refused);
    }
}
