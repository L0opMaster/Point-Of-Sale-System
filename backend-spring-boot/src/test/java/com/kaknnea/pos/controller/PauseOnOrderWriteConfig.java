package com.kaknnea.pos.controller;

import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.hibernate.resource.jdbc.spi.StatementInspector;
import org.springframework.boot.autoconfigure.orm.jpa.HibernatePropertiesCustomizer;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;

/**
 * Test-only synchronization hook for the reverse production race: the thread named with {@link #pause} stops right
 * before it executes its first {@code UPDATE production_orders} - i.e. while it holds the order row lock it took with
 * {@code SELECT ... FOR UPDATE} and has decided its outcome (a cancel of a DRAFT order touches no stock, so
 * {@link PauseOnStockLockConfig} would never fire for it) - until {@link #release()}. Another thread then runs the
 * competing operation and has to WAIT for that lock.
 *
 * <p>It lives in the test source tree and is only active in a test class that imports it and names a thread; nothing in
 * the application references it, and with no thread named the inspector returns every statement untouched.
 */
@TestConfiguration
class PauseOnOrderWriteConfig {

    private static volatile Thread paused;
    private static volatile CountDownLatch reached = new CountDownLatch(0);
    private static volatile CountDownLatch release = new CountDownLatch(0);

    static CountDownLatch pause(Thread thread) {
        reached = new CountDownLatch(1);
        release = new CountDownLatch(1);
        paused = thread;
        return reached;
    }

    static void release() {
        release.countDown();
    }

    static void reset() {
        paused = null;
        release.countDown();
    }

    @Bean
    HibernatePropertiesCustomizer pauseOnOrderWriteCustomizer() {
        StatementInspector inspector = sql -> {
            if (Thread.currentThread() == paused && reached.getCount() > 0
                    && sql.toLowerCase().startsWith("update production_orders")) {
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
