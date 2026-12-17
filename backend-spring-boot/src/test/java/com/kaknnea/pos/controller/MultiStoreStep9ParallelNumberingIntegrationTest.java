package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.service.DocumentNumberService;
import java.util.ArrayList;
import java.util.Collections;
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
 * Parallel document numbers: many threads, each in its own committed transaction, take numbers of one store at the same moment. Every
 * number is different and together they are exactly 1..N (no duplicate, no gap); a transaction that rolls back returns its number; two
 * stores never share a counter. NOT transactional on purpose: it needs real commits and real lock waits.
 */
@SpringBootTest
@TestPropertySource(locations = "classpath:application-test.properties")
class MultiStoreStep9ParallelNumberingIntegrationTest {

    @Autowired private DocumentNumberService numbers;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private PlatformTransactionManager tm;
    @Autowired private org.springframework.context.ApplicationContext ctx;

    private Long storeA;
    private Long storeB;
    private String prefixA;
    private String prefixB;

    private TransactionTemplate tx() {
        TransactionTemplate t = new TransactionTemplate(tm);
        t.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        return t;
    }

    @BeforeEach
    void setUp() {
        String sfx = java.util.UUID.randomUUID().toString().substring(0, 6).toUpperCase();
        prefixA = "PA" + sfx + "-";
        prefixB = "PB" + sfx + "-";
        storeA = tx().execute(s -> newStore("Par A " + sfx, prefixA));
        storeB = tx().execute(s -> newStore("Par B " + sfx, prefixB));
    }

    private Long newStore(String name, String prefix) {
        jdbc.update("insert into stores (name, created_at, updated_at) values (?, now(), now())", name);
        Long id = jdbc.queryForObject("select max(id) from stores", Long.class);
        jdbc.update("insert into store_settings (store_id, invoice_prefix) values (?, ?)", id, prefix);
        return id;
    }

    @AfterEach
    void cleanUp() {
        tx().executeWithoutResult(s -> {
            jdbc.update("delete from document_counters where prefix in (?, ?)", prefixA, prefixB);
            jdbc.update("delete from store_settings where store_id in (?, ?)", storeA, storeB);
            jdbc.update("delete from stores where id in (?, ?)", storeA, storeB);
        });
    }

    private List<String> takeInParallel(Long store, DocumentNumberService.Type type, int threads, int each) throws Exception {
        ExecutorService pool = Executors.newFixedThreadPool(threads);
        CountDownLatch start = new CountDownLatch(1);
        List<Future<List<String>>> futures = new ArrayList<>();
        for (int t = 0; t < threads; t++) {
            futures.add(pool.submit((Callable<List<String>>) () -> {
                start.await();
                List<String> mine = new ArrayList<>();
                for (int i = 0; i < each; i++) {
                    mine.add(tx().execute(s -> numbers.next(store, type)));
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
        return all;
    }

    @Test
    void parallelSalesInOneStoreGetUniqueConsecutiveNumbers() throws Exception {
        List<String> all = takeInParallel(storeA, DocumentNumberService.Type.SALE, 12, 10);
        assertEquals(120, all.size());
        assertEquals(120, new java.util.HashSet<>(all).size(), "no duplicate");
        List<String> sorted = new ArrayList<>(all);
        Collections.sort(sorted);
        for (int i = 0; i < 120; i++) {
            assertEquals(prefixA + String.format("%05d", i + 1), sorted.get(i), "no gap at " + (i + 1));
        }
    }

    @Test
    void twoStoresInParallelNeverShareACounter() throws Exception {
        ExecutorService both = Executors.newFixedThreadPool(2);
        Future<List<String>> a = both.submit(() -> takeInParallel(storeA, DocumentNumberService.Type.SALE, 6, 8));
        Future<List<String>> b = both.submit(() -> takeInParallel(storeB, DocumentNumberService.Type.SALE, 6, 8));
        List<String> na = a.get(120, TimeUnit.SECONDS);
        List<String> nb = b.get(120, TimeUnit.SECONDS);
        both.shutdown();
        assertTrue(na.stream().allMatch(n -> n.startsWith(prefixA)));
        assertTrue(nb.stream().allMatch(n -> n.startsWith(prefixB)));
        assertEquals(48, new java.util.HashSet<>(na).size());
        assertEquals(48, new java.util.HashSet<>(nb).size());
        assertTrue(na.contains(prefixA + "00048") && nb.contains(prefixB + "00048"), "each store counted 1..48 on its own");
    }

    @Test
    void aRolledBackTransactionReturnsItsNumber() {
        assertEquals(prefixA + "00001", tx().execute(s -> numbers.next(storeA, DocumentNumberService.Type.SALE)));
        try {
            tx().executeWithoutResult(s -> {
                assertEquals(prefixA + "00002", numbers.next(storeA, DocumentNumberService.Type.SALE));
                throw new IllegalStateException("sale failed");
            });
        } catch (IllegalStateException expected) {
            // rolled back
        }
        assertEquals(prefixA + "00002", tx().execute(s -> numbers.next(storeA, DocumentNumberService.Type.SALE)), "no gap");
    }

    @Test
    void theTypesCountSeparately() {
        assertEquals(prefixA + "00001", tx().execute(s -> numbers.next(storeA, DocumentNumberService.Type.SALE)));
        assertEquals(prefixA + "R00001", tx().execute(s -> numbers.next(storeA, DocumentNumberService.Type.REFUND)));
        assertEquals(prefixA + "B00001", tx().execute(s -> numbers.next(storeA, DocumentNumberService.Type.BILL)));
        assertEquals(prefixA + "C00001", tx().execute(s -> numbers.next(storeA, DocumentNumberService.Type.COMBINED_BILL)));
        assertEquals(prefixA + "00002", tx().execute(s -> numbers.next(storeA, DocumentNumberService.Type.SALE)));
    }

    @Test
    void aStoreWithNoPrefix_orNoStore_getsNoNumber_soTheCurrentFormatIsUsed_andNoCounterIsBorrowed() {
        Long plain = tx().execute(s -> {
            jdbc.update("insert into stores (name, created_at, updated_at) values (?, now(), now())", "Par plain " + System.nanoTime());
            Long id = jdbc.queryForObject("select max(id) from stores", Long.class);
            jdbc.update("insert into store_settings (store_id) values (?)", id);
            return id;
        });
        try {
            assertNull(tx().execute(s -> numbers.next(plain, DocumentNumberService.Type.SALE)));
            assertNull(tx().execute(s -> numbers.next(null, DocumentNumberService.Type.SALE)));
            assertEquals(0, jdbc.queryForObject("select count(*) from document_counters where prefix = ''", Integer.class));
        } finally {
            tx().executeWithoutResult(s -> {
                jdbc.update("delete from store_settings where store_id = ?", plain);
                jdbc.update("delete from stores where id = ?", plain);
            });
        }
    }
}
