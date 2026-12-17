package com.kaknnea.pos.controller;

import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.hibernate.resource.jdbc.spi.StatementInspector;
import org.springframework.boot.autoconfigure.orm.jpa.HibernatePropertiesCustomizer;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;

/**
 * Test-only synchronization hook: the thread named with {@link #pause} stops right before it executes its first
 * {@code UPDATE supplier_invoices} - after everything it read for the edit has been read (so its view of the data is
 * fixed) and before its change reaches the database - until {@link #release()}. Another thread can then commit a
 * conflicting bill in between. Inert unless a test names a thread; lives in the test tree only.
 */
@TestConfiguration
class PauseOnInvoiceUpdateConfig {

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
    HibernatePropertiesCustomizer pauseOnInvoiceUpdateCustomizer() {
        StatementInspector inspector = sql -> {
            if (Thread.currentThread() == paused && reached.getCount() > 0
                    && sql.toLowerCase().startsWith("update supplier_invoices")) {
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
