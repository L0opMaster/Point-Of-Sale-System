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
 * V181 against a LEGACY database at V180: the store that has produced the most Z Reports keeps today's counter (none yet = no owner row),
 * the Z number column is wide enough for a prefixed number, and owner end-of-day snapshots get a nullable store (old ones stay company-wide).
 * Needs the disposable server; skipped otherwise.
 */
class MultiStoreStep11MigrationIntegrationTest {

    static final String FIXTURE_DB = "kaknnea_pos_migration_fixture_step11";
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


    private void freshDatabaseAt180() throws SQLException {
        try (Connection c = DriverManager.getConnection(adminUrl, user, password); Statement s = c.createStatement()) {
            s.execute("DROP DATABASE IF EXISTS " + FIXTURE_DB);
            s.execute("CREATE DATABASE " + FIXTURE_DB);
        } catch (SQLException e) {
            Assumptions.abort("cannot create the scratch database: " + e.getErrorCode());
        }
        flyway("180").migrate();
    }

    private long insert(String sql) throws SQLException {
        try (Connection c = fixture(); Statement s = c.createStatement()) {
            s.executeUpdate(sql, Statement.RETURN_GENERATED_KEYS);
            try (ResultSet rs = s.getGeneratedKeys()) {
                rs.next();
                return rs.getLong(1);
            }
        }
    }

    private long count(String sql) throws SQLException {
        Long v = one(sql);
        return v == null ? 0 : v;
    }

    private long someUser;

    private long store(String name) throws SQLException {
        return insert("INSERT INTO stores (name, created_at, updated_at) VALUES ('" + name + "', NOW(), NOW())");
    }

    private long main() throws SQLException {
        return one("SELECT MIN(id) FROM stores");
    }

    /** A closed shift of the store with its Z Report of the given number. */
    private void z(long storeId, String number) throws SQLException {
        if (someUser == 0 || one("SELECT COUNT(*) FROM users WHERE id = " + someUser) == 0) {
            someUser = insert("INSERT INTO users (email, password_hash, full_name, active, created_at) VALUES ('m11-" + System.nanoTime() + "@test.local', 'x', 'M', 1, NOW())");
        }
        long shift = insert("INSERT INTO shifts (opened_by, store_id, status, opening_cash, opened_at) VALUES (" + someUser + ", " + storeId + ", 'CLOSED', 0, NOW())");
        exec("INSERT INTO shift_z_reports (shift_id, report_number, schema_version, finalized_at, snapshot_json) VALUES (" + shift + ", '" + number + "', 1, NOW(3), '{}')");
    }

    private Long owner() throws SQLException {
        try (Connection c = fixture(); Statement s = c.createStatement(); ResultSet rs = s.executeQuery("SELECT store_id FROM z_report_legacy_owner WHERE id = 1")) {
            return rs.next() ? rs.getLong(1) : null;
        }
    }

    @Test
    void theStoreWithTheMostZReports_keepsTodaysCounter() throws Exception {
        freshDatabaseAt180();
        long a = main();
        long b = store("Branch");
        z(a, "Z-2026-000001");
        z(b, "Z-2026-000002");
        z(b, "Z-2026-000003");
        flyway(null).migrate();
        assertEquals(b, owner());
    }

    @Test
    void aTie_goesToTheLowestStoreId() throws Exception {
        freshDatabaseAt180();
        long a = main();
        long b = store("Branch");
        z(b, "Z-2026-000001");
        z(a, "Z-2026-000002");
        flyway(null).migrate();
        assertEquals(a, owner());
    }

    @Test
    void withNoZReportYet_thereIsNoOwner_thefirstStoreToCloseClaimsIt() throws Exception {
        freshDatabaseAt180();
        store("Branch");
        flyway(null).migrate();
        assertNull(owner());
        assertEquals(0, count("SELECT COUNT(*) FROM z_report_store_counters"));
    }

    @Test
    void aOneStoreShop_keepsEveryNumber_andItsOnlyStoreOwnsTheCounter() throws Exception {
        freshDatabaseAt180();
        long a = main();
        z(a, "Z-2026-000001");
        z(a, "Z-2026-000002");
        flyway(null).migrate();
        assertEquals(a, owner());
        assertEquals(2, count("SELECT COUNT(*) FROM shift_z_reports WHERE report_number IN ('Z-2026-000001', 'Z-2026-000002')"));
    }

    @Test
    void aPrefixedNumber_fitsTheColumn() throws Exception {
        freshDatabaseAt180();
        long a = main();
        flyway(null).migrate();
        String longest = "ABCDEFGHIJKLMNOPQRST" + "Z-2026-000001"; // a 20-character prefix
        z(a, longest);
        assertEquals(1, count("SELECT COUNT(*) FROM shift_z_reports WHERE report_number = '" + longest + "'"));
    }

    @Test
    void oldEndOfDaySnapshots_stayCompanyWide() throws Exception {
        freshDatabaseAt180();
        exec("INSERT INTO eod_snapshots (eod_date, status, net_sales_today) VALUES ('2026-01-01', 'COMPLETED', 12)");
        flyway(null).migrate();
        assertEquals(1, count("SELECT COUNT(*) FROM eod_snapshots WHERE eod_date = '2026-01-01' AND store_id IS NULL AND net_sales_today = 12"));
        long b = store("Branch");
        exec("INSERT INTO eod_snapshots (eod_date, status, store_id) VALUES ('2026-01-01', 'COMPLETED', " + b + ")");
        assertEquals(2, count("SELECT COUNT(*) FROM eod_snapshots WHERE eod_date = '2026-01-01'"));
    }

    @Test
    void theOwnerTable_acceptsOnlyOneRow() throws Exception {
        freshDatabaseAt180();
        flyway(null).migrate();
        long a = main();
        exec("INSERT INTO z_report_legacy_owner (id, store_id) VALUES (1, " + a + ")");
        assertTrue(fails("INSERT INTO z_report_legacy_owner (id, store_id) VALUES (1, " + a + ")"));
    }

    private boolean fails(String sql) {
        try {
            exec(sql);
            return false;
        } catch (SQLException e) {
            return true;
        }
    }
}
