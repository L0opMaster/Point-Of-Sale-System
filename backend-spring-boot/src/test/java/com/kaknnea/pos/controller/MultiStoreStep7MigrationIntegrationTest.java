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
 * V178 (store_settings) against a LEGACY database: V1..V177 are migrated into a scratch schema with company-level settings, then V178 runs.
 * Every existing store gets a row with every value NULL ("inherit the company value"), the company columns are untouched, and a second
 * run changes nothing. Needs the disposable server; skipped otherwise.
 */
class MultiStoreStep7MigrationIntegrationTest {

    static final String FIXTURE_DB = "kaknnea_pos_migration_fixture_step7";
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

    private void freshDatabaseAt177() throws SQLException {
        try (Connection c = DriverManager.getConnection(adminUrl, user, password); Statement s = c.createStatement()) {
            s.execute("DROP DATABASE IF EXISTS " + FIXTURE_DB);
            s.execute("CREATE DATABASE " + FIXTURE_DB);
        } catch (SQLException e) {
            Assumptions.abort("cannot create the scratch database: " + e.getErrorCode());
        }
        flyway("177").migrate();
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

    @Test
    void everyExistingStoreGetsARowOfNulls_andTheCompanyColumnsAreUntouched() throws Exception {
        freshDatabaseAt177();
        exec("INSERT INTO stores (name, created_at, updated_at) VALUES ('Branch', NOW(), NOW())");
        exec("INSERT INTO business_settings (business_name, address, phone, receipt_footer, discount_limit_percent, cash_out_limit, refund_approval_limit, "
                + "held_ticket_stale_timeout_minutes, unassigned_ticket_alert_hours, require_shift_for_sales) "
                + "VALUES ('Company', 'Company street', '011', 'Thanks', 7.50, 120.00, 60.00, 45, 6, 0) "
                + "ON DUPLICATE KEY UPDATE business_name = VALUES(business_name)");
        long stores = count("SELECT COUNT(*) FROM stores");

        flyway(null).migrate();

        assertEquals(stores, count("SELECT COUNT(*) FROM store_settings"), "one row per store");
        assertEquals(0, count("SELECT COUNT(*) FROM store_settings WHERE discount_limit_percent IS NOT NULL OR cash_out_limit IS NOT NULL "
                + "OR refund_approval_limit IS NOT NULL OR unassigned_ticket_alert_hours IS NOT NULL OR held_ticket_stale_timeout_minutes IS NOT NULL "
                + "OR require_shift_for_sales IS NOT NULL OR display_name IS NOT NULL OR address IS NOT NULL OR phone IS NOT NULL "
                + "OR tax_id_line IS NOT NULL OR receipt_footer IS NOT NULL"), "every value NULL = inherit");
        assertEquals(1, count("SELECT COUNT(*) FROM business_settings WHERE business_name = 'Company' AND address = 'Company street' AND discount_limit_percent = 7.50 "
                + "AND cash_out_limit = 120.00 AND held_ticket_stale_timeout_minutes = 45 AND unassigned_ticket_alert_hours = 6 AND require_shift_for_sales = 0"),
                "the company columns keep their values");
        // a store cannot have two rows, and a row cannot outlive its store
        assertTrue(fails("INSERT INTO store_settings (store_id) SELECT MIN(id) FROM stores"));
        assertTrue(fails("INSERT INTO store_settings (store_id) VALUES (999999)"));
        // running the migration set again changes nothing
        flyway(null).migrate();
        assertEquals(stores, count("SELECT COUNT(*) FROM store_settings"));
    }

    @Test
    void aOneStoreShop_getsOneRowOfNulls() throws Exception {
        freshDatabaseAt177();
        flyway(null).migrate();
        assertEquals(count("SELECT COUNT(*) FROM stores"), count("SELECT COUNT(*) FROM store_settings"));
        assertEquals(0, count("SELECT COUNT(*) FROM store_settings WHERE discount_limit_percent IS NOT NULL OR display_name IS NOT NULL"));
    }
}
