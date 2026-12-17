package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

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
 * V179 (document numbers per store) against a LEGACY database at V178. A ONE-store shop changes nothing: the store gets no prefix, so every
 * number keeps today's format and sequence. In a several-store shop the store that has issued the most documents so far (lowest id on a
 * tie) keeps the current numbering without a prefix, and every other store gets the default prefix "S<id>-" so it can issue numbers
 * at once. Existing documents are never touched. Needs the disposable server; skipped otherwise.
 */
class MultiStoreStep9MigrationIntegrationTest {

    static final String FIXTURE_DB = "kaknnea_pos_migration_fixture_step9";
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

    private void freshDatabaseAt178() throws SQLException {
        try (Connection c = DriverManager.getConnection(adminUrl, user, password); Statement s = c.createStatement()) {
            s.execute("DROP DATABASE IF EXISTS " + FIXTURE_DB);
            s.execute("CREATE DATABASE " + FIXTURE_DB);
        } catch (SQLException e) {
            Assumptions.abort("cannot create the scratch database: " + e.getErrorCode());
        }
        flyway("178").migrate();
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

    private long count(String sql) throws SQLException {
        Long v = one(sql);
        return v == null ? 0 : v;
    }

    private String text(String sql) throws SQLException {
        try (Connection c = fixture(); Statement s = c.createStatement(); ResultSet rs = s.executeQuery(sql)) {
            rs.next();
            return rs.getString(1);
        }
    }

    private long sale(String number, Long storeId) throws SQLException {
        return insert("INSERT INTO sales (status, sale_number, store_id, subtotal, discount_amount, tax_rate, tax_amount, grand_total, total_amount, paid_amount, change_amount, created_at) "
                + "VALUES ('PAID', " + (number == null ? "NULL" : "'" + number + "'") + ", " + (storeId == null ? "NULL" : storeId)
                + ", 1, 0, 0, 0, 1, 1, 1, 0, NOW())");
    }

    @Test
    void aOneStoreShop_getsNoPrefix_andKeepsEveryNumber() throws Exception {
        freshDatabaseAt178();
        long main = one("SELECT MIN(id) FROM stores");
        sale("SR-2026-00001", main);
        sale("TKT-2026-00002", null);

        flyway(null).migrate();

        assertEquals(1, count("SELECT COUNT(*) FROM store_settings"));
        assertNull(text("SELECT invoice_prefix FROM store_settings WHERE store_id = " + main), "one store: today's format, no prefix");
        assertEquals(0, count("SELECT COUNT(*) FROM document_counters WHERE doc_type <> 'DELIVERY_NOTE'"), "no invoice-number counter is started (the delivery-note counter is Step 10's)");
        assertEquals("SR-2026-00001", text("SELECT sale_number FROM sales WHERE sale_number = 'SR-2026-00001'"));
        assertEquals(2, count("SELECT COUNT(*) FROM sales"));
    }

    @Test
    void severalStores_theBusiestKeepsTheCurrentNumbering_theOthersGetADefaultPrefix() throws Exception {
        freshDatabaseAt178();
        exec("INSERT INTO stores (name, created_at, updated_at) VALUES ('Branch', NOW(), NOW())");
        exec("INSERT INTO stores (name, created_at, updated_at) VALUES ('Kiosk', NOW(), NOW())");
        long main = one("SELECT MIN(id) FROM stores");
        long branch = one("SELECT id FROM stores WHERE name = 'Branch'");
        long kiosk = one("SELECT id FROM stores WHERE name = 'Kiosk'");
        sale("SR-2026-00001", branch);
        sale("SR-2026-00002", branch);
        sale("SR-2026-00003", main);

        flyway(null).migrate();

        assertEquals(3, count("SELECT COUNT(*) FROM store_settings"));
        assertNull(text("SELECT invoice_prefix FROM store_settings WHERE store_id = " + branch), "the store that issued the most keeps the current numbering");
        assertEquals("S" + main + "-", text("SELECT invoice_prefix FROM store_settings WHERE store_id = " + main));
        assertEquals("S" + kiosk + "-", text("SELECT invoice_prefix FROM store_settings WHERE store_id = " + kiosk));
        assertEquals(3, count("SELECT COUNT(*) FROM sales WHERE sale_number LIKE 'SR-2026-0000_'"), "existing numbers untouched");
        // the full number is unique: the same prefix cannot belong to two stores
        assertEquals(true, fails("UPDATE store_settings SET invoice_prefix = 'S" + kiosk + "-' WHERE store_id = " + branch));
        // a counter row is unique per prefix and type
        exec("INSERT INTO document_counters (prefix, doc_type, last_number) VALUES ('X-', 'SALE', 1)");
        assertEquals(true, fails("INSERT INTO document_counters (prefix, doc_type, last_number) VALUES ('X-', 'SALE', 1)"));
    }

    @Test
    void severalStores_withNoSalesYet_theLowestIdKeepsTheCurrentNumbering() throws Exception {
        freshDatabaseAt178();
        exec("INSERT INTO stores (name, created_at, updated_at) VALUES ('Branch', NOW(), NOW())");
        long main = one("SELECT MIN(id) FROM stores");
        long branch = one("SELECT MAX(id) FROM stores");
        flyway(null).migrate();
        assertNull(text("SELECT invoice_prefix FROM store_settings WHERE store_id = " + main));
        assertEquals("S" + branch + "-", text("SELECT invoice_prefix FROM store_settings WHERE store_id = " + branch));
    }

    @Test
    void aStoreThatHadNoSettingsRow_getsOne_andRunningTwiceChangesNothing() throws Exception {
        freshDatabaseAt178();
        exec("INSERT INTO stores (name, created_at, updated_at) VALUES ('Late', NOW(), NOW())"); // created after V178: no row
        long late = one("SELECT MAX(id) FROM stores");
        assertEquals(0, count("SELECT COUNT(*) FROM store_settings WHERE store_id = " + late));
        flyway(null).migrate();
        assertEquals(1, count("SELECT COUNT(*) FROM store_settings WHERE store_id = " + late));
        String before = text("SELECT GROUP_CONCAT(CONCAT(store_id, ':', COALESCE(invoice_prefix, '-')) ORDER BY store_id) FROM store_settings");
        flyway(null).migrate();
        assertEquals(before, text("SELECT GROUP_CONCAT(CONCAT(store_id, ':', COALESCE(invoice_prefix, '-')) ORDER BY store_id) FROM store_settings"));
    }
}
