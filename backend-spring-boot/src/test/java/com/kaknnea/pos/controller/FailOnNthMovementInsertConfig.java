package com.kaknnea.pos.controller;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Iterator;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;
import org.hibernate.CallbackException;
import org.hibernate.Interceptor;
import org.hibernate.resource.jdbc.spi.StatementInspector;
import org.springframework.boot.autoconfigure.orm.jpa.HibernatePropertiesCustomizer;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;

/**
 * Test-only fault injection for the goods-receipt rollback tests. It lives in the test tree, is inert unless a test
 * arms it, and only ever acts on the ONE thread the test names. Two modes:
 *
 * <ul>
 *   <li>{@link #arm}: the thread fails when it is about to execute its Nth {@code INSERT INTO stock_movements} - a
 *       fault in the middle of the receipt's INSERTs (pending UPDATEs are not yet sent at that point);
 *   <li>{@link #armFailAfterFlush}: the thread fails in Hibernate's {@code postFlush} callback, i.e. AFTER a flush has
 *       executed its SQL, and only once the statements the test asked for (for example the UPDATEs of the stock row,
 *       the product, the order lines and the order) have all really been executed on that thread's connection. The
 *       fault therefore cannot fire before those updates reached the database, and it fires before the transaction can
 *       commit.
 * </ul>
 *
 * Every SQL statement the armed thread executes is recorded ({@link #executedStatements}), so a test can prove what
 * ran before the fault instead of assuming it.
 */
@TestConfiguration
class FailOnNthMovementInsertConfig {

    private static volatile Thread armed;
    private static volatile int failAt;
    private static final AtomicInteger seen = new AtomicInteger();

    private static volatile Thread flushArmed;
    private static volatile List<String> requiredBeforeFault = List.of();
    private static volatile boolean flushFaultFired;

    private static final List<String> executed = Collections.synchronizedList(new ArrayList<>());

    static void arm(Thread thread, int nthMovementInsert) {
        seen.set(0);
        failAt = nthMovementInsert;
        executed.clear();
        armed = thread;
    }

    /**
     * Fails {@code thread} in postFlush, once every prefix in {@code requiredStatementPrefixes} (lower-case, e.g.
     * {@code "update stock_items"}) has been executed by it.
     */
    static void armFailAfterFlush(Thread thread, List<String> requiredStatementPrefixes) {
        executed.clear();
        flushFaultFired = false;
        requiredBeforeFault = List.copyOf(requiredStatementPrefixes);
        flushArmed = thread;
    }

    static void disarm() {
        armed = null;
        flushArmed = null;
    }

    static int movementInsertsSeen() {
        return seen.get();
    }

    static boolean flushFaultFired() {
        return flushFaultFired;
    }

    /** The SQL (lower-cased) the armed thread executed, in order, since the last arm. */
    static List<String> executedStatements() {
        synchronized (executed) {
            return new ArrayList<>(executed);
        }
    }

    private static boolean executedAll(List<String> prefixes) {
        synchronized (executed) {
            return prefixes.stream().allMatch(p -> executed.stream().anyMatch(sql -> sql.startsWith(p)));
        }
    }

    @Bean
    HibernatePropertiesCustomizer failOnNthMovementInsertCustomizer() {
        StatementInspector inspector = sql -> {
            Thread current = Thread.currentThread();
            if (current == armed || current == flushArmed) {
                String lower = sql.toLowerCase();
                executed.add(lower);
                if (current == armed && lower.startsWith("insert into stock_movements")
                        && seen.incrementAndGet() == failAt) {
                    throw new IllegalStateException("forced failure on movement insert #" + failAt);
                }
            }
            return sql;
        };
        Interceptor afterFlush = new Interceptor() {
            @Override
            public void postFlush(Iterator<Object> entities) throws CallbackException {
                if (Thread.currentThread() == flushArmed && !flushFaultFired && executedAll(requiredBeforeFault)) {
                    flushFaultFired = true;
                    throw new IllegalStateException("forced failure after flush");
                }
            }
        };
        return props -> {
            props.put("hibernate.session_factory.statement_inspector", inspector);
            props.put("hibernate.session_factory.interceptor", afterFlush);
        };
    }
}
