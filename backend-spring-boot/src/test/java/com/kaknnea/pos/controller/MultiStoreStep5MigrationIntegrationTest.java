package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.Assumptions;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

/**
 * V177 (tables and reservations per store) against a LEGACY database: V1..V176 are migrated into a scratch schema, tables and reservations
 * are planted, then V177 runs. A ticket with a shift gets the shift's store (or its register's); with no shift it gets the only
 * store of a one-store shop, else stays NULL; voided tickets keep their store; a free-text slot store that names a store id becomes
 * that store, the rest are NULL (or the only store), and the old text is kept. Needs the disposable server; skipped otherwise.
 */
class MultiStoreStep5MigrationIntegrationTest {

    static final String FIXTURE_DB = "kaknnea_pos_migration_fixture_step5";
    private static final String PARAMS = "?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC&allowMultiQueries=true";

    private static String adminUrl;
    private static String fixtureUrl;
    private static String user;
    private static String password;

    @BeforeAll
    static void guard() {
        Assumptions.assumeTrue(System.getenv("TEST_DB_PORT") != null, "no disposable test server configured: skipped");
        String endpoint = DisposableTestEndpoint.verifyEnvironment();
        user = System.getenv("TEST_DB_USER");
        password = System.getenv("TEST_DB_PASSWORD");
        adminUrl = "jdbc:mysql://" + endpoint + "/" + PARAMS; // (no database: it may not exist yet on a fresh server)
        fixtureUrl = "jdbc:mysql://" + endpoint + "/" + FIXTURE_DB + PARAMS;
    }

    @AfterAll
    static void dropFixture() {
        if (adminUrl == null) {
            return;
        }
        try (Connection c = DriverManager.getConnection(adminUrl, user, password); Statement s = c.createStatement()) {
            s.execute("DROP DATABASE IF EXISTS " + FIXTURE_DB);
        } catch (SQLException ignored) {
            // nothing to drop
        }
    }

    private Connection fixture() throws SQLException {
        return DriverManager.getConnection(fixtureUrl, user, password);
    }

    private Flyway flyway(String target) {
        var cfg = Flyway.configure().dataSource(fixtureUrl, user, password).locations("classpath:db/migration");
        if (target != null) {
            cfg.target(target);
        }
        return cfg.load();
    }

    private void exec(String sql) throws SQLException {
        try (Connection c = fixture(); Statement s = c.createStatement()) {
            s.execute(sql);
        }
    }

    private Long one(String sql) throws SQLException {
        try (Connection c = fixture(); Statement s = c.createStatement(); ResultSet rs = s.executeQuery(sql)) {
            rs.next();
            long v = rs.getLong(1);
            return rs.wasNull() ? null : v;
        }
    }

    private void freshDatabaseAt176() throws SQLException {
        try (Connection c = DriverManager.getConnection(adminUrl, user, password); Statement s = c.createStatement()) {
            s.execute("DROP DATABASE IF EXISTS " + FIXTURE_DB);
            s.execute("CREATE DATABASE " + FIXTURE_DB);
        } catch (SQLException e) {
            Assumptions.abort("cannot create the scratch database: " + e.getErrorCode());
        }
        flyway("176").migrate();
    }

    /** Runs an INSERT and returns its generated id (each call has its own connection, so no session variables). */
    /** Runs an INSERT and returns its generated id (each call has its own connection, so no session variables). */
    private long insert(String sql) throws SQLException {
        try (Connection c = fixture(); Statement s = c.createStatement()) {
            s.executeUpdate(sql, Statement.RETURN_GENERATED_KEYS);
            try (ResultSet rs = s.getGeneratedKeys()) {
                rs.next();
                return rs.getLong(1);
            }
        }
    }

    private long table(String number) throws SQLException {
        return insert("INSERT INTO tables (table_number, status, capacity, is_active, created_at, updated_at) VALUES ('" + number + "', 'AVAILABLE', 4, 1, NOW(), NOW())");
    }

    private long reservation(long tableId) throws SQLException {
        return insert("INSERT INTO reservations (table_id, customer_name, customer_phone, reservation_date, reservation_time, guest_count, status, created_at) "
                + "VALUES (" + tableId + ", 'G', '012', CURDATE() + INTERVAL 2 DAY, '18:00:00', 2, 'CONFIRMED', NOW())");
    }

    private boolean fails(String sql) throws SQLException {
        try {
            exec(sql);
            return false;
        } catch (SQLException e) {
            return true;
        }
    }

    @Test
    void withTwoStores_tablesAndReservationsStayUnassigned_andTheNumbersAreUniquePerStore() throws Exception {
        freshDatabaseAt176();
        exec("INSERT INTO stores (name, created_at, updated_at) VALUES ('Branch', NOW(), NOW())");
        Long main = one("SELECT MIN(id) FROM stores");
        Long branch = one("SELECT MAX(id) FROM stores");
        long t1 = table("1");
        long t2 = table("2");
        long r1 = reservation(t1);

        flyway(null).migrate();

        assertNull(one("SELECT store_id FROM tables WHERE id = " + t1), "two stores: nobody can say whose table it is");
        assertNull(one("SELECT store_id FROM tables WHERE id = " + t2));
        assertNull(one("SELECT store_id FROM reservations WHERE id = " + r1), "it takes its table's store, which is none");
        // table numbers: unique per store, not globally
        exec("UPDATE tables SET store_id = " + main + " WHERE id = " + t1);
        exec("INSERT INTO tables (table_number, status, capacity, is_active, store_id, created_at, updated_at) VALUES ('1', 'AVAILABLE', 4, 1, " + branch + ", NOW(), NOW())");
        assertEquals(true, fails("INSERT INTO tables (table_number, status, capacity, is_active, store_id, created_at, updated_at) VALUES ('1', 'AVAILABLE', 4, 1, " + main + ", NOW(), NOW())"),
                "the same number twice in one store is refused by the database");
        assertEquals(0L, one("SELECT COUNT(*) FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'tables' AND NON_UNIQUE = 0 "
                + "AND INDEX_NAME <> 'PRIMARY' AND INDEX_NAME <> 'uk_tables_store_number' AND INDEX_NAME <> 'idx_tables_qr_token' AND INDEX_NAME NOT LIKE 'qr%' "
                + "AND COLUMN_NAME = 'table_number'"), "no global unique index on the number is left");
        assertEquals(4L, one("SELECT unassigned_ticket_alert_hours FROM business_settings LIMIT 1"));
        assertEquals(1L, one("SELECT COUNT(*) FROM information_schema.KEY_COLUMN_USAGE WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reservations' "
                + "AND COLUMN_NAME = 'store_id' AND REFERENCED_TABLE_NAME = 'stores'"));
        flyway(null).migrate(); // nothing left to do
    }

    @Test
    void inAOneStoreShop_everythingIsAssignedToTheOnlyStore() throws Exception {
        freshDatabaseAt176();
        Long only = one("SELECT id FROM stores");
        assertEquals(1L, one("SELECT COUNT(*) FROM stores"));
        long t1 = table("A1");
        long t2 = table("A2");
        long r1 = reservation(t1);

        flyway(null).migrate();

        assertEquals(only, one("SELECT store_id FROM tables WHERE id = " + t1));
        assertEquals(only, one("SELECT store_id FROM tables WHERE id = " + t2));
        assertEquals(only, one("SELECT store_id FROM reservations WHERE id = " + r1));
        assertEquals(0L, one("SELECT COUNT(*) FROM tables WHERE store_id IS NULL"));
        assertEquals(true, fails("INSERT INTO tables (table_number, status, capacity, is_active, store_id, created_at, updated_at) VALUES ('A1', 'AVAILABLE', 4, 1, " + only + ", NOW(), NOW())"),
                "the numbers stay unique in a one-store shop");
    }
}
