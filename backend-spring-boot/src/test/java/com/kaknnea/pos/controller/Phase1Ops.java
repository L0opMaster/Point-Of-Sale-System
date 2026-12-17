package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.domain.User;
import java.util.concurrent.Callable;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.springframework.security.core.context.SecurityContextHolder;

/**
 * Runs a service call as a given user on its own thread - the way a separate request would - and hands back either the
 * result or the exception it threw, so a test can assert on both outcomes of a race.
 */
final class Phase1Ops {

    private Phase1Ops() {}

    static final class Op {
        final Thread thread;
        private final CompletableFuture<Object> result = new CompletableFuture<>();

        private Op(User user, String[] authorities, Callable<?> call) {
            thread = new Thread(() -> {
                Phase1Fixtures.signInAs(user, authorities);
                try {
                    result.complete(call.call());
                } catch (Throwable t) {
                    result.complete(t);
                } finally {
                    SecurityContextHolder.clearContext();
                }
            }, "phase1-op");
            thread.setDaemon(true);
        }

        void start() {
            thread.start();
        }

        boolean isDone() {
            return result.isDone();
        }

        /** The value the call returned, or the Throwable it threw. Fails the test if it does not finish. */
        Object outcome() throws Exception {
            return result.get(45, TimeUnit.SECONDS);
        }

        boolean failed() throws Exception {
            return outcome() instanceof Throwable;
        }

        String message() throws Exception {
            return outcome() instanceof Throwable t ? String.valueOf(t.getMessage()) : null;
        }
    }

    /** A thread that is ready but not started (so a pause can be armed for it first). */
    static Op prepare(User user, String[] authorities, Callable<?> call) {
        return new Op(user, authorities, call);
    }

    static Op run(User user, String[] authorities, Callable<?> call) {
        Op op = prepare(user, authorities, call);
        op.start();
        return op;
    }

    /**
     * Starts {@code first} paused while it holds its early locks (see PauseOnStockLockConfig), then starts
     * {@code second} and checks that it is made to WAIT behind it. Returns once both have finished.
     */
    static void raceBehindAPausedOp(Op first, Op second) throws Exception {
        CountDownLatch reached = PauseOnStockLockConfig.pause(first.thread);
        first.start();
        assertTrue(reached.await(20, TimeUnit.SECONDS), "the first operation never reached its stock lock");
        second.start();
        Thread.sleep(1500);
        assertFalse(second.isDone(), "the second operation ran straight through instead of waiting for the first one's locks");
        PauseOnStockLockConfig.release();
        first.outcome();
        second.outcome();
    }
}
