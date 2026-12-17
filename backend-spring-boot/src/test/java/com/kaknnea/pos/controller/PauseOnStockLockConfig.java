package com.kaknnea.pos.controller;

import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.hibernate.resource.jdbc.spi.StatementInspector;
import org.springframework.boot.autoconfigure.orm.jpa.HibernatePropertiesCustomizer;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;

/**
 * Makes a race deterministic. A test names one thread with {@link #pause}; that thread stops right before it executes
 * its first locking read of a stock row - i.e. while it already holds every lock taken earlier (the document row, the
 * product row) - until {@link #release()}. Another thread then runs the same operation: if the earlier locks work, it
 * has to WAIT behind the paused thread; if they do not, it runs straight through and the stock moves twice.
 *
 * <p>Import it with {@code @Import(PauseOnStockLockConfig.class)}; it is inert unless a thread has been named.
 */
@TestConfiguration
class PauseOnStockLockConfig {

    private static volatile Thread paused;
    private static volatile CountDownLatch reached = new CountDownLatch(0);
    private static volatile CountDownLatch release = new CountDownLatch(0);

    /** Arms the pause for {@code thread}; returns a latch that opens when it has stopped. */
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
    HibernatePropertiesCustomizer pauseOnStockLockCustomizer() {
        StatementInspector inspector = sql -> {
            String lower = sql.toLowerCase();
            if (Thread.currentThread() == paused && reached.getCount() > 0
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
