package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.service.DocumentNumberService;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.concurrent.Callable;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.TestPropertySource;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionTemplate;

/**
 * Delivery note numbers (DN-nnnnn) come from the locked counter (the Step 9 mechanism), no longer from "highest id + 1": parallel notes
 * never get the same number and never skip one. NOT transactional on purpose: it needs real commits and real lock waits.
 */
@SpringBootTest
@TestPropertySource(locations = "classpath:application-test.properties")
class MultiStoreStep10DeliveryNoteNumberIntegrationTest {

    @Autowired private DocumentNumberService numbers;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private PlatformTransactionManager tm;

    private TransactionTemplate tx() {
        TransactionTemplate t = new TransactionTemplate(tm);
        t.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        return t;
    }

    @BeforeEach
    void startAt100() {
        tx().executeWithoutResult(s -> jdbc.update(
                "insert into document_counters (prefix, doc_type, last_number) values ('DN-', 'DELIVERY_NOTE', 100) on duplicate key update last_number = 100"));
    }

    @AfterEach
    void cleanUp() {
        tx().executeWithoutResult(s -> jdbc.update("delete from document_counters where prefix = 'DN-' and doc_type = 'DELIVERY_NOTE'"));
    }

    @Test
    void parallelDeliveryNotes_getUniqueConsecutiveNumbers_continuingFromTheCounter() throws Exception {
        int threads = 12;
        int each = 5;
        ExecutorService pool = Executors.newFixedThreadPool(threads);
        CountDownLatch start = new CountDownLatch(1);
        List<Future<List<String>>> futures = new ArrayList<>();
        for (int t = 0; t < threads; t++) {
            futures.add(pool.submit((Callable<List<String>>) () -> {
                start.await();
                List<String> mine = new ArrayList<>();
                for (int i = 0; i < each; i++) {
                    mine.add(tx().execute(s -> numbers.nextDeliveryNoteNumber()));
                }
                return mine;
            }));
        }
        start.countDown();
        List<String> all = new ArrayList<>();
        for (Future<List<String>> f : futures) {
            all.addAll(f.get(120, TimeUnit.SECONDS));
        }
        pool.shutdown();
        assertEquals(60, all.size());
        assertEquals(60, new HashSet<>(all).size(), "no duplicate");
        assertTrue(all.stream().allMatch(n -> n.matches("DN-\\d{5}")), "the current DN-<5 digits> format");
        List<String> sorted = new ArrayList<>(all);
        java.util.Collections.sort(sorted);
        for (int i = 0; i < 60; i++) {
            assertEquals(String.format("DN-%05d", 101 + i), sorted.get(i), "no gap, continuing after 100");
        }
    }

    @Test
    void aRolledBackNoteReturnsItsNumber() {
        assertEquals("DN-00101", tx().execute(s -> numbers.nextDeliveryNoteNumber()));
        try {
            tx().executeWithoutResult(s -> {
                assertEquals("DN-00102", numbers.nextDeliveryNoteNumber());
                throw new IllegalStateException("note failed");
            });
        } catch (IllegalStateException expected) {
            // rolled back
        }
        assertEquals("DN-00102", tx().execute(s -> numbers.nextDeliveryNoteNumber()));
    }
}
